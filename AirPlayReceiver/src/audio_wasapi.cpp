#define _WIN32_WINNT 0x0600
#define INITGUID
#include <windows.h>
#include <mmsystem.h>
#include <initguid.h>
#include <mmdeviceapi.h>
#include <audioclient.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <math.h>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavutil/channel_layout.h>
#include <libavutil/mem.h>
#include <libavutil/opt.h>
#include <libswresample/swresample.h>
}

#include "audio_wasapi.h"

#ifndef AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM
#define AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM 0x80000000
#endif
#ifndef AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY
#define AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY 0x08000000
#endif
#ifndef SWR_FLAG_RESAMPLE
#define SWR_FLAG_RESAMPLE 1
#endif

#define AUDIO_RING_CAP (1024 * 1024) /* ~5.9 segundos @ 44.1kHz 16-bit estereo */
#define BYTES_PER_MS   176           /* 44100 * 4 / 1000 = 176.4 */

struct AudioState {
    CRITICAL_SECTION dec_lock;
    CRITICAL_SECTION ring_lock;
    int locks_ready;

    AVCodecContext *codec_ctx;
    AVFrame *av_frame;
    AVPacket *av_pkt;
    SwrContext *swr_ctx;
    int swr_in_rate;
    int swr_in_fmt;
    int swr_in_ch;
    unsigned char active_ct;

    uint8_t ring[AUDIO_RING_CAP];
    size_t r_head;
    size_t r_tail;
    size_t r_used;
    int prebuffering;
    int had_underrun;
    int music_mode;
    float avg_fill_ms;
    int comp_pkt_cnt;
    int last_comp_delta;
    int fade_in_rem;

    volatile LONG mirroring_latency_ms;
    volatile ULONGLONG last_pkt_ms;
    volatile LONG flush_req;

    volatile LONG running;
    HANDLE play_thread;
    float gain;
    float current_gain;
    float volume_frac;
    ULONGLONG remote_vol_lock_until_ms;

    volatile LONG diag_rx_pkts;
    volatile LONG diag_dec_frames;
    volatile LONG diag_wasapi_pops;
    volatile LONG diag_last_av_err;
    volatile LONG diag_last_wasapi_hr;
};

static AudioState g_a;

static size_t target_max_bytes_locked(void) {
    int ms;
    if (g_a.music_mode) {
        ms = 1800; /* Absorbe rafagas Wi-Fi de AirPlay sin recortar audio */
    } else {
        int lat = (int)g_a.mirroring_latency_ms;
        if (lat < 80) lat = 80;
        ms = lat * 3;
        if (ms < 320) ms = 320;
        if (ms > 600) ms = 600;
    }
    size_t b = (size_t)ms * BYTES_PER_MS;
    b = (b + 3) & ~(size_t)3;
    if (b > AUDIO_RING_CAP - 4096) b = AUDIO_RING_CAP - 4096;
    return b;
}

static size_t target_prebuffer_bytes_locked(void) {
    int ms;
    if (g_a.music_mode) {
        ms = g_a.had_underrun ? 420 : 260;
    } else {
        int lat = (int)g_a.mirroring_latency_ms;
        if (lat < 80) lat = 80;
        if (lat > 200) lat = 200;
        ms = g_a.had_underrun ? lat : ((lat * 85) / 100);
        if (ms < 75) ms = 75;
    }
    size_t b = (size_t)ms * BYTES_PER_MS;
    b = (b + 3) & ~(size_t)3;
    size_t max_b = target_max_bytes_locked();
    if (b > max_b / 2) b = max_b / 2;
    return b;
}

static void ring_clear_locked(void) {
    g_a.r_head = 0;
    g_a.r_tail = 0;
    g_a.r_used = 0;
    g_a.prebuffering = 1;
    g_a.had_underrun = 0;
    g_a.avg_fill_ms = 0.0f;
    g_a.comp_pkt_cnt = 0;
    g_a.last_comp_delta = 0;
    g_a.fade_in_rem = 220;
}

static void ring_push(const uint8_t *pcm, size_t bytes, int is_music) {
    if (!pcm || bytes == 0) return;
    EnterCriticalSection(&g_a.ring_lock);

    if (g_a.music_mode != is_music) {
        g_a.music_mode = is_music;
        g_a.prebuffering = 1;
        g_a.had_underrun = 0;
        g_a.avg_fill_ms = 0.0f;
        g_a.comp_pkt_cnt = 0;
        g_a.last_comp_delta = 0;
        g_a.fade_in_rem = 220;
    }

    size_t max_lat = target_max_bytes_locked();
    if (g_a.r_used + bytes > max_lat) {
        size_t drop = (g_a.r_used + bytes) - max_lat;
        drop = (drop + 3) & ~(size_t)3;
        if (drop >= g_a.r_used) {
            g_a.r_head = 0;
            g_a.r_tail = 0;
            g_a.r_used = 0;
        } else {
            g_a.r_tail = (g_a.r_tail + drop) % AUDIO_RING_CAP;
            g_a.r_used -= drop;
        }
        g_a.fade_in_rem = 132;
    }
    if (bytes > AUDIO_RING_CAP) {
        pcm += (bytes - AUDIO_RING_CAP);
        bytes = AUDIO_RING_CAP;
        g_a.r_head = 0;
        g_a.r_tail = 0;
        g_a.r_used = 0;
    }

    size_t first = AUDIO_RING_CAP - g_a.r_head;
    if (first > bytes) first = bytes;
    memcpy(g_a.ring + g_a.r_head, pcm, first);
    if (bytes > first) {
        memcpy(g_a.ring, pcm + first, bytes - first);
    }
    g_a.r_head = (g_a.r_head + bytes) % AUDIO_RING_CAP;
    g_a.r_used += bytes;

    if (g_a.prebuffering && g_a.r_used >= target_prebuffer_bytes_locked()) {
        g_a.prebuffering = 0;
        g_a.fade_in_rem = 220;
    }

    LeaveCriticalSection(&g_a.ring_lock);
}

static size_t ring_available_bytes(void) {
    EnterCriticalSection(&g_a.ring_lock);
    if (g_a.prebuffering) {
        ULONGLONG age = GetTickCount64() - g_a.last_pkt_ms;
        if (g_a.r_used == 0 || age < 180) {
            LeaveCriticalSection(&g_a.ring_lock);
            return 0;
        }
        g_a.prebuffering = 0;
        g_a.fade_in_rem = 220;
    }
    size_t avail = g_a.r_used & ~(size_t)3;
    LeaveCriticalSection(&g_a.ring_lock);
    return avail;
}

static size_t ring_pop(uint8_t *out, size_t want) {
    EnterCriticalSection(&g_a.ring_lock);
    size_t take = (g_a.r_used < want) ? g_a.r_used : want;
    take &= ~(size_t)3;
    if (take > 0) {
        size_t first = AUDIO_RING_CAP - g_a.r_tail;
        if (first > take) first = take;
        memcpy(out, g_a.ring + g_a.r_tail, first);
        if (take > first) {
            memcpy(out + first, g_a.ring, take - first);
        }
        g_a.r_tail = (g_a.r_tail + take) % AUDIO_RING_CAP;
        g_a.r_used -= take;

        /* Micro fade-in de 5 ms tras cualquier arranque o recuperacion */
        if (g_a.fade_in_rem > 0) {
            int frames = (int)(take / 4);
            int n = (frames < g_a.fade_in_rem) ? frames : g_a.fade_in_rem;
            int16_t *s = (int16_t *)out;
            for (int i = 0; i < n; i++) {
                float k = (float)(220 - g_a.fade_in_rem) / 220.0f;
                if (k < 0.0f) k = 0.0f;
                if (k > 1.0f) k = 1.0f;
                s[i * 2]     = (int16_t)(s[i * 2] * k);
                s[i * 2 + 1] = (int16_t)(s[i * 2 + 1] * k);
                g_a.fade_in_rem--;
            }
        }
    }
    LeaveCriticalSection(&g_a.ring_lock);
    return take;
}

static void ring_mark_hw_underrun(void) {
    EnterCriticalSection(&g_a.ring_lock);
    if (!g_a.prebuffering && g_a.r_used == 0 && g_a.last_pkt_ms != 0 &&
        (GetTickCount64() - g_a.last_pkt_ms) < 2000) {
        g_a.had_underrun = 1;
        g_a.prebuffering = 1;
        g_a.fade_in_rem = 220;
    }
    LeaveCriticalSection(&g_a.ring_lock);
}

static int open_audio_decoder(unsigned char ct) {
    if (g_a.codec_ctx) {
        avcodec_free_context(&g_a.codec_ctx);
    }
    g_a.active_ct = ct;

    if (ct == 1) {
        printf("[AUDIO] Formato: PCM sin comprimir (buffer musica)\n");
        fflush(stdout);
        return 0;
    }

    AVCodecID cid = AV_CODEC_ID_NONE;
    const uint8_t *extra = NULL;
    int extra_len = 0;

    static const uint8_t aac_eld_asc[4] = { 0xF8, 0xE8, 0x50, 0x00 };
    static const uint8_t aac_lc_asc[2]  = { 0x12, 0x10 };
    static const uint8_t alac_cookie[36] = {
        0x00, 0x00, 0x00, 0x24, 'a', 'l', 'a', 'c',
        0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x01, 0x60,
        0x00, 0x10, 0x28, 0x0A, 0x0E, 0x02, 0x00, 0xFF,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0xAC, 0x44
    };

    if (ct == 8) {
        cid = AV_CODEC_ID_AAC;
        extra = aac_eld_asc;
        extra_len = sizeof(aac_eld_asc);
        printf("[AUDIO] Decodificador: AAC-ELD (mirroring estable)\n");
    } else if (ct == 4) {
        cid = AV_CODEC_ID_AAC;
        extra = aac_lc_asc;
        extra_len = sizeof(aac_lc_asc);
        printf("[AUDIO] Decodificador: AAC-LC (buffer musica)\n");
    } else if (ct == 2) {
        cid = AV_CODEC_ID_ALAC;
        extra = alac_cookie;
        extra_len = sizeof(alac_cookie);
        printf("[AUDIO] Decodificador: ALAC (buffer musica + compensacion de reloj)\n");
    } else {
        fprintf(stderr, "[AUDIO] Formato ct=%u no soportado.\n", (unsigned)ct);
        return -1;
    }
    fflush(stdout);

    const AVCodec *codec = avcodec_find_decoder(cid);
    if (!codec) return -1;

    g_a.codec_ctx = avcodec_alloc_context3(codec);
    if (!g_a.codec_ctx) return -1;

    g_a.codec_ctx->sample_rate = 44100;
    av_channel_layout_default(&g_a.codec_ctx->ch_layout, 2);

    if (extra && extra_len > 0) {
        g_a.codec_ctx->extradata = (uint8_t *)av_mallocz((size_t)extra_len + AV_INPUT_BUFFER_PADDING_SIZE);
        if (!g_a.codec_ctx->extradata) {
            avcodec_free_context(&g_a.codec_ctx);
            return -1;
        }
        memcpy(g_a.codec_ctx->extradata, extra, (size_t)extra_len);
        g_a.codec_ctx->extradata_size = extra_len;
    }

    if (avcodec_open2(g_a.codec_ctx, codec, NULL) < 0) {
        avcodec_free_context(&g_a.codec_ctx);
        return -1;
    }
    return 0;
}

static volatile LONG g_raw_pcm_mode = 0;
static volatile LONG g_wasapi_pad_ms = 0;
static float g_raw_cur_gain = 1.0f;

static const GUID kIID_IMMNotificationClient = { 0x7991eec9, 0x7e89, 0x4d85, { 0x83, 0x90, 0x6c, 0x70, 0x3c, 0xec, 0x60, 0xc0 } };

class WasapiDevNotif : public IMMNotificationClient {
    volatile LONG m_ref;
    volatile LONG m_changed;
public:
    WasapiDevNotif() : m_ref(1), m_changed(0) {}
    virtual ~WasapiDevNotif() {}

    int consume_changed(void) {
        return InterlockedExchange(&m_changed, 0) ? 1 : 0;
    }

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void **ppv) override {
        if (!ppv) return E_POINTER;
        *ppv = NULL;
        if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, kIID_IMMNotificationClient)) {
            *ppv = static_cast<IMMNotificationClient *>(this);
            AddRef();
            return S_OK;
        }
        return E_NOINTERFACE;
    }

    ULONG STDMETHODCALLTYPE AddRef() override {
        return (ULONG)InterlockedIncrement(&m_ref);
    }

    ULONG STDMETHODCALLTYPE Release() override {
        ULONG r = (ULONG)InterlockedDecrement(&m_ref);
        if (r == 0) delete this;
        return r;
    }

    HRESULT STDMETHODCALLTYPE OnDeviceStateChanged(LPCWSTR, DWORD) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE OnDeviceAdded(LPCWSTR) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE OnDeviceRemoved(LPCWSTR) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE OnPropertyValueChanged(LPCWSTR, const PROPERTYKEY) override { return S_OK; }

    HRESULT STDMETHODCALLTYPE OnDefaultDeviceChanged(EDataFlow flow, ERole role, LPCWSTR) override {
        if (flow == eRender && (role == eConsole || role == eMultimedia)) {
            InterlockedExchange(&m_changed, 1);
        }
        return S_OK;
    }
};

static DWORD WINAPI wasapi_thread_proc(LPVOID arg) {
    (void)arg;
    timeBeginPeriod(1);
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_TIME_CRITICAL);

    HRESULT hr = CoInitializeEx(NULL, COINIT_MULTITHREADED);
    int com_init = SUCCEEDED(hr);

    IMMDeviceEnumerator *enumerator = NULL;
    WasapiDevNotif *dev_notif = NULL;
    int notif_reg = 0;
    hr = CoCreateInstance(CLSID_MMDeviceEnumerator, NULL, CLSCTX_ALL, IID_IMMDeviceEnumerator, (void **)&enumerator);
    if (FAILED(hr) || !enumerator) goto exit_thread;

    dev_notif = new WasapiDevNotif();
    if (dev_notif && SUCCEEDED(enumerator->RegisterEndpointNotificationCallback(dev_notif))) {
        notif_reg = 1;
    }

    while (g_a.running) {
        if (dev_notif) dev_notif->consume_changed();
        IMMDevice *device = NULL;
        IAudioClient *client = NULL;
        IAudioRenderClient *render = NULL;
        LPWSTR active_dev_id = NULL;
        WAVEFORMATEX wfx;
        REFERENCE_TIME hns_buf = 1000000; /* 100 ms en hardware; se alimenta hasta 50 ms */
        UINT32 buf_frames = 0;
        int16_t last_l = 0, last_r = 0;

        hr = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device);
        if (FAILED(hr) || !device) {
            Sleep(250);
            continue;
        }
        device->GetId(&active_dev_id);

        hr = device->Activate(IID_IAudioClient, CLSCTX_ALL, NULL, (void **)&client);
        if (FAILED(hr) || !client) {
            if (active_dev_id) CoTaskMemFree(active_dev_id);
            device->Release();
            Sleep(250);
            continue;
        }

        memset(&wfx, 0, sizeof(wfx));
        wfx.wFormatTag = WAVE_FORMAT_PCM;
        wfx.nChannels = 2;
        wfx.nSamplesPerSec = 44100;
        wfx.wBitsPerSample = 16;
        wfx.nBlockAlign = (WORD)(wfx.nChannels * wfx.wBitsPerSample / 8);
        wfx.nAvgBytesPerSec = wfx.nSamplesPerSec * wfx.nBlockAlign;

        hr = client->Initialize(
            AUDCLNT_SHAREMODE_SHARED,
            AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,
            hns_buf, 0, &wfx, NULL
        );
        if (FAILED(hr)) {
            fprintf(stderr, "[AUDIO] Error al iniciar WASAPI (0x%08lX), reintentando...\n", (unsigned long)hr);
            fflush(stderr);
            client->Release();
            if (active_dev_id) CoTaskMemFree(active_dev_id);
            device->Release();
            Sleep(350);
            continue;
        }

        client->GetBufferSize(&buf_frames);
        UINT32 target_pad = 2205; /* ~50 ms en WASAPI -> absorbe jitter sin vaciar el ring buffer */
        if (buf_frames > 0 && target_pad > (buf_frames * 2) / 3) {
            target_pad = (buf_frames * 2) / 3;
        }

        hr = client->GetService(IID_IAudioRenderClient, (void **)&render);
        if (FAILED(hr) || !render) {
            client->Release();
            if (active_dev_id) CoTaskMemFree(active_dev_id);
            device->Release();
            Sleep(250);
            continue;
        }

        {
            static const GUID kIID_ISimpleAudioVolume = {
                0x87CE5498, 0x68D6, 0x44E5, { 0x92, 0x15, 0x6D, 0xA4, 0x7E, 0xF8, 0x83, 0xD8 }
            };
            ISimpleAudioVolume *sav = NULL;
            if (SUCCEEDED(client->GetService(kIID_ISimpleAudioVolume, (void **)&sav)) && sav) {
                float s_vol = 1.0f;
                BOOL s_mute = FALSE;
                sav->GetMasterVolume(&s_vol);
                sav->GetMute(&s_mute);
                if (s_vol < 0.99f || s_mute) {
                    printf("[AUDIO] Mezclador de Windows estaba en %.0f%% (mute=%d); restaurando sesion a 100%%\n",
                           s_vol * 100.0f, (int)s_mute);
                    fflush(stdout);
                    sav->SetMasterVolume(1.0f, NULL);
                    sav->SetMute(FALSE, NULL);
                }
                sav->Release();
            }
        }

        hr = client->Start();
        if (FAILED(hr)) {
            render->Release();
            client->Release();
            if (active_dev_id) CoTaskMemFree(active_dev_id);
            device->Release();
            Sleep(250);
            continue;
        }

        ULONGLONG last_dev_check = GetTickCount64();
        int reopen_device = 0;

        while (g_a.running && !reopen_device) {
            if (InterlockedExchange(&g_a.flush_req, 0) != 0) {
                client->Stop();
                client->Reset();
                client->Start();
                InterlockedExchange(&g_wasapi_pad_ms, 0);
                last_l = 0;
                last_r = 0;
                Sleep(4);
                continue;
            }

            UINT32 padding = 0;
            HRESULT phr = client->GetCurrentPadding(&padding);
            if (FAILED(phr)) {
                if (phr == (HRESULT)0x88890004 || phr == (HRESULT)0x88890010) {
                    printf("[AUDIO] Dispositivo WASAPI invalidado (0x%08lX); reabriendo salida...\n", (unsigned long)phr);
                    fflush(stdout);
                    reopen_device = 1;
                    break;
                }
                if ((HRESULT)InterlockedExchange(&g_a.diag_last_wasapi_hr, (LONG)phr) != phr) {
                    fprintf(stderr, "[AUDIO-ERR] WASAPI GetCurrentPadding fallo: 0x%08lX\n", (unsigned long)phr);
                    fflush(stderr);
                }
                Sleep(8);
                continue;
            }

            InterlockedExchange(&g_wasapi_pad_ms, (LONG)((padding * 1000u) / 44100u));
            UINT32 avail = (buf_frames > padding) ? (buf_frames - padding) : 0;
            UINT32 need_frames = (padding < target_pad) ? (target_pad - padding) : 0;
            if (need_frames > avail) need_frames = avail;

            if (need_frames > 0) {
                UINT32 ring_frames = (UINT32)(ring_available_bytes() / 4);
                if (ring_frames > 0) {
                    UINT32 take_frames = (need_frames < ring_frames) ? need_frames : ring_frames;
                    BYTE *dst = NULL;
                    HRESULT ghr = render->GetBuffer(take_frames, &dst);
                    if (SUCCEEDED(ghr) && dst) {
                        size_t want_bytes = (size_t)take_frames * 4;
                        size_t got = ring_pop(dst, want_bytes);
                        if (got > 0) InterlockedIncrement(&g_a.diag_wasapi_pops);
                        if (got < want_bytes) {
                            memset(dst + got, 0, want_bytes - got);
                        }
                        /* Volumen instantaneo en etapa de salida (evita retardo al subir buffer de Musica) */
                        if (got >= 4) {
                            float target_g = g_a.gain;
                            int16_t *samples = (int16_t *)dst;
                            size_t nf = got / 4;
                            if (g_raw_pcm_mode) {
                                float cg = g_raw_cur_gain;
                                const float kPreamp = 1.68f;
                                auto soft_lim = [](float x) -> int16_t {
                                    float n = x / 32767.0f;
                                    float an = fabsf(n);
                                    if (an > 0.80f) {
                                        float sgn = (n < 0.0f) ? -1.0f : 1.0f;
                                        n = sgn * (0.80f + 0.20f * tanhf((an - 0.80f) / 0.20f));
                                    }
                                    int v = (int)lround(n * 32767.0f);
                                    if (v > 32767) v = 32767;
                                    else if (v < -32768) v = -32768;
                                    return (int16_t)v;
                                };
                                for (size_t i = 0; i < nf; i++) {
                                    cg += (target_g - cg) * 0.008f;
                                    if (fabsf(target_g - cg) < 0.0005f) cg = target_g;
                                    float eg = cg * kPreamp;
                                    samples[i * 2]     = soft_lim((float)samples[i * 2]     * eg);
                                    samples[i * 2 + 1] = soft_lim((float)samples[i * 2 + 1] * eg);
                                }
                                g_raw_cur_gain = cg;
                            } else {
                                float cg = g_a.current_gain;
                                if (target_g < 0.999f || cg < 0.999f) {
                                    const float step = 0.0018f;
                                    for (size_t i = 0; i < nf; i++) {
                                        float diff = target_g - cg;
                                        if (fabsf(diff) <= step) cg = target_g;
                                        else cg += (diff > 0.0f) ? step : -step;
                                        samples[i * 2]     = (int16_t)(samples[i * 2]     * cg);
                                        samples[i * 2 + 1] = (int16_t)(samples[i * 2 + 1] * cg);
                                    }
                                    g_a.current_gain = cg;
                                } else {
                                    g_a.current_gain = 1.0f;
                                }
                            }
                        }
                        size_t got_frames = got / 4;
                        if (got_frames > 0) {
                            int16_t *s = (int16_t *)dst;
                            last_l = s[(got_frames - 1) * 2];
                            last_r = s[(got_frames - 1) * 2 + 1];
                        }
                        render->ReleaseBuffer(take_frames, 0);
                    } else if (FAILED(ghr)) {
                        if (ghr == (HRESULT)0x88890004 || ghr == (HRESULT)0x88890010) {
                            reopen_device = 1;
                            break;
                        }
                        InterlockedExchange(&g_a.diag_last_wasapi_hr, (LONG)ghr);
                    }
                } else if (padding < 441) {
                    /* Solo marcar underrun si el hardware realmente se quedo sin audio */
                    ring_mark_hw_underrun();
                    UINT32 sil = (avail < 220) ? avail : 220;
                    BYTE *dst = NULL;
                    if (SUCCEEDED(render->GetBuffer(sil, &dst)) && dst) {
                        int16_t *s = (int16_t *)dst;
                        for (UINT32 i = 0; i < sil; i++) {
                            last_l = (int16_t)(((int)last_l * 60) / 64);
                            last_r = (int16_t)(((int)last_r * 60) / 64);
                            s[i * 2]     = last_l;
                            s[i * 2 + 1] = last_r;
                        }
                        render->ReleaseBuffer(sil, 0);
                    }
                }
            }

            /* Deteccion instantanea por evento de cambio de salida predeterminada (fallback 2.5s si falla registro) */
            int check_default = (dev_notif && dev_notif->consume_changed()) ? 1 : 0;
            if (!check_default && !notif_reg) {
                ULONGLONG now_ms = GetTickCount64();
                if (now_ms - last_dev_check >= 2500) {
                    last_dev_check = now_ms;
                    check_default = 1;
                }
            }
            if (check_default) {
                IMMDevice *probe = NULL;
                if (SUCCEEDED(enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &probe)) && probe) {
                    LPWSTR probe_id = NULL;
                    if (SUCCEEDED(probe->GetId(&probe_id)) && probe_id) {
                        if (!active_dev_id || wcscmp(probe_id, active_dev_id) != 0) {
                            printf("[AUDIO] Dispositivo de salida predeterminado cambiado; migrando WASAPI al instante...\n");
                            fflush(stdout);
                            reopen_device = 2;
                        }
                        CoTaskMemFree(probe_id);
                    }
                    probe->Release();
                }
                if (reopen_device) break;
            }
            Sleep(4);
        }

        client->Stop();
        render->Release();
        client->Release();
        if (active_dev_id) CoTaskMemFree(active_dev_id);
        device->Release();
        if (reopen_device && g_a.running) Sleep(reopen_device == 2 ? 15 : 80);
    }

exit_thread:
    if (notif_reg && enumerator && dev_notif) {
        enumerator->UnregisterEndpointNotificationCallback(dev_notif);
    }
    if (dev_notif) dev_notif->Release();
    if (enumerator) enumerator->Release();
    if (com_init) CoUninitialize();
    timeEndPeriod(1);
    return 0;
}

extern "C" void audio_set_max_latency_ms(int ms) {
    if (ms < 25) ms = 25;
    if (ms > 250) ms = 250;
    InterlockedExchange(&g_a.mirroring_latency_ms, (LONG)ms);
}

extern "C" int audio_init(int mirroring_latency_ms) {
    memset(&g_a, 0, sizeof(g_a));
    InitializeCriticalSection(&g_a.dec_lock);
    InitializeCriticalSection(&g_a.ring_lock);
    g_a.locks_ready = 1;
    g_a.gain = 1.0f;
    g_a.current_gain = 1.0f;
    g_a.volume_frac = 1.0f;
    g_a.remote_vol_lock_until_ms = 0;
    g_a.running = 1;
    g_a.prebuffering = 1;
    g_a.fade_in_rem = 220;
    audio_set_max_latency_ms(mirroring_latency_ms);

    g_a.av_frame = av_frame_alloc();
    g_a.av_pkt = av_packet_alloc();
    if (!g_a.av_frame || !g_a.av_pkt) return -1;

    g_a.play_thread = CreateThread(NULL, 0, wasapi_thread_proc, NULL, 0, NULL);
    return g_a.play_thread ? 0 : -1;
}

static float volume_frac_to_gain(float frac) {
    if (frac <= 0.001f) return 0.0f;
    if (frac > 1.0f) frac = 1.0f;
    float db = -24.0f + frac * 24.0f;
    float g = powf(10.0f, db / 20.0f);
    if (frac < 0.04f) g *= (frac / 0.04f);
    if (g > 1.0f) g = 1.0f;
    return g;
}

extern "C" void audio_set_volume_db(float volume_db) {
    if (GetTickCount64() < g_a.remote_vol_lock_until_ms) return;
    if (volume_db <= -140.0f) {
        g_a.gain = 0.0f;
        g_a.volume_frac = 0.0f;
    } else {
        float f = (volume_db + 30.0f) / 30.0f;
        if (f < 0.0f) f = 0.0f;
        if (f > 1.0f) f = 1.0f;
        g_a.volume_frac = f;
        g_a.gain = volume_frac_to_gain(f);
    }
}

extern "C" void audio_set_volume_linear(float frac) {
    if (frac < 0.0f) frac = 0.0f;
    if (frac > 1.0f) frac = 1.0f;
    g_a.remote_vol_lock_until_ms = GetTickCount64() + 550;
    g_a.volume_frac = frac;
    g_a.gain = volume_frac_to_gain(frac);
}

extern "C" float audio_get_volume_linear(void) {
    return g_a.volume_frac;
}

extern "C" int audio_is_playing_recent(void) {
    ULONGLONG last = g_a.last_pkt_ms;
    if (last == 0) return 0;
    return (GetTickCount64() - last) < 500 ? 1 : 0;
}

extern "C" void audio_get_diag(unsigned long *rx_pkts, unsigned long *dec_frames,
                               unsigned long *wasapi_pops, int *ring_bytes,
                               int *prebuf, int *last_av_err, unsigned long *last_wasapi_hr,
                               unsigned long *ms_since_pkt) {
    if (rx_pkts) *rx_pkts = (unsigned long)g_a.diag_rx_pkts;
    if (dec_frames) *dec_frames = (unsigned long)g_a.diag_dec_frames;
    if (wasapi_pops) *wasapi_pops = (unsigned long)g_a.diag_wasapi_pops;
    if (last_av_err) *last_av_err = (int)g_a.diag_last_av_err;
    if (last_wasapi_hr) *last_wasapi_hr = (unsigned long)g_a.diag_last_wasapi_hr;
    if (ms_since_pkt) {
        ULONGLONG last = g_a.last_pkt_ms;
        *ms_since_pkt = (last == 0) ? 999999UL : (unsigned long)(GetTickCount64() - last);
    }
    if (g_a.locks_ready && (ring_bytes || prebuf)) {
        EnterCriticalSection(&g_a.ring_lock);
        if (ring_bytes) *ring_bytes = (int)g_a.r_used;
        if (prebuf) *prebuf = g_a.prebuffering;
        LeaveCriticalSection(&g_a.ring_lock);
    }
}

static void audio_drain_frames_locked(int is_music) {
    while (avcodec_receive_frame(g_a.codec_ctx, g_a.av_frame) == 0) {
        InterlockedIncrement(&g_a.diag_dec_frames);
        int in_rate = g_a.av_frame->sample_rate > 0 ? g_a.av_frame->sample_rate : 44100;
        int in_fmt  = g_a.av_frame->format;
        int in_ch   = g_a.av_frame->ch_layout.nb_channels > 0 ? g_a.av_frame->ch_layout.nb_channels : 2;

        if (!g_a.swr_ctx || g_a.swr_in_rate != in_rate || g_a.swr_in_fmt != in_fmt || g_a.swr_in_ch != in_ch) {
            if (g_a.swr_ctx) swr_free(&g_a.swr_ctx);
            AVChannelLayout out_layout;
            AVChannelLayout in_layout;
            av_channel_layout_default(&out_layout, 2);
            if (g_a.av_frame->ch_layout.nb_channels > 0) {
                av_channel_layout_copy(&in_layout, &g_a.av_frame->ch_layout);
            } else {
                av_channel_layout_default(&in_layout, 2);
            }

            if (swr_alloc_set_opts2(
                    &g_a.swr_ctx,
                    &out_layout, AV_SAMPLE_FMT_S16, 44100,
                    &in_layout, (AVSampleFormat)in_fmt, in_rate,
                    0, NULL) == 0) {
                /* Habilitar remuestreo continuo para compensacion inaudible de deriva de reloj */
                av_opt_set_int(g_a.swr_ctx, "flags", SWR_FLAG_RESAMPLE, 0);
                if (swr_init(g_a.swr_ctx) == 0) {
                    g_a.swr_in_rate = in_rate;
                    g_a.swr_in_fmt  = in_fmt;
                    g_a.swr_in_ch   = in_ch;
                    g_a.last_comp_delta = 0;
                    g_a.comp_pkt_cnt = 0;
                } else {
                    swr_free(&g_a.swr_ctx);
                }
            } else if (g_a.swr_ctx) {
                swr_free(&g_a.swr_ctx);
            }
            av_channel_layout_uninit(&out_layout);
            av_channel_layout_uninit(&in_layout);
        }

        if (g_a.swr_ctx) {
            /* Compensacion suave de deriva iPhone <-> DAC PC (+-0.25% max, inaudible) */
            size_t cur_used = 0;
            int is_prebuf = 1;
            EnterCriticalSection(&g_a.ring_lock);
            cur_used = g_a.r_used;
            is_prebuf = g_a.prebuffering;
            LeaveCriticalSection(&g_a.ring_lock);

            if (!is_prebuf) {
                float fill_ms = (float)cur_used / 176.4f;
                if (g_a.avg_fill_ms <= 0.1f) g_a.avg_fill_ms = fill_ms;
                else g_a.avg_fill_ms += (fill_ms - g_a.avg_fill_ms) * 0.04f;

                if (++g_a.comp_pkt_cnt >= 40) {
                    g_a.comp_pkt_cnt = 0;
                    float target_ms;
                    float deadzone_ms;
                    if (is_music) {
                        target_ms = 480.0f;
                        deadzone_ms = 65.0f;
                    } else {
                        int lat = (int)g_a.mirroring_latency_ms;
                        if (lat < 85) lat = 85;
                        if (lat > 180) lat = 180;
                        target_ms = (float)lat;
                        deadzone_ms = 18.0f;
                    }
                    float err_ms = g_a.avg_fill_ms - target_ms;
                    int delta = 0;
                    if (fabsf(err_ms) > deadzone_ms) {
                        float excess = (err_ms > 0.0f) ? (err_ms - deadzone_ms) : (err_ms + deadzone_ms);
                        float ratio = -excess * 0.000025f;
                        if (ratio > 0.0025f) ratio = 0.0025f;
                        if (ratio < -0.0025f) ratio = -0.0025f;
                        delta = (int)lround(ratio * 44100.0f);
                    }
                    if (delta != 0 || g_a.last_comp_delta != 0) {
                        swr_set_compensation(g_a.swr_ctx, delta, 44100);
                        g_a.last_comp_delta = delta;
                    }
                }
            }

            int max_out = (int)av_rescale_rnd(
                swr_get_delay(g_a.swr_ctx, in_rate) + g_a.av_frame->nb_samples,
                44100, in_rate, AV_ROUND_UP
            ) + 64;
            if (max_out > 0 && max_out <= 16384) {
                int16_t pcm_buf[16384 * 2];
                uint8_t *out_planes[1] = { (uint8_t *)pcm_buf };
                int converted = swr_convert(
                    g_a.swr_ctx,
                    out_planes, max_out,
                    (const uint8_t **)g_a.av_frame->extended_data,
                    g_a.av_frame->nb_samples
                );
                if (converted > 0) {
                    ring_push((const uint8_t *)pcm_buf, (size_t)converted * 4, is_music);
                }
            }
        }
    }
}

extern "C" void audio_push_raw_pcm(const uint8_t *pcm, int bytes) {
    if (!pcm || bytes <= 0 || !g_a.locks_ready) return;
    if (InterlockedExchange(&g_raw_pcm_mode, 1) == 0) g_raw_cur_gain = g_a.gain;
    g_a.last_pkt_ms = GetTickCount64();
    ring_push(pcm, (size_t)bytes, 1);
}

extern "C" int audio_get_buffered_ms(void) {
    if (!g_a.locks_ready) return 0;
    EnterCriticalSection(&g_a.ring_lock);
    int ms = (int)((double)g_a.r_used / 176.4) + (int)g_wasapi_pad_ms;
    LeaveCriticalSection(&g_a.ring_lock);
    return ms;
}

extern "C" void audio_feed_packet(const uint8_t *data, int len, unsigned char ct) {
    if (!data || len <= 0 || !g_a.locks_ready) return;
    InterlockedExchange(&g_raw_pcm_mode, 0);
    ULONGLONG now_ms = GetTickCount64();
    ULONGLONG prev_ms = g_a.last_pkt_ms;
    g_a.last_pkt_ms = now_ms;
    InterlockedIncrement(&g_a.diag_rx_pkts);

    int is_music = (ct != 8) ? 1 : 0;
    int resumed_after_gap = (prev_ms != 0 && (now_ms - prev_ms) > 2500) ? 1 : 0;
    if (resumed_after_gap) {
        EnterCriticalSection(&g_a.ring_lock);
        ring_clear_locked();
        LeaveCriticalSection(&g_a.ring_lock);
        InterlockedExchange(&g_a.flush_req, 1);
    }

    EnterCriticalSection(&g_a.dec_lock);
    static int s_consec_av_err = 0;
    if (resumed_after_gap && ct != 1) {
        s_consec_av_err = 0;
        if (g_a.swr_ctx) {
            swr_set_compensation(g_a.swr_ctx, 0, 44100);
            g_a.last_comp_delta = 0;
        }
        printf("[AUDIO] Reanudacion tras pausa larga (%llu ms); reiniciando decodificador ct=%u...\n",
               (unsigned long long)(now_ms - prev_ms), (unsigned)ct);
        fflush(stdout);
        if (open_audio_decoder(ct) != 0) {
            LeaveCriticalSection(&g_a.dec_lock);
            return;
        }
    } else if (ct != g_a.active_ct) {
        s_consec_av_err = 0;
        if (open_audio_decoder(ct) != 0) {
            LeaveCriticalSection(&g_a.dec_lock);
            return;
        }
    }

    if (ct == 1) {
        ring_push(data, (size_t)len, is_music);
        LeaveCriticalSection(&g_a.dec_lock);
        return;
    }

    if (g_a.codec_ctx && av_new_packet(g_a.av_pkt, len) == 0) {
        memcpy(g_a.av_pkt->data, data, (size_t)len);
        int ret = avcodec_send_packet(g_a.codec_ctx, g_a.av_pkt);
        if (ret == AVERROR(EAGAIN)) {
            audio_drain_frames_locked(is_music);
            ret = avcodec_send_packet(g_a.codec_ctx, g_a.av_pkt);
        }
        if (ret == 0) {
            s_consec_av_err = 0;
            audio_drain_frames_locked(is_music);
        } else if (ret != AVERROR(EAGAIN)) {
            InterlockedExchange(&g_a.diag_last_av_err, ret);
            if (++s_consec_av_err >= 4) {
                s_consec_av_err = 0;
                printf("[AUDIO] Reabriendo decodificador ct=%u tras errores consecutivos (%d)...\n", (unsigned)ct, ret);
                fflush(stdout);
                open_audio_decoder(ct);
            }
        }
        av_packet_unref(g_a.av_pkt);
    }
    LeaveCriticalSection(&g_a.dec_lock);
}

extern "C" void audio_flush_buffer(void) {
    if (!g_a.locks_ready) return;
    g_a.last_pkt_ms = 0;
    EnterCriticalSection(&g_a.ring_lock);
    ring_clear_locked();
    LeaveCriticalSection(&g_a.ring_lock);

    EnterCriticalSection(&g_a.dec_lock);
    if (g_a.codec_ctx) avcodec_flush_buffers(g_a.codec_ctx);
    if (g_a.swr_ctx) {
        swr_set_compensation(g_a.swr_ctx, 0, 44100);
        g_a.last_comp_delta = 0;
    }
    LeaveCriticalSection(&g_a.dec_lock);

    InterlockedExchange(&g_a.flush_req, 1);
}

extern "C" void audio_destroy(void) {
    InterlockedExchange(&g_a.running, 0);
    if (g_a.play_thread) {
        WaitForSingleObject(g_a.play_thread, 2000);
        CloseHandle(g_a.play_thread);
        g_a.play_thread = NULL;
    }
    if (g_a.swr_ctx) swr_free(&g_a.swr_ctx);
    if (g_a.av_pkt) av_packet_free(&g_a.av_pkt);
    if (g_a.av_frame) av_frame_free(&g_a.av_frame);
    if (g_a.codec_ctx) avcodec_free_context(&g_a.codec_ctx);
    if (g_a.locks_ready) {
        DeleteCriticalSection(&g_a.ring_lock);
        DeleteCriticalSection(&g_a.dec_lock);
        g_a.locks_ready = 0;
    }
}