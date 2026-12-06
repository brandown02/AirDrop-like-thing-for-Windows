#define _WIN32_WINNT 0x0600
#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
#include <windows.h>

#include <stdio.h>
#include <stdlib.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
#include <math.h>
#include <type_traits>

extern "C" {
#include "raop.h"
#include "dnssd.h"
#include "stream.h"
#include "logger.h"
}

#include "config.h"
#include "dacp_client.h"
#include "video_d3d11.h"
#include "music_ui.h"
#include "url_player.h"
#include "audio_wasapi.h"

static volatile LONG g_keep_running = 1;
static volatile LONG g_disconnect_session_req = 0;
static volatile LONG g_vol_restore_pending = 0;
static volatile LONG g_vol_restore_sent = 0;
static volatile LONG g_ios_vol_known = 0;
static volatile LONG g_ios_vol_milli = 1000;
static ULONGLONG g_dacp_ready_since_ms = 0;
static ULONGLONG g_vol_restore_deadline_ms = 0;
static ULONGLONG g_conn_start_ms = 0;
static ULONGLONG g_vol_restore_next_try_ms = 0;
static int g_vol_restore_attempts = 0;
static void on_session_close_requested(void) { InterlockedExchange(&g_disconnect_session_req, 1); }
static volatile LONG g_audio_paused_ui = 0;
static volatile LONG g_connected = 0;
static volatile LONG g_conn_count = 0;
static volatile LONG g_url_orphan_ticks = 0;
static volatile LONG g_vol_probe_sent = 0;
static volatile LONG g_audio_flushes = 0;
static ULONGLONG g_last_flush_ms = 0;
static unsigned long g_video_frames = 0;
static unsigned long g_audio_packets = 0;
static int g_idle_audio_pkts = 0;
static ULONGLONG g_idle_audio_last_ms = 0;
static raop_t *g_raop = NULL;
static AirPlayConfig g_cfg;
static char g_cfg_path[MAX_PATH] = {0};
static char g_log_path[MAX_PATH] = {0};
static FILE *g_log_fp = NULL;
static CRITICAL_SECTION g_log_lock;
static int g_log_lock_ready = 0;

static void diag_log(const char *tag, const char *fmt, ...) {
    SYSTEMTIME st;
    GetLocalTime(&st);
    char msg[1024];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(msg, sizeof(msg), fmt, ap);
    va_end(ap);

    if (g_log_lock_ready) EnterCriticalSection(&g_log_lock);
    printf("[%02u:%02u:%02u.%03u][%s] %s\n",
           st.wHour, st.wMinute, st.wSecond, st.wMilliseconds, tag, msg);
    fflush(stdout);
    if (g_log_fp) {
        fprintf(g_log_fp, "[%02u:%02u:%02u.%03u][%s] %s\n",
                st.wHour, st.wMinute, st.wSecond, st.wMilliseconds, tag, msg);
        fflush(g_log_fp);
    }
    if (g_log_lock_ready) LeaveCriticalSection(&g_log_lock);
}

extern "C" void airplay_diag_udp(const char *tag, int err, unsigned long long sock) {
    diag_log(tag, "recvfrom WSAError=%d (sock=%llu)", err, sock);
}

extern "C" void airplay_diag_url(const char *msg) {
    if (msg) diag_log("URL-VIDEO", "%s", msg);
}

static void enable_per_monitor_dpi(void) {
    typedef BOOL (WINAPI *SetDpiCtxFn)(HANDLE);
    HMODULE u32 = GetModuleHandleW(L"user32.dll");
    if (u32) {
        SetDpiCtxFn fn = (SetDpiCtxFn)GetProcAddress(u32, "SetProcessDpiAwarenessContext");
        if (fn) {
            fn((HANDLE)(intptr_t)-4);
            return;
        }
    }
    SetProcessDPIAware();
}

static void apply_raop_plist(raop_t *raop, const AirPlayConfig *cfg) {
    if (!raop || !cfg) return;
    int w = 2560, h = 1440, fps = 60;
    config_resolve_video(cfg, &w, &h, &fps);
    raop_set_plist(raop, "width", w);
    raop_set_plist(raop, "height", h);
    raop_set_plist(raop, "refreshRate", fps);
    raop_set_plist(raop, "maxFPS", fps);
}

static void on_ui_config_changed(const AirPlayConfig *new_cfg) {
    if (!new_cfg) return;
    if (new_cfg->volume_pct != g_cfg.volume_pct) { InterlockedExchange(&g_vol_restore_pending, 0); InterlockedExchange(&g_vol_restore_sent, 0); }
    g_cfg = *new_cfg;
    config_save(g_cfg_path, &g_cfg);
    video_apply_config(&g_cfg);
    audio_set_max_latency_ms(g_cfg.audio_buffer_ms);
    apply_raop_plist(g_raop, &g_cfg);

    int w = 0, h = 0, fps = 0;
    config_resolve_video(&g_cfg, &w, &h, &fps);
    printf("[CONFIG] Actualizado: preset=%s (%dx%d @ %dfps) | vsync=%d | lock_aspect=%d | audio=%dms\n",
           g_cfg.preset, w, h, fps, g_cfg.vsync, g_cfg.lock_aspect, g_cfg.audio_buffer_ms);
    fflush(stdout);
}

static void on_exit_requested(void) {
    InterlockedExchange(&g_keep_running, 0);
}

static void parse_dmap_tags(const uint8_t *buf, int len, char *title, size_t tcap, char *artist, size_t acap, char *album, size_t alcap) {
    int pos = 0;
    while (pos + 8 <= len) {
        const char *tag = (const char *)(buf + pos);
        uint32_t vlen = ((uint32_t)buf[pos + 4] << 24) |
                        ((uint32_t)buf[pos + 5] << 16) |
                        ((uint32_t)buf[pos + 6] << 8)  |
                        ((uint32_t)buf[pos + 7]);
        pos += 8;
        if (vlen > (uint32_t)(len - pos)) break;

        if (memcmp(tag, "mlit", 4) == 0) {
            parse_dmap_tags(buf + pos, (int)vlen, title, tcap, artist, acap, album, alcap);
        } else if (memcmp(tag, "minm", 4) == 0 && vlen > 0) {
            size_t n = (vlen < tcap - 1) ? vlen : (tcap - 1);
            memcpy(title, buf + pos, n);
            title[n] = '\0';
        } else if (memcmp(tag, "asar", 4) == 0 && vlen > 0) {
            size_t n = (vlen < acap - 1) ? vlen : (acap - 1);
            memcpy(artist, buf + pos, n);
            artist[n] = '\0';
        } else if (memcmp(tag, "asal", 4) == 0 && vlen > 0) {
            size_t n = (vlen < alcap - 1) ? vlen : (alcap - 1);
            memcpy(album, buf + pos, n);
            album[n] = '\0';
        }
        pos += (int)vlen;
    }
}

static void on_audio_metadata(void *cls, const void *buffer, int buflen) {
    (void)cls;
    if (!buffer || buflen <= 0) return;
    char title[256] = {0};
    char artist[256] = {0};
    char album[256] = {0};
    parse_dmap_tags((const uint8_t *)buffer, buflen, title, sizeof(title), artist, sizeof(artist), album, sizeof(album));
    if (title[0] || artist[0] || album[0]) {
        /* Solo imprime en consola cuando cambia la pista (elimina spam repetido) */
        if (video_on_music_metadata(title, artist, album)) {
            diag_log("MUSICA", "%s - %s (%s)", artist[0] ? artist : "?", title[0] ? title : "?", album);
        }
    }
}

static void on_audio_coverart(void *cls, const void *buffer, int buflen) {
    (void)cls;
    if (buffer && buflen > 0) {
        video_on_music_coverart((const uint8_t *)buffer, buflen);
    } else {
        video_on_music_coverart(NULL, 0);
    }
}

static void on_audio_progress_ptr(void *cls, uint32_t *start, uint32_t *curr, uint32_t *end) {
    (void)cls;
    if (start && curr && end) {
        static uint32_t s_last_s = 0, s_last_e = 0;
        if (*start != s_last_s || *end != s_last_e) {
            s_last_s = *start;
            s_last_e = *end;
            uint32_t span = *end - *start;
            uint32_t rel = *curr - *start;
            diag_log("MUSICA", "Progreso recibido: %.1fs / %.1fs",
                     (span > 0 && rel <= span + 220500u) ? ((double)rel / 44100.0) : 0.0,
                     (double)span / 44100.0);
        }
        video_on_music_progress(*start, *curr, *end);
    }
}

static void on_audio_progress_val(void *cls, uint32_t start, uint32_t curr, uint32_t end) {
    (void)cls;
    video_on_music_progress(start, curr, end);
}

template <typename T>
static auto bind_audio_progress(T &o, int) -> decltype(o.audio_set_progress = &on_audio_progress_ptr, void()) {
    o.audio_set_progress = &on_audio_progress_ptr;
}

template <typename T>
static auto bind_audio_progress(T &o, long) -> decltype(o.audio_set_progress = &on_audio_progress_val, void()) {
    o.audio_set_progress = &on_audio_progress_val;
}

static void bind_audio_progress(...) {}

static void on_export_dacp(void *cls, const char *active_remote, const char *dacp_id) {
    (void)cls;
    if (active_remote && dacp_id) {
        diag_log("DACP", "Credenciales recibidas (id=%s)", dacp_id);
        dacp_set_credentials(active_remote, dacp_id);
    }
}

template <typename T>
static auto bind_export_dacp(T &o, int) -> decltype(o.export_dacp = &on_export_dacp, void()) {
    o.export_dacp = &on_export_dacp;
}

template <typename T>
static void bind_export_dacp(T &, long) {}

template <typename... Args>
static void on_video_reset_flush(void *cls, Args...) {
    (void)cls;
    video_flush_decoder();
}

template <typename... Args>
static void bind_video_reset_impl(void (*&slot)(void *, Args...)) {
    slot = &on_video_reset_flush<Args...>;
}

template <typename T>
static auto try_bind_video_reset_flush(T &o, int) -> decltype(bind_video_reset_impl(o.video_reset), void()) {
    bind_video_reset_impl(o.video_reset);
}

template <typename T>
static void try_bind_video_reset_flush(T &, long) {}

template <typename... Args>
static void on_conn_reset_log(void *cls, Args...) {
    (void)cls;
    diag_log("CB", "UxPlay invoco conn_reset()");
}

template <typename... Args>
static void bind_conn_reset_log_impl(void (*&slot)(void *, Args...)) {
    slot = &on_conn_reset_log<Args...>;
}

template <typename T>
static auto try_bind_conn_reset_log(T &o, int) -> decltype(bind_conn_reset_log_impl(o.conn_reset), void()) {
    bind_conn_reset_log_impl(o.conn_reset);
}

template <typename T>
static void try_bind_conn_reset_log(T &, long) {}

template <typename... Args>
static void on_conn_teardown_log(void *cls, Args...) {
    (void)cls;
    diag_log("CB", "UxPlay invoco conn_teardown()");
    audio_flush_buffer();
}

template <typename... Args>
static void bind_conn_teardown_log_impl(void (*&slot)(void *, Args...)) {
    slot = &on_conn_teardown_log<Args...>;
}

template <typename T>
static auto try_bind_conn_teardown_log(T &o, int) -> decltype(bind_conn_teardown_log_impl(o.conn_teardown), void()) {
    bind_conn_teardown_log_impl(o.conn_teardown);
}

template <typename T>
static void try_bind_conn_teardown_log(T &, long) {}

template <typename R, typename... Args>
static R noop_cb(Args...) {
    if constexpr (std::is_same_v<R, void>) {
        return;
    } else if constexpr (std::is_same_v<R, bool>) {
        return true;
    } else {
        return R{};
    }
}

template <typename R, typename... Args>
static void bind_noop(R (*&slot)(Args...)) {
    if (!slot) slot = &noop_cb<R, Args...>;
}

static intptr_t generic_fallback_cb(void) {
    return 0;
}

#define DEF_OPTIONAL_BINDER(field) \
    template <typename T> \
    static auto try_bind_##field(T &o, int) -> decltype(bind_noop(o.field), void()) { bind_noop(o.field); } \
    template <typename T> \
    static void try_bind_##field(T &, long) {}

DEF_OPTIONAL_BINDER(conn_feedback)
DEF_OPTIONAL_BINDER(conn_reset)
DEF_OPTIONAL_BINDER(conn_teardown)
DEF_OPTIONAL_BINDER(video_reset)
DEF_OPTIONAL_BINDER(video_pause)
DEF_OPTIONAL_BINDER(video_resume)
DEF_OPTIONAL_BINDER(video_report_size)
DEF_OPTIONAL_BINDER(video_set_codec)
DEF_OPTIONAL_BINDER(audio_stop_coverart_rendering)
DEF_OPTIONAL_BINDER(audio_set_client_volume)
DEF_OPTIONAL_BINDER(audio_get_format)
DEF_OPTIONAL_BINDER(report_client_request)
DEF_OPTIONAL_BINDER(display_pin)
DEF_OPTIONAL_BINDER(register_client)
DEF_OPTIONAL_BINDER(check_register)

static LONG WINAPI on_unhandled_crash(EXCEPTION_POINTERS *ep) {
    void *addr = ep ? ep->ExceptionRecord->ExceptionAddress : NULL;
    DWORD code = ep ? ep->ExceptionRecord->ExceptionCode : 0;
    HMODULE hm = NULL;
    char mod_name[MAX_PATH] = "(desconocido)";
    unsigned long long rva = 0;
    if (addr && GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                                   (LPCSTR)addr, &hm) && hm) {
        GetModuleFileNameA(hm, mod_name, MAX_PATH);
        rva = (unsigned long long)((uintptr_t)addr - (uintptr_t)hm);
    }
    diag_log("CRASH", "Excepcion 0x%08lX en %p (modulo=%s +0x%llX)", (unsigned long)code, addr, mod_name, rva);
    return EXCEPTION_EXECUTE_HANDLER;
}

static BOOL WINAPI on_ctrl_c(DWORD ctrl_type) {
    if (ctrl_type == CTRL_C_EVENT || ctrl_type == CTRL_CLOSE_EVENT || ctrl_type == CTRL_BREAK_EVENT) {
        InterlockedExchange(&g_keep_running, 0);
        return TRUE;
    }
    return FALSE;
}

static void on_log(void *cls, int level, const char *msg) {
    (void)cls;
    if (!msg) return;
    if (strstr(msg, "#EXTM3U") || strstr(msg, "FCUP Response data") ||
        strstr(msg, "playbackErrorLog") || strstr(msg, "errorCode") ||
        strstr(msg, "New AirPlay connection: stopping RAOP")) return;
    if (!msg) return;
    if (level <= LOGGER_WARNING ||
        strstr(msg, "SETUP") != NULL ||
        strstr(msg, "FLUSH") != NULL ||
        strstr(msg, "TEARDOWN") != NULL ||
        strstr(msg, "RECORD") != NULL ||
        strstr(msg, "starting") != NULL ||
        strstr(msg, "stopping") != NULL ||
        strstr(msg, "exiting") != NULL ||
        strstr(msg, "rejecting") != NULL ||
        strstr(msg, "lost") != NULL ||
        strstr(msg, "reset") != NULL ||
        strstr(msg, "timeout") != NULL ||
        strstr(msg, "failed") != NULL ||
        strstr(msg, "error") != NULL ||
        strstr(msg, "Error") != NULL ||
        strstr(msg, "/scrub") != NULL ||
        strstr(msg, "/rate") != NULL ||
        strstr(msg, "/stop") != NULL ||
        strstr(msg, "Handling request POST with URL /play") != NULL ||
        strstr(msg, "Unsupported HLS") != NULL) {
        diag_log("UxPlay", "%s", msg);
    }
}

static void on_dacp_vol_queried(int vol_pct) {
    if (vol_pct < 0 || vol_pct > 100) return;
    float f = (float)vol_pct / 100.0f;
    InterlockedExchange(&g_ios_vol_milli, (LONG)lround(f * 1000.0f));
    InterlockedExchange(&g_ios_vol_known, 1);
    video_on_iphone_volume_report(f);
    diag_log("VOL", "Volumen actual del iPhone consultado via DACP: %d%%", vol_pct);
}

static void on_conn_init(void *cls) {
    (void)cls;
    InterlockedExchange(&g_url_orphan_ticks, 0);
    LONG cnt = InterlockedIncrement(&g_conn_count);
    if (cnt > 1 || url_player_is_active()) {
        diag_log("CONEXION", "Conexion secundaria AirPlay abierta (activas=%ld)", cnt);
        return;
    }
    g_video_frames = 0;
    g_audio_packets = 0;
    g_idle_audio_pkts = 0;
    g_idle_audio_last_ms = 0;
    InterlockedExchange(&g_audio_paused_ui, 0);
    InterlockedExchange(&g_connected, 1);
    InterlockedExchange(&g_vol_restore_pending, 1);
    InterlockedExchange(&g_vol_restore_sent, 0);
    InterlockedExchange(&g_vol_probe_sent, 0);
    InterlockedExchange(&g_ios_vol_known, 0);
    InterlockedExchange(&g_ios_vol_milli, 1000);
    g_conn_start_ms = GetTickCount64();
    g_dacp_ready_since_ms = 0;
    g_vol_restore_attempts = 0;
    g_vol_restore_next_try_ms = 0;
    g_vol_restore_deadline_ms = g_conn_start_ms + 9000;
    float saved_v = (float)g_cfg.volume_pct / 100.0f;
    audio_set_volume_linear(saved_v);
    video_on_music_volume_local(saved_v);
    diag_log("CONEXION", "Dispositivo AirPlay conectado (restaurando volumen=%d%%)", g_cfg.volume_pct);
}

static void on_conn_destroy(void *cls) {
    (void)cls;
    LONG rem = InterlockedDecrement(&g_conn_count);
    if (rem < 0) {
        InterlockedExchange(&g_conn_count, 0);
        rem = 0;
    }
    if (url_player_is_active() || rem > 0) {
        diag_log("CONEXION", "Conexion secundaria cerrada (restantes=%ld, url_activo=%d)", rem, url_player_is_active());
        return;
    }
    diag_log("CONEXION", "Dispositivo desconectado (frames=%lu, audio=%lu)",
             g_video_frames, g_audio_packets);
    InterlockedExchange(&g_connected, 0);
    InterlockedExchange(&g_vol_restore_pending, 0);
    InterlockedExchange(&g_vol_restore_sent, 0);
    InterlockedExchange(&g_vol_probe_sent, 0);
    g_dacp_ready_since_ms = 0;
    g_idle_audio_pkts = 0;
    InterlockedExchange(&g_audio_paused_ui, 0);
    dacp_clear();
    video_on_disconnect();
    audio_flush_buffer();
}

static raop_t *g_url_raop = NULL;

static void on_url_video_eos(void) {
    diag_log("URL-VIDEO", "Fin de reproduccion (EOS), cerrando limpio via /playback-info");
    video_on_url_stopped();
}

static void on_url_video_play(void *cls, const char *location, const float start_position) {
    (void)cls;
    if (!location || !location[0]) {
        diag_log("URL-VIDEO", "Esquema no soportado por AirPlay 1 (ej. anuncio video://), cierre limpio sin desconectar");
        url_player_play("", -1.0f);
        return;
    }
    g_video_frames = 0;
    g_idle_audio_pkts = 0;
    diag_log("URL-VIDEO", "Solicitud /play (inicio=%.2fs): %s", start_position, location);
    url_player_play(location, start_position);
}

static void on_url_video_scrub(void *cls, const float position) {
    (void)cls;
    url_player_scrub(position);
}

static void on_url_video_rate(void *cls, const float rate) {
    (void)cls;
    url_player_set_rate(rate);
}

static void on_url_video_stop(void *cls) {
    (void)cls;
    diag_log("URL-VIDEO", "Solicitud /stop desde el iPhone");
    url_player_stop();
}

static void on_url_video_playback_info(void *cls, playback_info_t *info) {
    (void)cls;
    InterlockedExchange(&g_url_orphan_ticks, 0);
    if (!info) return;
    double dur = 0.0, pos = 0.0;
    float rate = 0.0f;
    int ready = 0, finished = 0;
    url_player_get_playback_info(&dur, &pos, &rate, &ready, &finished);
    if (finished) {
        info->duration = -1.0;
        info->position = -1.0;
        return;
    }
    if (!ready) {
        info->duration = 0.0;
        info->position = -1.0;
        return;
    }
    info->duration = (dur > 0.0) ? dur : 0.0;
    info->position = (pos >= 0.0) ? pos : 0.0;
    info->seek_start = 0.0;
    info->seek_duration = info->duration;
    info->rate = rate;
    info->ready_to_play = true;
    info->playback_buffer_empty = false;
    info->playback_buffer_full = true;
    info->playback_likely_to_keep_up = true;
}

static float on_url_video_playlist_remove(void *cls) {
    (void)cls;
    return url_player_playlist_remove();
}

static volatile LONG g_hls_shutdown_ack = 0;

static void on_video_reset_v173(void *cls, reset_type_t reset_type) {
    (void)cls;
    diag_log("CB", "UxPlay invoco video_reset(type=%d)", (int)reset_type);
    if (reset_type == RESET_TYPE_HLS_SHUTDOWN) {
        InterlockedExchange(&g_hls_shutdown_ack, 1);
    }
    if (reset_type == RESET_TYPE_HLS_SHUTDOWN ||
        reset_type == RESET_TYPE_HLS_EOS ||
        reset_type == RESET_TYPE_NOHOLD) {
        url_player_stop();
    }
    video_flush_decoder();
}

static int on_video_set_codec(void *cls, video_codec_t codec) {
    (void)cls;
    return video_set_codec_mode(codec == VIDEO_CODEC_H265 ? 1 : 0);
}

static void on_video_process(void *cls, raop_ntp_t *ntp, video_decode_struct *data) {
    (void)cls; (void)ntp;
    if (!data || !data->data || data->data_len <= 0 || data->data[0] == 1) return;
    if (url_player_is_active()) url_player_stop();
    g_video_frames++;
    if (g_video_frames == 1) {
        printf("[VIDEO] Primer frame recibido (%d bytes), abriendo ventana Direct3D 11...\n", data->data_len);
        fflush(stdout);
    }
    video_feed_h264(data->data, data->data_len);
}

static void on_audio_process(void *cls, raop_ntp_t *ntp, audio_decode_struct *data) {
    if (url_player_is_active()) url_player_stop();
    (void)cls; (void)ntp;
    if (!data || !data->data || data->data_len <= 0) return;
    g_audio_packets++;
    if (g_audio_packets == 1) {
        printf("[AUDIO] Primer paquete recibido (%d bytes, ct=%u)\n", data->data_len, (unsigned)data->ct);
        fflush(stdout);
    }
    if (g_video_frames == 0 && video_wants_music_wakeup() && !g_disconnect_session_req) {
        ULONGLONG now_a = GetTickCount64();
        if (now_a - g_idle_audio_last_ms > 500) g_idle_audio_pkts = 0;
        g_idle_audio_last_ms = now_a;
        g_idle_audio_pkts++;
        if (g_idle_audio_pkts >= 6) {
            g_idle_audio_pkts = 0;
            video_notify_audio_active();
        }
    } else {
        g_idle_audio_pkts = 0;
    }
    if (InterlockedCompareExchange(&g_audio_paused_ui, 0, 1) == 1) {
        if (g_last_flush_ms != 0) {
            ULONGLONG dt_f = GetTickCount64() - g_last_flush_ms;
            g_last_flush_ms = 0;
            diag_log("AUDIO", "Nuevo audio recibido tras flush (+%lu ms)", (unsigned long)dt_f);
        }
        video_on_music_resumed();
    }
    audio_feed_packet(data->data, data->data_len, data->ct);
}

static void on_audio_flush(void *cls) {
    (void)cls;
    LONG n = InterlockedIncrement(&g_audio_flushes);
    g_last_flush_ms = GetTickCount64();
    diag_log("AUDIO", "on_audio_flush (#%ld)", n);
    g_idle_audio_pkts = 0;
    audio_flush_buffer();
    InterlockedExchange(&g_audio_paused_ui, 1);
    video_on_music_paused();
}

static void on_video_flush(void *cls) {
    (void)cls;
    video_flush_decoder();
}

static double on_audio_set_client_volume(void *cls) {
    (void)cls;
    if (g_cfg.volume_pct <= 0) {
        diag_log("VOL", "Reportando initialVolume al iPhone: -144.00 dB (0%%)");
        return -144.0;
    }
    double db = ((double)g_cfg.volume_pct / 100.0) * 30.0 - 30.0;
    if (db < -30.0) db = -30.0;
    if (db > 0.0) db = 0.0;
    diag_log("VOL", "Reportando initialVolume al iPhone: %.2f dB (%d%%)", db, g_cfg.volume_pct);
    return db;
}

static void on_audio_volume(void *cls, float volume) {
    (void)cls;
    float ios_f = (volume <= -140.0f) ? 0.0f : ((volume + 30.0f) / 30.0f);
    if (ios_f < 0.0f) ios_f = 0.0f;
    if (ios_f > 1.0f) ios_f = 1.0f;
    LONG new_milli = (LONG)lround(ios_f * 1000.0f);
    int was_known = (int)g_ios_vol_known;
    LONG prev_milli = g_ios_vol_milli;
    InterlockedExchange(&g_ios_vol_milli, new_milli);
    InterlockedExchange(&g_ios_vol_known, 1);

    video_on_iphone_volume_report(ios_f);

    /* Ignorar paquetes residuales fuera de conexion (evita pisar airplay.cfg con 100% al desconectar) */
    if (!g_connected) return;

    ULONGLONG since_conn = GetTickCount64() - g_conn_start_ms;
    if (g_vol_restore_pending && !g_vol_restore_sent && since_conn > 2200 &&
        was_known && labs(new_milli - prev_milli) >= 35) {
        diag_log("VOL", "Cambio manual en iPhone durante espera; cancelando restauracion");
        InterlockedExchange(&g_vol_restore_pending, 0);
    }

    if (g_vol_restore_pending) {
        float saved_f = (float)g_cfg.volume_pct / 100.0f;
        audio_set_volume_linear(saved_f);
        video_on_music_volume_local(saved_f);
        return;
    }
    if (dacp_is_volume_busy()) return;
    audio_set_volume_db(volume);
    float nf = audio_get_volume_linear();
    video_on_music_volume(nf);
    int pct = (int)lround(nf * 100.0f);
    if (since_conn >= 1200 && pct != g_cfg.volume_pct) {
        g_cfg.volume_pct = pct;
        config_save(g_cfg_path, &g_cfg);
        video_apply_config(&g_cfg);
    }
}

static void get_hw_mac(char hw_addr[6]) {
    unsigned char fallback[6] = { 0x02, 0x41, 0x49, 0x52, 0x50, 0x31 };
    memcpy(hw_addr, fallback, 6);

    ULONG buflen = 16384;
    PIP_ADAPTER_ADDRESSES addrs = (PIP_ADAPTER_ADDRESSES)malloc(buflen);
    if (!addrs) return;
    if (GetAdaptersAddresses(AF_INET, 0, NULL, addrs, &buflen) == ERROR_BUFFER_OVERFLOW) {
        free(addrs);
        addrs = (PIP_ADAPTER_ADDRESSES)malloc(buflen);
        if (!addrs) return;
    }
    if (GetAdaptersAddresses(AF_INET, 0, NULL, addrs, &buflen) == NO_ERROR) {
        for (PIP_ADAPTER_ADDRESSES a = addrs; a; a = a->Next) {
            if (a->OperStatus != IfOperStatusUp) continue;
            if (a->IfType == IF_TYPE_SOFTWARE_LOOPBACK || a->IfType == IF_TYPE_TUNNEL) continue;
            if (a->PhysicalAddressLength == 6) {
                memcpy(hw_addr, a->PhysicalAddress, 6);
                break;
            }
        }
    }
    free(addrs);
}

int main(int argc, char *argv[]) {
    enable_per_monitor_dpi();
    SetUnhandledExceptionFilter(on_unhandled_crash);

    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) {
        fprintf(stderr, "Error al iniciar Winsock2.\n");
        return 1;
    }

    SetConsoleCtrlHandler(on_ctrl_c, TRUE);

    char server_name[128] = {0};
    const char *custom_cfg = NULL;
    for (int i = 1; i + 1 < argc; i++) {
        if (strcmp(argv[i], "--name") == 0) {
            snprintf(server_name, sizeof(server_name), "%s", argv[++i]);
        } else if (strcmp(argv[i], "--config") == 0) {
            custom_cfg = argv[++i];
        }
    }
    if (server_name[0] == '\0') {
        wchar_t wname[128] = {0};
        DWORD wsz = (DWORD)(sizeof(wname) / sizeof(wname[0]));
        if (!GetComputerNameExW(ComputerNameDnsHostname, wname, &wsz) || wname[0] == L'\0') {
            wsz = (DWORD)(sizeof(wname) / sizeof(wname[0]));
            GetComputerNameExW(ComputerNamePhysicalDnsHostname, wname, &wsz);
        }
        if (wname[0] != L'\0') {
            WideCharToMultiByte(CP_UTF8, 0, wname, -1, server_name, (int)sizeof(server_name), NULL, NULL);
        }
        if (server_name[0] == '\0') {
            DWORD sz = sizeof(server_name);
            if (!GetComputerNameA(server_name, &sz)) {
                snprintf(server_name, sizeof(server_name), "AirPlay-PC");
            }
        }
    }

    config_init_path(custom_cfg, g_cfg_path, (int)sizeof(g_cfg_path));
    config_load_or_create(g_cfg_path, &g_cfg);

    InitializeCriticalSection(&g_log_lock);
    g_log_lock_ready = 1;
    snprintf(g_log_path, sizeof(g_log_path), "%s", g_cfg_path);
    char *slash_log = strrchr(g_log_path, '\\');
    if (slash_log) snprintf(slash_log + 1, sizeof(g_log_path) - (size_t)(slash_log + 1 - g_log_path), "airplay_debug.log");
    else snprintf(g_log_path, sizeof(g_log_path), "airplay_debug.log");
    g_log_fp = fopen(g_log_path, "wb");
    diag_log("INIT", "Log diagnostico activo en %s", g_log_path);

    int cfg_w = 0, cfg_h = 0, cfg_fps = 0;
    config_resolve_video(&g_cfg, &cfg_w, &cfg_h, &cfg_fps);

    char hw_addr[6];
    get_hw_mac(hw_addr);

    char device_id[32];
    snprintf(device_id, sizeof(device_id), "%02X:%02X:%02X:%02X:%02X:%02X",
             (unsigned char)hw_addr[0], (unsigned char)hw_addr[1], (unsigned char)hw_addr[2],
             (unsigned char)hw_addr[3], (unsigned char)hw_addr[4], (unsigned char)hw_addr[5]);

    char keyfile[MAX_PATH + 64] = {0};
    snprintf(keyfile, sizeof(keyfile), "%s", g_cfg_path);
    char *slash_key = strrchr(keyfile, '\\');
    if (slash_key) snprintf(slash_key + 1, sizeof(keyfile) - (size_t)(slash_key + 1 - keyfile), "airplay_key.pem");
    else snprintf(keyfile, sizeof(keyfile), "airplay_key.pem");

    printf("===================================================\n");
    printf(" AirPlayReceiver - AirPlay + Apple Music + Video\n");
    printf("===================================================\n");
    printf("Nombre visible: %s\n", server_name);
    printf("Configuracion:  %s\n", g_cfg_path);
    printf("Calidad activa: preset=%s (%dx%d @ %dfps) | vsync=%d | aspect=%d | audio=%dms\n",
           g_cfg.preset, cfg_w, cfg_h, cfg_fps, g_cfg.vsync, g_cfg.lock_aspect, g_cfg.audio_buffer_ms);
    printf("Atajos musica:  Espacio=Pausa | Izq/Der=Pista | L=Letra | Q=Cola\n");
    fflush(stdout);

    dacp_init();
    dacp_set_vol_step_ack_cb(music_ui_nudge_iphone_vol_step);
    url_player_init(on_url_video_eos);

    if (video_init(server_name, g_cfg_path, &g_cfg, on_ui_config_changed, on_exit_requested) != 0) {
        fprintf(stderr, "Error al iniciar modulo de video Direct3D 11.\n");
        dacp_destroy();
        WSACleanup();
        return 1;
    }
    video_set_session_close_cb(on_session_close_requested);
    if (audio_init(g_cfg.audio_buffer_ms) != 0) {
        fprintf(stderr, "Aviso: no se pudo iniciar audio WASAPI, continuando solo con video.\n");
    }
    {
        float init_v = (float)g_cfg.volume_pct / 100.0f;
        audio_set_volume_linear(init_v);
        video_on_music_volume_local(init_v);
    }

    raop_callbacks_t cbs;
    memset(&cbs, 0, sizeof(cbs));
    cbs.conn_init          = on_conn_init;
    cbs.conn_destroy       = on_conn_destroy;
    cbs.video_process      = on_video_process;
    cbs.audio_process      = on_audio_process;
    cbs.audio_set_client_volume = on_audio_set_client_volume;
    cbs.on_video_play = on_url_video_play;
    cbs.on_video_scrub = on_url_video_scrub;
    cbs.on_video_rate = on_url_video_rate;
    cbs.on_video_stop = on_url_video_stop;
    cbs.on_video_acquire_playback_info = on_url_video_playback_info;
    cbs.on_video_playlist_remove = on_url_video_playlist_remove;
    cbs.audio_flush        = on_audio_flush;
    cbs.video_flush        = on_video_flush;
    cbs.audio_set_volume   = on_audio_volume;
    cbs.audio_set_metadata = on_audio_metadata;
    cbs.audio_set_coverart = on_audio_coverart;

    bind_audio_progress(cbs, 0);
    bind_export_dacp(cbs, 0);

    try_bind_conn_feedback(cbs, 0);
    try_bind_conn_reset_log(cbs, 0);
    try_bind_conn_reset(cbs, 0);
    try_bind_conn_teardown_log(cbs, 0);
    try_bind_conn_teardown(cbs, 0);
    try_bind_video_reset_flush(cbs, 0);
    try_bind_video_reset(cbs, 0);
    cbs.video_reset = on_video_reset_v173;
    try_bind_video_pause(cbs, 0);
    try_bind_video_resume(cbs, 0);
    try_bind_video_report_size(cbs, 0);
    try_bind_video_set_codec(cbs, 0);
    cbs.video_set_codec = on_video_set_codec;
    try_bind_audio_stop_coverart_rendering(cbs, 0);
    try_bind_audio_set_client_volume(cbs, 0);
    try_bind_audio_get_format(cbs, 0);
    try_bind_report_client_request(cbs, 0);
    try_bind_display_pin(cbs, 0);
    try_bind_register_client(cbs, 0);
    try_bind_check_register(cbs, 0);

    uintptr_t *slots = reinterpret_cast<uintptr_t *>(&cbs);
    size_t num_slots = sizeof(cbs) / sizeof(uintptr_t);
    for (size_t i = 1; i < num_slots; i++) {
        if (slots[i] == 0) {
            slots[i] = reinterpret_cast<uintptr_t>(&generic_fallback_cb);
        }
    }

    raop_t *raop = raop_init(&cbs);
    if (!raop) {
        fprintf(stderr, "Error: raop_init devolvio NULL.\n");
        url_player_destroy();
    audio_destroy();
        video_destroy();
        dacp_destroy();
        WSACleanup();
        return 1;
    }
    g_raop = raop;

    g_url_raop = raop;
    raop_set_lang(raop, NULL);
    if (raop_init2(raop, 1, device_id, keyfile) != 0) {
        fprintf(stderr, "Error: raop_init2 fallo.\n");
        raop_destroy(raop);
        audio_destroy();
        video_destroy();
        dacp_destroy();
        WSACleanup();
        return 1;
    }

    raop_set_log_level(raop, LOGGER_DEBUG);
    raop_set_log_callback(raop, on_log, NULL);
    apply_raop_plist(raop, &g_cfg);

    int dnssd_err = 0;
    dnssd_t *dnssd = dnssd_init(server_name, (int)strlen(server_name), hw_addr, 6, &dnssd_err, 0);
    if (!dnssd || dnssd_err != 0) {
        fprintf(stderr, "Error: dnssd_init fallo (%d).\n", dnssd_err);
        raop_destroy(raop);
        audio_destroy();
        video_destroy();
        dacp_destroy();
        WSACleanup();
        return 1;
    }

    raop_set_dnssd(raop, dnssd);

    unsigned short port = 7000;
    dnssd_set_airplay_features(dnssd, 0, 1);  /* AirPlay video URL */
    dnssd_set_airplay_features(dnssd, 4, 1);  /* HLS */
    dnssd_set_airplay_features(dnssd, 32, 0); /* Supports initialVolume */
    dnssd_set_airplay_features(dnssd, 42, 1); /* Soporte Mirroring H.264 + H.265/HEVC */
    raop_set_dnssd(raop, dnssd);

    raop_set_plist(raop, "hls", 1);
    raop_set_plist(raop, "audio_delay_micros", 0);

    if (raop_start_httpd(raop, &port) < 0) {
        fprintf(stderr, "Error: no se pudo iniciar el servidor en puerto %u.\n", (unsigned)port);
        raop_destroy(raop);
        dnssd_destroy(dnssd);
        audio_destroy();
        video_destroy();
        dacp_destroy();
        WSACleanup();
        return 1;
    }
    raop_set_port(raop, port);

    dnssd_register_raop(dnssd, port);
    dnssd_register_airplay(dnssd, port);

    printf("Servidor escuchando en puerto TCP %u (icono activo en la bandeja del sistema).\n\n", (unsigned)port);
    fflush(stdout);

    ULONGLONG last_cfg_poll = GetTickCount64();
    int audio_was_flowing = 0;
    unsigned long prev_rx = 0, prev_dec = 0, prev_pops = 0;
    ULONGLONG pipe_stall_since = 0;
    while (g_keep_running && raop_is_running(raop)) {
        Sleep(200);
        if (video_consume_power_resume()) {
            diag_log("RED", "Reanudacion tras suspension detectada; re-registrando Bonjour/mDNS...");
            Sleep(1500);
            dnssd_unregister_raop(dnssd);
            dnssd_unregister_airplay(dnssd);
            Sleep(150);
            dnssd_register_raop(dnssd, port);
            dnssd_register_airplay(dnssd, port);
            diag_log("RED", "Servicios AirPlay/RAOP re-anunciados en puerto %u.", (unsigned)port);
        }
        if (InterlockedExchange(&g_disconnect_session_req, 0)) {
            diag_log("SESION", "Ventana cerrada: desconectando sesion AirPlay activa...");
            InterlockedExchange(&g_conn_count, 0);
            InterlockedExchange(&g_connected, 0);
            InterlockedExchange(&g_vol_restore_pending, 0);
            dacp_clear();
            audio_flush_buffer();
            if (url_player_is_active()) {
                InterlockedExchange(&g_hls_shutdown_ack, 0);
                url_player_finish_clean();
                for (int w = 0; w < 36 && g_keep_running && !g_hls_shutdown_ack; w++) {
                    Sleep(50);
                }
                if (g_hls_shutdown_ack) {
                    diag_log("SESION", "AirPlay Video detenido limpiamente; soltando ruta RTSP en 600 ms...");
                    Sleep(600);
                }
                url_player_stop();
                raop_remove_hls_connections(raop);
                raop_destroy_airplay_video(raop, -1);
            }
            raop_stop_httpd(raop);
            Sleep(150);
            unsigned short restart_port = port;
            if (raop_start_httpd(raop, &restart_port) != 0) {
                Sleep(250);
                restart_port = port;
                if (raop_start_httpd(raop, &restart_port) != 0) {
                    restart_port = 0;
                    if (raop_start_httpd(raop, &restart_port) == 0) {
                        port = restart_port;
                        dnssd_unregister_raop(dnssd);
                        dnssd_register_raop(dnssd, port);
                    }
                }
            }
            diag_log("SESION", "Sesion cerrada. Receptor listo en puerto %u.", (unsigned)port);
            continue;
        }
                ULONGLONG now = GetTickCount64();

        if (url_player_is_active()) {
            if (g_conn_count <= 0) {
                if (InterlockedIncrement(&g_url_orphan_ticks) >= 5) {
                    diag_log("CONEXION", "iPhone desconectado durante Video URL (activas=0); deteniendo reproduccion...");
                    InterlockedExchange(&g_url_orphan_ticks, 0);
                    InterlockedExchange(&g_connected, 0);
                    InterlockedExchange(&g_vol_restore_pending, 0);
                    InterlockedExchange(&g_vol_restore_sent, 0);
                    InterlockedExchange(&g_vol_probe_sent, 0);
                    g_dacp_ready_since_ms = 0;
                    g_idle_audio_pkts = 0;
                    InterlockedExchange(&g_audio_paused_ui, 0);
                    dacp_clear();
                    url_player_stop();
                    video_on_disconnect();
                    audio_flush_buffer();
                }
            } else {
                InterlockedExchange(&g_url_orphan_ticks, 0);
            }
        } else {
            InterlockedExchange(&g_url_orphan_ticks, 0);
        }

        if (g_connected && g_vol_restore_pending) {
            if (!g_vol_restore_sent) {
                if (dacp_is_ready()) {
                    if (g_dacp_ready_since_ms == 0) g_dacp_ready_since_ms = now;
                    int can_send = dacp_is_resolved() || ((now - g_dacp_ready_since_ms) >= 900);
                    if (!g_ios_vol_known && can_send && !g_vol_probe_sent) {
                        InterlockedExchange(&g_vol_probe_sent, 1);
                        int pdir = (g_cfg.volume_pct < 100) ? -1 : 1;
                        diag_log("VOL", "Consultando volumen real del iPhone via DACP (probe=%+d)...", pdir);
                        dacp_probe_volume_async(pdir, on_dacp_vol_queried);
                    }
                    if (g_ios_vol_known && can_send && now >= g_vol_restore_next_try_ms) {
                        float ios_f = (float)g_ios_vol_milli / 1000.0f;
                        float saved_f = (float)g_cfg.volume_pct / 100.0f;
                        int cur_step = (int)lround(ios_f * 16.0f);
                        int tgt_step = (int)lround(saved_f * 16.0f);
                        int delta = tgt_step - cur_step;
                        if (tgt_step == 0 && cur_step > 0) delta -= 1;
                        if (tgt_step == 16 && cur_step < 16) delta += 1;
                        InterlockedExchange(&g_vol_restore_sent, 1);
                        g_vol_restore_attempts++;
                        g_vol_restore_next_try_ms = now + 1800;
                        if (delta != 0) {
                            diag_log("VOL", "Restaurando volumen iPhone de %d%% a %d%% (%+d pasos DACP, intento %d)",
                                     (int)lround(ios_f * 100.0f), g_cfg.volume_pct, delta, g_vol_restore_attempts);
                            dacp_set_pending_volume_steps(delta);
                        } else {
                            InterlockedExchange(&g_vol_restore_pending, 0);
                        }
                    }
                }
                if (now >= g_vol_restore_deadline_ms) {
                    diag_log("VOL", "DACP no listo tras conectar (ready=%d, resolved=%d, ios_vol=%d); se mantiene volumen local %d%%",
                             dacp_is_ready(), dacp_is_resolved(), (int)g_ios_vol_known, g_cfg.volume_pct);
                    InterlockedExchange(&g_vol_restore_pending, 0);
                }
            } else if (!dacp_is_volume_busy()) {
                if (!dacp_last_vol_ok() && g_vol_restore_attempts < 2 && now < g_vol_restore_deadline_ms) {
                    InterlockedExchange(&g_vol_restore_sent, 0);
                } else {
                    InterlockedExchange(&g_vol_restore_pending, 0);
                }
            }
        }

        if (g_connected) {
            unsigned long rx = 0, dec = 0, pops = 0, whr = 0, age = 0;
            int ring_b = 0, preb = 0, av_err = 0;
            audio_get_diag(&rx, &dec, &pops, &ring_b, &preb, &av_err, &whr, &age);

            if (rx > 0 && age < 500) {
                if (!audio_was_flowing) {
                    audio_was_flowing = 1;
                    diag_log("DIAG-AUDIO", "Flujo activo (rx=%lu dec=%lu pops=%lu ring=%d)", rx, dec, pops, ring_b);
                }
                if (rx > prev_rx && (dec == prev_dec || pops == prev_pops)) {
                    if (pipe_stall_since == 0) pipe_stall_since = now;
                    else if (now - pipe_stall_since >= 1800) {
                        diag_log("DIAG-PIPE", "Llegan paquetes pero salida frenada | rx=%lu dec=%lu pops=%lu ring=%d prebuf=%d av_err=%d wasapi_hr=0x%08lX",
                                 rx, dec, pops, ring_b, preb, av_err, whr);
                        pipe_stall_since = now + 10000;
                    }
                } else {
                    pipe_stall_since = 0;
                }
            } else if (audio_was_flowing && age >= 1500) {
                audio_was_flowing = 0;
                pipe_stall_since = 0;
                diag_log("DIAG-STALL", "Sin paquetes hace %lu ms | rx=%lu dec=%lu pops=%lu ring=%d prebuf=%d av_err=%d wasapi_hr=0x%08lX flushes=%ld paused_ui=%ld",
                         age, rx, dec, pops, ring_b, preb, av_err, whr, g_audio_flushes, g_audio_paused_ui);
            }
            prev_rx = rx;
            prev_dec = dec;
            prev_pops = pops;
        } else {
            audio_was_flowing = 0;
            pipe_stall_since = 0;
        }

        if (now - last_cfg_poll >= 500) {
            last_cfg_poll = now;
            if (config_check_reload(g_cfg_path, &g_cfg)) {
                video_apply_config(&g_cfg);
                audio_set_max_latency_ms(g_cfg.audio_buffer_ms);
                apply_raop_plist(raop, &g_cfg);
                int nw = 0, nh = 0, nfps = 0;
                config_resolve_video(&g_cfg, &nw, &nh, &nfps);
                printf("[CONFIG] Recargado desde archivo: preset=%s (%dx%d @ %dfps) | vsync=%d | aspect=%d | audio=%dms\n",
                       g_cfg.preset, nw, nh, nfps, g_cfg.vsync, g_cfg.lock_aspect, g_cfg.audio_buffer_ms);
                fflush(stdout);
            }
        }
    }

    printf("\nCerrando receptor...\n");
    fflush(stdout);
    dnssd_unregister_raop(dnssd);
    dnssd_unregister_airplay(dnssd);
    raop_destroy(raop);
    dnssd_destroy(dnssd);
    audio_destroy();
    video_destroy();
    dacp_destroy();
    if (g_log_fp) { fclose(g_log_fp); g_log_fp = NULL; }
    if (g_log_lock_ready) { DeleteCriticalSection(&g_log_lock); g_log_lock_ready = 0; }
    WSACleanup();
    return 0;
}