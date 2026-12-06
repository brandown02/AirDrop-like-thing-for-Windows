#define _WIN32_WINNT 0x0600
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <winhttp.h>
#include <objidl.h>
#include <gdiplus.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <string>
#include <stdarg.h>
#include <algorithm>
#include <deque>
#include <vector>

extern "C" {
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#include <libswscale/swscale.h>
#include <libswresample/swresample.h>
#include <libavutil/avutil.h>
#include <libavutil/channel_layout.h>
#include <libavutil/opt.h>
}

#include "url_player.h"
#include "video_d3d11.h"
#include "audio_wasapi.h"

extern "C" void airplay_diag_url(const char *msg);

static void up_log(const char *fmt, ...) {
    char buf[512];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    airplay_diag_url(buf);
}

struct UpSubCue {
    double start_s;
    double end_s;
    std::wstring text;
};

struct UrlPlayerState {
    CRITICAL_SECTION lock;
    int lock_ready;
    HANDLE thread;
    volatile LONG active;
    volatile LONG stop_req;
    volatile LONG generation;
    std::vector<UpSubCue> subs;
    LONG subs_gen;
    int subs_enabled;
    int last_sub_idx;

    std::string url;
    double start_pos;
    double duration;
    double position;
    int ready;
    int finished;
    int paused;
    int seek_pending;
    double seek_target;
    double seek_hold_pos;
    ULONGLONG seek_hold_until_ms;
    UrlPlayerEosCb on_eos;

    /* Estado del overlay HUD */
    float hud_alpha;
    ULONGLONG hud_wake_until_ms;
    int hud_hover;
    int hud_pressed;
    int hud_dragging;
    int hud_vol_dragging;
    int hud_mouse_inside;
    float hud_pre_mute_vol;
    int hud_vw;
    int hud_vh;
    int hud_is_fs;
    int hud_is_topmost;
    float hud_pp_val;
    float hud_pp_vel;
    float hud_pp_flash;
    int hud_pp_inited;
    int hud_pp_prev_paused;
    float hud_vol_expand;
    float hud_vol_vis_frac;
    float hud_vol_last_val;
    int hud_vol_vis_inited;
    ULONGLONG hud_vol_active_until_ms;
    float hud_prog_expand;
    float hud_prog_vis_frac;
    double hud_prog_last_pos;
    int hud_prog_vis_inited;
    ULONGLONG hud_prog_active_until_ms;
    double hud_drag_pos;
    double last_hud_sec;
};

static UrlPlayerState g_up;

static double up_qpc_sec(void) {
    static LARGE_INTEGER freq = {0};
    if (freq.QuadPart == 0) QueryPerformanceFrequency(&freq);
    LARGE_INTEGER now;
    QueryPerformanceCounter(&now);
    return (double)now.QuadPart / (double)freq.QuadPart;
}

static inline float up_clampf(float v, float lo, float hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

static int up_interrupt_cb(void *opaque) {
    LONG my_gen = (LONG)(intptr_t)opaque;
    return (g_up.stop_req || g_up.generation != my_gen) ? 1 : 0;
}

static void up_format_time(double sec, int neg, wchar_t *buf, int cap) {
    if (sec < 0.0) sec = 0.0;
    int total = (int)(sec + 0.5);
    int h = total / 3600;
    int m = (total % 3600) / 60;
    int s = total % 60;
    if (h > 0) {
        swprintf(buf, (size_t)cap, neg ? L"-%d:%02d:%02d" : L"%d:%02d:%02d", h, m, s);
    } else {
        swprintf(buf, (size_t)cap, neg ? L"-%d:%02d" : L"%d:%02d", m, s);
    }
}

static void up_add_round_rect(Gdiplus::GraphicsPath &p, float x, float y, float w, float h, float r) {
    float d = r * 2.0f;
    if (d > w) d = w;
    if (d > h) d = h;
    if (d < 1.0f) {
        p.AddRectangle(Gdiplus::RectF(x, y, w, h));
        return;
    }
    p.AddArc(x, y, d, d, 180.0f, 90.0f);
    p.AddArc(x + w - d, y, d, d, 270.0f, 90.0f);
    p.AddArc(x + w - d, y + h - d, d, d, 0.0f, 90.0f);
    p.AddArc(x, y + h - d, d, d, 90.0f, 90.0f);
    p.CloseFigure();
}

static int up_hud_hit_test_locked(float ux, float uy) {
    if (ux < 20.0f || ux > 940.0f || uy < 8.0f || uy > 118.0f) return URL_HUD_NONE;
    if (ux >= 44.0f && ux <= 916.0f && uy >= 14.0f && uy <= 50.0f && g_up.duration > 0.5) {
        return URL_HUD_BAR;
    }
    if (uy >= 58.0f && uy <= 106.0f) {
        if (ux >= 306.0f && ux <= 410.0f) return URL_HUD_REW10;
        if (ux >= 550.0f && ux <= 654.0f) return URL_HUD_FWD30;
    }
    float dx = ux - 480.0f;
    float dy = uy - 82.0f;
    if (dx * dx + dy * dy <= 28.0f * 28.0f) return URL_HUD_PLAYPAUSE;
    return URL_HUD_NONE;
}

static double up_bar_pos_from_x_locked(float ux) {
    float frac = up_clampf((ux - 54.0f) / 852.0f, 0.0f, 1.0f);
    return frac * g_up.duration;
}

struct UpPktQueue {
    CRITICAL_SECTION cs;
    std::deque<AVPacket *> q;
    size_t total_bytes;
    int eof;
    int abort;
    volatile LONG serial;
};

static void up_pq_init(UpPktQueue *pq) {
    InitializeCriticalSection(&pq->cs);
    pq->total_bytes = 0;
    pq->eof = 0;
    pq->abort = 0;
    pq->serial = 1;
}

static void up_pq_clear(UpPktQueue *pq) {
    EnterCriticalSection(&pq->cs);
    while (!pq->q.empty()) {
        AVPacket *p = pq->q.front();
        pq->q.pop_front();
        av_packet_free(&p);
    }
    pq->total_bytes = 0;
    InterlockedIncrement(&pq->serial);
    LeaveCriticalSection(&pq->cs);
}

static void up_pq_destroy(UpPktQueue *pq) {
    up_pq_clear(pq);
    DeleteCriticalSection(&pq->cs);
}

static void up_pq_push(UpPktQueue *pq, AVPacket *pkt) {
    EnterCriticalSection(&pq->cs);
    if (pq->abort) {
        LeaveCriticalSection(&pq->cs);
        av_packet_free(&pkt);
        return;
    }
    pq->q.push_back(pkt);
    if (pkt->size > 0) pq->total_bytes += (size_t)pkt->size;
    LeaveCriticalSection(&pq->cs);
}

static int up_pq_pop(UpPktQueue *pq, AVPacket **out_pkt, LONG *out_serial) {
    EnterCriticalSection(&pq->cs);
    if (pq->abort) {
        LeaveCriticalSection(&pq->cs);
        return -1;
    }
    if (!pq->q.empty()) {
        AVPacket *p = pq->q.front();
        pq->q.pop_front();
        if (p->size > 0 && pq->total_bytes >= (size_t)p->size) {
            pq->total_bytes -= (size_t)p->size;
        } else {
            pq->total_bytes = 0;
        }
        *out_pkt = p;
        *out_serial = pq->serial;
        LeaveCriticalSection(&pq->cs);
        return 1;
    }
    if (pq->eof) {
        LeaveCriticalSection(&pq->cs);
        return -2;
    }
    LeaveCriticalSection(&pq->cs);
    return 0;
}

static void up_pq_stats(UpPktQueue *pq, size_t *count, size_t *bytes) {
    EnterCriticalSection(&pq->cs);
    if (count) *count = pq->q.size();
    if (bytes) *bytes = pq->total_bytes;
    LeaveCriticalSection(&pq->cs);
}

static void up_pq_set_eof(UpPktQueue *pq, int v) {
    EnterCriticalSection(&pq->cs);
    pq->eof = v;
    LeaveCriticalSection(&pq->cs);
}

static void up_pq_set_abort(UpPktQueue *pq, int v) {
    EnterCriticalSection(&pq->cs);
    pq->abort = v;
    LeaveCriticalSection(&pq->cs);
}

struct UpSession {
    LONG my_gen;
    AVCodecContext *v_ctx;
    AVCodecContext *a_ctx;
    double v_tb;
    double a_tb;
    double v_frame_dur;
    double init_start;
    int is_local_proxy;

    UpPktQueue vq;
    UpPktQueue aq;

    CRITICAL_SECTION clk_lock;
    int base_start_set;
    double base_start_sec;
    int has_audio_clock;
    double audio_pts_end;

    volatile LONG wait_first_video;
    double wait_video_since;
    volatile LONG need_pause_frame;
    volatile LONG v_eof_idle;
    volatile LONG a_eof_idle;
    volatile LONG seek_skip_active;
    volatile LONG a_seek_skip_active;
    double slice_start_sec;
    double seek_goal_pts;
    std::vector<double> kf_times;
    volatile LONG v_done;
    volatile LONG a_done;
};

static DWORD WINAPI up_audio_thread(LPVOID param) {
    UpSession *s = (UpSession *)param;
    AVFrame *a_frame = av_frame_alloc();
    SwrContext *swr = NULL;
    int swr_rate = 0, swr_fmt = -1, swr_ch = 0;
    uint8_t *pcm_buf = NULL;
    int pcm_cap = 0;
    LONG local_serial = 1;
    int was_paused = 0;
    int a_skipped_post_seek = 0;

    if (!a_frame) {
        InterlockedExchange(&s->a_done, 1);
        return 0;
    }

    while (!g_up.stop_req && g_up.generation == s->my_gen) {
        int is_paused = 0;
        EnterCriticalSection(&g_up.lock);
        is_paused = g_up.paused;
        LeaveCriticalSection(&g_up.lock);

        if (is_paused) {
            if (!was_paused) {
                audio_flush_buffer();
                EnterCriticalSection(&s->clk_lock);
                s->has_audio_clock = 0;
                LeaveCriticalSection(&s->clk_lock);
                was_paused = 1;
            }
            Sleep(12);
            continue;
        }
        was_paused = 0;

        AVPacket *pkt = NULL;
        LONG pkt_serial = local_serial;
        int pop_r = up_pq_pop(&s->aq, &pkt, &pkt_serial);
        if (pop_r == -1) break;
        if (pop_r == -2) {
            InterlockedExchange(&s->a_eof_idle, 1);
            Sleep(8);
            continue;
        }
        if (pop_r == 0) {
            InterlockedExchange(&s->a_eof_idle, 0);
            Sleep(4);
            continue;
        }
        InterlockedExchange(&s->a_eof_idle, 0);

        if (pkt_serial != local_serial) {
            avcodec_flush_buffers(s->a_ctx);
            audio_flush_buffer();
            EnterCriticalSection(&s->clk_lock);
            s->has_audio_clock = 0;
            LeaveCriticalSection(&s->clk_lock);
            a_skipped_post_seek = 0;
            local_serial = pkt_serial;
        }

        int sret = avcodec_send_packet(s->a_ctx, pkt);
        av_packet_free(&pkt);
        if (sret != 0) continue;

        while (!g_up.stop_req && g_up.generation == s->my_gen) {
            int ar = avcodec_receive_frame(s->a_ctx, a_frame);
            if (ar != 0) break;

            if (s->a_seek_skip_active && a_frame->best_effort_timestamp != AV_NOPTS_VALUE) {
                double raw_a0 = (double)a_frame->best_effort_timestamp / (double)AV_TIME_BASE;
                double rel_a0 = 0.0, goal_a0 = 0.0;
                EnterCriticalSection(&s->clk_lock);
                if (!s->base_start_set) {
                    if (s->slice_start_sec > 0.5) {
                        s->base_start_sec = (raw_a0 < s->slice_start_sec * 0.5) ? (raw_a0 - s->slice_start_sec) : 0.0;
                    } else {
                        s->base_start_sec = (s->init_start < 1.0 && raw_a0 > 5.0) ? raw_a0 : 0.0;
                    }
                    s->base_start_set = 1;
                }
                rel_a0 = raw_a0 - s->base_start_sec;
                goal_a0 = s->seek_goal_pts;
                LeaveCriticalSection(&s->clk_lock);
                if (rel_a0 < goal_a0 - 0.08 && a_skipped_post_seek < 600 &&
                    !g_up.stop_req && g_up.generation == s->my_gen && s->aq.serial == local_serial) {
                    a_skipped_post_seek++;
                    av_frame_unref(a_frame);
                    continue;
                }
                InterlockedExchange(&s->a_seek_skip_active, 0);
                a_skipped_post_seek = 0;
            }

            int brk_a = 0;
            while (!g_up.stop_req && g_up.generation == s->my_gen &&
                   (s->wait_first_video || audio_get_buffered_ms() > 280)) {
                if (s->wait_first_video && (up_qpc_sec() - s->wait_video_since) > 3.5) {
                    InterlockedExchange(&s->wait_first_video, 0);
                }
                EnterCriticalSection(&g_up.lock);
                brk_a = g_up.paused;
                LeaveCriticalSection(&g_up.lock);
                if (brk_a || s->aq.serial != local_serial) break;
                Sleep(5);
            }
            if (brk_a || g_up.stop_req || g_up.generation != s->my_gen || s->aq.serial != local_serial) {
                av_frame_unref(a_frame);
                break;
            }

            int in_ch = (a_frame->ch_layout.nb_channels > 0) ? a_frame->ch_layout.nb_channels : 2;
            if (!swr || swr_rate != a_frame->sample_rate || swr_fmt != a_frame->format || swr_ch != in_ch) {
                if (swr) swr_free(&swr);
                AVChannelLayout out_layout, in_layout;
                av_channel_layout_default(&out_layout, 2);
                if (a_frame->ch_layout.nb_channels > 0) {
                    av_channel_layout_copy(&in_layout, &a_frame->ch_layout);
                } else {
                    av_channel_layout_default(&in_layout, 2);
                }
                if (swr_alloc_set_opts2(
                        &swr,
                        &out_layout, AV_SAMPLE_FMT_S16, 44100,
                        &in_layout, (AVSampleFormat)a_frame->format, a_frame->sample_rate,
                        0, NULL) == 0) {
                    if (swr_init(swr) == 0) {
                        swr_rate = a_frame->sample_rate;
                        swr_fmt = a_frame->format;
                        swr_ch = in_ch;
                    } else {
                        swr_free(&swr);
                    }
                }
                av_channel_layout_uninit(&out_layout);
                av_channel_layout_uninit(&in_layout);
            }

            if (swr) {
                int max_out = (int)av_rescale_rnd(
                    swr_get_delay(swr, a_frame->sample_rate) + a_frame->nb_samples,
                    44100, a_frame->sample_rate, AV_ROUND_UP
                ) + 16;
                int need_bytes = max_out * 4;
                if (need_bytes > pcm_cap) {
                    uint8_t *nb = (uint8_t *)realloc(pcm_buf, (size_t)need_bytes);
                    if (nb) { pcm_buf = nb; pcm_cap = need_bytes; }
                }
                if (pcm_buf && max_out > 0) {
                    uint8_t *out_planes[1] = { pcm_buf };
                    int got = swr_convert(swr, out_planes, max_out, (const uint8_t **)a_frame->extended_data, a_frame->nb_samples);
                    if (got > 0 && s->aq.serial == local_serial && !g_up.stop_req && g_up.generation == s->my_gen) {
                        audio_push_raw_pcm(pcm_buf, got * 4);

                        double pos_audio_only = -1.0;
                        EnterCriticalSection(&s->clk_lock);
                        if (a_frame->best_effort_timestamp != AV_NOPTS_VALUE) {
                            double raw_a = (double)a_frame->best_effort_timestamp / (double)AV_TIME_BASE;
                            if (!s->base_start_set) {
                                if (s->slice_start_sec > 0.5) {
                                    s->base_start_sec = (raw_a < s->slice_start_sec * 0.5) ? (raw_a - s->slice_start_sec) : 0.0;
                                } else {
                                    s->base_start_sec = (s->init_start < 1.0 && raw_a > 5.0) ? raw_a : 0.0;
                                }
                                s->base_start_set = 1;
                            }
                            double rel_a = raw_a - s->base_start_sec;
                            s->audio_pts_end = rel_a + (double)got / 44100.0;
                            s->has_audio_clock = 1;
                        } else if (s->has_audio_clock) {
                            s->audio_pts_end += (double)got / 44100.0;
                        }
                        if (!s->v_ctx && s->has_audio_clock) {
                            pos_audio_only = s->audio_pts_end - (double)audio_get_buffered_ms() / 1000.0;
                        }
                        LeaveCriticalSection(&s->clk_lock);

                        if (pos_audio_only >= 0.0) {
                            EnterCriticalSection(&g_up.lock);
                            g_up.position = pos_audio_only;
                            LeaveCriticalSection(&g_up.lock);
                        }
                    }
                }
            }
            av_frame_unref(a_frame);
        }
    }

    if (swr) swr_free(&swr);
    free(pcm_buf);
    av_frame_free(&a_frame);
    InterlockedExchange(&s->a_done, 1);
    return 0;
}

static DWORD WINAPI up_video_thread(LPVOID param) {
    UpSession *s = (UpSession *)param;
    AVFrame *v_frame = av_frame_alloc();
    SwsContext *sws = NULL;
    uint8_t *bgra = NULL;
    int bgra_w = 0, bgra_h = 0, sws_w = 0, sws_h = 0, sws_fmt = -1, sws_range = -1, sws_cs = -1;
    LONG local_serial = 1;
    int clock_synced = 0;
    double clock_base_pts = 0.0;
    double clock_base_wall = 0.0;
    int was_paused = 0;
    int dropped_streak = 0;
    int wait_video_keyframe = 0;
    int skipped_nonkey = 0;
    int skipped_post_seek = 0;
    double last_rel_pts = s->init_start;
    double prev_rel_pts = -1.0;

    if (!v_frame) {
        InterlockedExchange(&s->wait_first_video, 0);
        InterlockedExchange(&s->v_done, 1);
        return 0;
    }

    while (!g_up.stop_req && g_up.generation == s->my_gen) {
        int is_paused = 0;
        EnterCriticalSection(&g_up.lock);
        is_paused = g_up.paused;
        LeaveCriticalSection(&g_up.lock);
        int need_pf = s->need_pause_frame ? 1 : 0;

        if (is_paused && !need_pf) {
            was_paused = 1;
            clock_synced = 0;
            Sleep(12);
            continue;
        }
        if (!is_paused && was_paused) {
            was_paused = 0;
            clock_synced = 0;
        }

        AVPacket *pkt = NULL;
        LONG pkt_serial = local_serial;
        int pop_r = up_pq_pop(&s->vq, &pkt, &pkt_serial);
        if (pop_r == -1) break;
        if (pop_r == -2) {
            if (s->wait_first_video) InterlockedExchange(&s->wait_first_video, 0);
            if (s->seek_skip_active) InterlockedExchange(&s->seek_skip_active, 0);
            InterlockedExchange(&s->v_eof_idle, 1);
            Sleep(8);
            continue;
        }
        if (pop_r == 0) {
            InterlockedExchange(&s->v_eof_idle, 0);
            Sleep(4);
            continue;
        }
        InterlockedExchange(&s->v_eof_idle, 0);

        if (pkt_serial != local_serial) {
            avcodec_flush_buffers(s->v_ctx);
            clock_synced = 0;
            dropped_streak = 0;
            wait_video_keyframe = 0;
            skipped_nonkey = 0;
            skipped_post_seek = 0;
            prev_rel_pts = -1.0;
            local_serial = pkt_serial;
        }

        if (wait_video_keyframe) {
            if ((pkt->flags & AV_PKT_FLAG_KEY) || skipped_nonkey >= 180) {
                wait_video_keyframe = 0;
            } else {
                skipped_nonkey++;
                av_packet_free(&pkt);
                continue;
            }
        }

        int sret = avcodec_send_packet(s->v_ctx, pkt);
        av_packet_free(&pkt);
        if (sret != 0) continue;

        while (!g_up.stop_req && g_up.generation == s->my_gen) {
            int vr = avcodec_receive_frame(s->v_ctx, v_frame);
            if (vr != 0) break;

            double rel_pts = last_rel_pts;
            if (v_frame->best_effort_timestamp != AV_NOPTS_VALUE) {
                double raw_v = (double)v_frame->best_effort_timestamp / (double)AV_TIME_BASE;
                EnterCriticalSection(&s->clk_lock);
                if (!s->base_start_set) {
                    if (s->slice_start_sec > 0.5) {
                        s->base_start_sec = (raw_v < s->slice_start_sec * 0.5) ? (raw_v - s->slice_start_sec) : 0.0;
                    } else {
                        s->base_start_sec = (s->init_start < 1.0 && raw_v > 5.0) ? raw_v : 0.0;
                    }
                    s->base_start_set = 1;
                }
                rel_pts = raw_v - s->base_start_sec;
                LeaveCriticalSection(&s->clk_lock);
                if (rel_pts < 0.0) rel_pts = 0.0;
                last_rel_pts = rel_pts;
            } else {
                double fd = (v_frame->duration > 0) ? ((double)v_frame->duration / (double)AV_TIME_BASE) : s->v_frame_dur;
                if (fd < 0.005 || fd > 0.25) fd = s->v_frame_dur;
                last_rel_pts += fd;
                rel_pts = last_rel_pts;
            }

            int pts_jump = (prev_rel_pts >= 0.0 && fabs(rel_pts - prev_rel_pts) > 1.0);
            prev_rel_pts = rel_pts;

            need_pf = s->need_pause_frame ? 1 : 0;
            if (s->seek_skip_active) {
                double goal = 0.0;
                EnterCriticalSection(&s->clk_lock);
                goal = s->seek_goal_pts;
                LeaveCriticalSection(&s->clk_lock);
                if (!need_pf && rel_pts < goal - 0.08 && skipped_post_seek < 480 &&
                    !g_up.stop_req && g_up.generation == s->my_gen && s->vq.serial == local_serial) {
                    skipped_post_seek++;
                    av_frame_unref(v_frame);
                    continue;
                }
                InterlockedExchange(&s->seek_skip_active, 0);
                skipped_post_seek = 0;
                clock_synced = 0;
                EnterCriticalSection(&g_up.lock);
                if (!g_up.seek_pending) g_up.seek_hold_until_ms = 0;
                LeaveCriticalSection(&g_up.lock);
            }
            if (s->wait_first_video) {
                InterlockedExchange(&s->wait_first_video, 0);
                clock_synced = 0;
                dropped_streak = 0;
            }
            if (!need_pf) {
                double now_s = up_qpc_sec();
                if (!clock_synced || pts_jump) {
                    clock_base_pts = rel_pts;
                    clock_base_wall = now_s;
                    clock_synced = 1;
                    dropped_streak = 0;
                }
                double wall_clk = clock_base_pts + (now_s - clock_base_wall);

                int has_a = 0;
                double a_end = 0.0;
                EnterCriticalSection(&s->clk_lock);
                has_a = s->has_audio_clock;
                a_end = s->audio_pts_end;
                LeaveCriticalSection(&s->clk_lock);

                int aud_locked = 0;
                if (has_a) {
                    double aud_clk = a_end - (double)audio_get_buffered_ms() / 1000.0;
                    double diff = aud_clk - wall_clk;
                    if (fabs(aud_clk - rel_pts) < 6.0) {
                        aud_locked = 1;
                        if (fabs(diff) >= 0.25) {
                            clock_base_pts = aud_clk;
                            clock_base_wall = now_s;
                            wall_clk = aud_clk;
                        } else if (fabs(diff) > 0.015) {
                            clock_base_pts += diff * 0.20;
                            wall_clk = clock_base_pts + (now_s - clock_base_wall);
                        }
                    }
                }

                double delay = rel_pts - wall_clk;
                if ((!aud_locked && (delay > 1.5 || delay < -1.5)) ||
                    (aud_locked && (delay > 6.0 || delay < -6.0))) {
                    clock_base_pts = rel_pts;
                    clock_base_wall = now_s;
                    delay = 0.0;
                    dropped_streak = 0;
                }
                if (delay > 0.001) {
                    dropped_streak = 0;
                    double target_wall = now_s + delay;
                    while (!g_up.stop_req && g_up.generation == s->my_gen) {
                        double rem = target_wall - up_qpc_sec();
                        if (rem <= 0.0004) break;
                        int brk = 0;
                        EnterCriticalSection(&g_up.lock);
                        brk = g_up.paused;
                        LeaveCriticalSection(&g_up.lock);
                        if (brk || s->vq.serial != local_serial) break;
                        if (rem > 0.014) Sleep(8);
                        else if (rem > 0.002) Sleep(1);
                        else Sleep(0);
                    }
                } else if (delay < -0.15 && dropped_streak < 12) {
                    dropped_streak++;
                    av_frame_unref(v_frame);
                    continue;
                } else {
                    dropped_streak = 0;
                }
            }

            if (g_up.stop_req || g_up.generation != s->my_gen || s->vq.serial != local_serial) {
                av_frame_unref(v_frame);
                break;
            }

            int w = v_frame->width;
            int h = v_frame->height;
            if (w > 0 && h > 0 && v_frame->data[0] != NULL && v_frame->linesize[0] > 0) {
                AVPixelFormat src_fmt = (AVPixelFormat)v_frame->format;
                int src_range = (v_frame->color_range == AVCOL_RANGE_JPEG) ? 1 : 0;
                if (src_fmt == AV_PIX_FMT_YUVJ420P) { src_fmt = AV_PIX_FMT_YUV420P; src_range = 1; }
                else if (src_fmt == AV_PIX_FMT_YUVJ422P) { src_fmt = AV_PIX_FMT_YUV422P; src_range = 1; }
                else if (src_fmt == AV_PIX_FMT_YUVJ444P) { src_fmt = AV_PIX_FMT_YUV444P; src_range = 1; }
                int cs = (v_frame->colorspace == AVCOL_SPC_BT470BG || v_frame->colorspace == AVCOL_SPC_SMPTE170M)
                         ? SWS_CS_ITU601 : SWS_CS_ITU709;

                if (src_fmt == AV_PIX_FMT_YUV420P && (w & 1) == 0 && (h & 1) == 0 &&
                    v_frame->data[1] != NULL && v_frame->data[2] != NULL) {
                    video_feed_yuv420_url(
                        v_frame->data[0], v_frame->linesize[0],
                        v_frame->data[1], v_frame->linesize[1],
                        v_frame->data[2], v_frame->linesize[2],
                        w, h, src_range, (cs == SWS_CS_ITU601) ? 1 : 0
                    );
                } else if (!sws || sws_w != w || sws_h != h || sws_fmt != (int)src_fmt || sws_range != src_range || sws_cs != cs) {
                    if (sws) sws_freeContext(sws);
                    sws = sws_getContext(w, h, src_fmt, w, h, AV_PIX_FMT_BGRA, SWS_BILINEAR, NULL, NULL, NULL);
                    if (sws) {
                        const int *inv_tbl = sws_getCoefficients(cs);
                        const int *dst_tbl = sws_getCoefficients(SWS_CS_ITU709);
                        sws_setColorspaceDetails(sws, inv_tbl, src_range, dst_tbl, 1, 0, 1 << 16, 1 << 16);
                        sws_w = w; sws_h = h; sws_fmt = (int)src_fmt; sws_range = src_range; sws_cs = cs;
                    }
                }
                if (!(src_fmt == AV_PIX_FMT_YUV420P && (w & 1) == 0 && (h & 1) == 0 &&
                      v_frame->data[1] != NULL && v_frame->data[2] != NULL) && sws) {
                    if (w != bgra_w || h != bgra_h || !bgra) {
                        free(bgra);
                        bgra = (uint8_t *)malloc((size_t)w * (size_t)h * 4);
                        bgra_w = w; bgra_h = h;
                    }
                    if (bgra) {
                        uint8_t *dst_p[1] = { bgra };
                        int dst_l[1] = { w * 4 };
                        sws_scale(sws, v_frame->data, v_frame->linesize, 0, h, dst_p, dst_l);
                        video_feed_bgra_url(bgra, w, h, w * 4);
                    }
                }
            }

            EnterCriticalSection(&g_up.lock);
            if (!g_up.seek_pending && GetTickCount64() >= g_up.seek_hold_until_ms) {
                g_up.position = rel_pts;
            }
            LeaveCriticalSection(&g_up.lock);

            if (need_pf) {
                InterlockedExchange(&s->need_pause_frame, 0);
                av_frame_unref(v_frame);
                break;
            }
            av_frame_unref(v_frame);
        }
    }

    if (sws) sws_freeContext(sws);
    free(bgra);
    av_frame_free(&v_frame);
    InterlockedExchange(&s->wait_first_video, 0);
    InterlockedExchange(&s->v_done, 1);
    return 0;
}

/* ==========================================================
 * Mini-proxy HLS VOD en RAM (evita bug de seek fMP4 en hls.c de FFmpeg 7.1)
 * ========================================================== */
struct UpHlsSeg {
    double start_sec;
    double dur_sec;
    std::string url;
    std::string map_line;
    std::string key_line;
    std::string byterange_line;
    int discontinuity;
};

struct UpHlsTrack {
    int valid;
    int is_vod;
    int media_seq;
    int target_dur;
    double total_dur;
    std::vector<std::string> headers;
    std::vector<UpHlsSeg> segs;
};

struct UpHlsLocalProxy {
    CRITICAL_SECTION cs;
    int cs_ready;
    SOCKET listen_sock;
    uint16_t port;
    HANDLE thread;
    volatile LONG stop;
    int active;
    double total_dur;
    UpHlsTrack video;
    UpHlsTrack audio;
    std::string cur_master;
    std::string cur_video;
    std::string cur_audio;
    int slice_seq;
    LONG my_gen;
    int proxy_video_segs;
    int video_is_mp4;
    std::string referer;
};

static std::string up_trim(const std::string &s) {
    size_t a = 0, b = s.size();
    while (a < b && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r' || s[a] == '\n')) a++;
    while (b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r' || s[b - 1] == '\n')) b--;
    return s.substr(a, b - a);
}

static std::string up_resolve_url(const std::string &base, const std::string &raw_rel) {
    std::string rel = up_trim(raw_rel);
    if (rel.empty()) return rel;
    if (rel.rfind("http://", 0) == 0 || rel.rfind("https://", 0) == 0) return rel;
    size_t sc = base.find("://");
    if (sc == std::string::npos) return rel;
    std::string scheme = base.substr(0, sc + 1);
    if (rel.rfind("//", 0) == 0) return scheme + rel;
    size_t ps = base.find('/', sc + 3);
    std::string origin = (ps == std::string::npos) ? base : base.substr(0, ps);
    if (rel[0] == '/') return origin + rel;
    size_t cut = base.find_first_of("?#", sc + 3);
    std::string clean = (cut == std::string::npos) ? base : base.substr(0, cut);
    size_t ls = clean.rfind('/');
    std::string dir = (ls == std::string::npos || ls < sc + 3) ? (origin + "/") : clean.substr(0, ls + 1);
    return dir + rel;
}

static std::string up_extract_attr(const std::string &line, const char *key) {
    std::string pat = std::string(key) + "=";
    size_t pos = 0;
    while ((pos = line.find(pat, pos)) != std::string::npos) {
        if (pos == 0 || line[pos - 1] == ',' || line[pos - 1] == ':' || line[pos - 1] == ' ') {
            pos += pat.size();
            if (pos >= line.size()) return std::string();
            if (line[pos] == '"') {
                size_t endq = line.find('"', pos + 1);
                if (endq == std::string::npos) return std::string();
                return line.substr(pos + 1, endq - pos - 1);
            } else {
                size_t endc = line.find(',', pos);
                if (endc == std::string::npos) endc = line.size();
                return up_trim(line.substr(pos, endc - pos));
            }
        }
        pos += pat.size();
    }
    return std::string();
}

static std::string up_rewrite_uri_attr(const std::string &line, const std::string &base_url) {
    size_t pos = line.find("URI=\"");
    if (pos == std::string::npos) return line;
    size_t val_start = pos + 5;
    size_t val_end = line.find('"', val_start);
    if (val_end == std::string::npos) return line;
    std::string resolved = up_resolve_url(base_url, line.substr(val_start, val_end - val_start));
    return line.substr(0, val_start) + resolved + line.substr(val_end);
}

static int up_http_get_text(const std::string &url, std::string &out_body, std::string &out_final_url) {
    out_body.clear();
    out_final_url = url;
    int wlen = MultiByteToWideChar(CP_UTF8, 0, url.c_str(), -1, NULL, 0);
    if (wlen <= 1) return 0;
    std::wstring wurl((size_t)wlen, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, url.c_str(), -1, &wurl[0], wlen);
    if (!wurl.empty() && wurl.back() == L'\0') wurl.pop_back();

    URL_COMPONENTSW uc;
    memset(&uc, 0, sizeof(uc));
    uc.dwStructSize = sizeof(uc);
    wchar_t host[256] = {0};
    wchar_t path[2048] = {0};
    uc.lpszHostName = host;
    uc.dwHostNameLength = 256;
    uc.lpszUrlPath = path;
    uc.dwUrlPathLength = 2048;
    if (!WinHttpCrackUrl(wurl.c_str(), (DWORD)wurl.size(), 0, &uc)) return 0;

    HINTERNET hSess = WinHttpOpen(
        L"Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
        WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, NULL, NULL, 0
    );
    if (!hSess) return 0;
    WinHttpSetTimeouts(hSess, 4000, 4000, 4000, 5000);

    HINTERNET hConn = WinHttpConnect(hSess, host, uc.nPort, 0);
    HINTERNET hReq = NULL;
    int ok = 0;
    if (hConn) {
        DWORD flags = (uc.nScheme == INTERNET_SCHEME_HTTPS) ? WINHTTP_FLAG_SECURE : 0;
        hReq = WinHttpOpenRequest(hConn, L"GET", path, NULL, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, flags);
    }
    if (hReq &&
        WinHttpSendRequest(hReq, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
        WinHttpReceiveResponse(hReq, NULL)) {
        DWORD status = 0, st_sz = sizeof(status);
        WinHttpQueryHeaders(hReq, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                            WINHTTP_HEADER_NAME_BY_INDEX, &status, &st_sz, WINHTTP_NO_HEADER_INDEX);
        if (status == 200) {
            wchar_t final_w[2048] = {0};
            DWORD fw_sz = sizeof(final_w);
            if (WinHttpQueryOption(hReq, WINHTTP_OPTION_URL, final_w, &fw_sz)) {
                int ulen = WideCharToMultiByte(CP_UTF8, 0, final_w, -1, NULL, 0, NULL, NULL);
                if (ulen > 1) {
                    std::string fu((size_t)ulen - 1, '\0');
                    WideCharToMultiByte(CP_UTF8, 0, final_w, -1, &fu[0], ulen, NULL, NULL);
                    out_final_url = fu;
                }
            }
            DWORD avail = 0;
            while (WinHttpQueryDataAvailable(hReq, &avail) && avail > 0) {
                std::string chunk(avail, '\0');
                DWORD rd = 0;
                if (WinHttpReadData(hReq, &chunk[0], avail, &rd) && rd > 0) {
                    int first_chunk = out_body.empty() ? 1 : 0;
                    out_body.append(chunk.data(), rd);
                    if (first_chunk && out_body.size() >= 7 && out_body.find("#EXTM3U") == std::string::npos) {
                        out_body.clear();
                        break;
                    }
                    if (out_body.size() > 2 * 1024 * 1024) break;
                } else {
                    break;
                }
            }
            ok = !out_body.empty();
        }
    }
    if (hReq) WinHttpCloseHandle(hReq);
    if (hConn) WinHttpCloseHandle(hConn);
    WinHttpCloseHandle(hSess);
    return ok;
}

static int up_parse_media_playlist(const std::string &text, const std::string &base_url, UpHlsTrack *tr) {
    tr->valid = 0;
    tr->is_vod = 0;
    tr->media_seq = 0;
    tr->target_dur = 6;
    tr->total_dur = 0.0;
    tr->headers.clear();
    tr->segs.clear();

    if (text.find("#EXTM3U") == std::string::npos) return 0;

    std::string cur_map;
    std::string cur_key;
    std::string pending_br;
    int pending_disc = 0;
    double pending_dur = -1.0;
    double acc = 0.0;

    size_t pos = 0;
    while (pos < text.size()) {
        size_t nl = text.find('\n', pos);
        size_t end = (nl == std::string::npos) ? text.size() : nl;
        std::string line = up_trim(text.substr(pos, end - pos));
        pos = (nl == std::string::npos) ? text.size() : (nl + 1);
        if (line.empty()) continue;

        if (line[0] == '#') {
            if (line.rfind("#EXT-X-VERSION:", 0) == 0 ||
                line.rfind("#EXT-X-INDEPENDENT-SEGMENTS", 0) == 0) {
                tr->headers.push_back(line);
            } else if (line.rfind("#EXT-X-TARGETDURATION:", 0) == 0) {
                int td = atoi(line.c_str() + 22);
                if (td > 0) tr->target_dur = td;
            } else if (line.rfind("#EXT-X-MEDIA-SEQUENCE:", 0) == 0) {
                tr->media_seq = atoi(line.c_str() + 22);
            } else if (line.rfind("#EXT-X-MAP:", 0) == 0) {
                cur_map = up_rewrite_uri_attr(line, base_url);
            } else if (line.rfind("#EXT-X-KEY:", 0) == 0) {
                cur_key = up_rewrite_uri_attr(line, base_url);
            } else if (line.rfind("#EXT-X-BYTERANGE:", 0) == 0) {
                pending_br = line;
            } else if (line.rfind("#EXT-X-DISCONTINUITY", 0) == 0) {
                pending_disc = 1;
            } else if (line.rfind("#EXTINF:", 0) == 0) {
                pending_dur = strtod(line.c_str() + 8, NULL);
            } else if (line.rfind("#EXT-X-ENDLIST", 0) == 0) {
                tr->is_vod = 1;
            }
        } else if (pending_dur > 0.0) {
            UpHlsSeg seg;
            seg.start_sec = acc;
            seg.dur_sec = pending_dur;
            seg.url = up_resolve_url(base_url, line);
            seg.map_line = cur_map;
            seg.key_line = cur_key;
            seg.byterange_line = pending_br;
            seg.discontinuity = pending_disc;
            tr->segs.push_back(seg);
            acc += pending_dur;
            pending_dur = -1.0;
            pending_br.clear();
            pending_disc = 0;
        }
    }

    tr->total_dur = acc;
    tr->valid = (tr->is_vod && !tr->segs.empty() && acc > 0.5) ? 1 : 0;
    return tr->valid;
}

static int up_find_mpegts_offset(const uint8_t *buf, size_t len) {
    if (!buf || len < 188 * 3 + 1) return -1;
    size_t max_off = len - 188 * 3 - 1;
    if (max_off > 65536) max_off = 65536;
    for (size_t i = 0; i <= max_off; i++) {
        if (buf[i] == 0x47 && buf[i + 188] == 0x47 && buf[i + 376] == 0x47) {
            if (i + 564 < len && buf[i + 564] != 0x47) continue;
            return (int)i;
        }
    }
    return -1;
}

static int up_find_mp4_offset(const uint8_t *buf, size_t len) {
    if (!buf || len < 12) return -1;
    size_t max_off = len - 8;
    if (max_off > 65536) max_off = 65536;
    for (size_t i = 0; i <= max_off; i++) {
        if ((buf[i + 4] == 'f' && buf[i + 5] == 't' && buf[i + 6] == 'y' && buf[i + 7] == 'p') ||
            (buf[i + 4] == 's' && buf[i + 5] == 't' && buf[i + 6] == 'y' && buf[i + 7] == 'p') ||
            (buf[i + 4] == 'm' && buf[i + 5] == 'o' && buf[i + 6] == 'o' && buf[i + 7] == 'f')) {
            uint32_t sz = ((uint32_t)buf[i] << 24) | ((uint32_t)buf[i + 1] << 16) |
                          ((uint32_t)buf[i + 2] << 8) | (uint32_t)buf[i + 3];
            if (sz >= 8 && sz <= 16u * 1024u * 1024u) return (int)i;
        }
    }
    return -1;
}

static int up_http_get_head_bytes(const std::string &url, const std::string &referer,
                                  std::vector<uint8_t> &out_buf, size_t max_bytes, DWORD *out_status) {
    out_buf.clear();
    if (out_status) *out_status = 0;
    int wlen = MultiByteToWideChar(CP_UTF8, 0, url.c_str(), -1, NULL, 0);
    if (wlen <= 1) return 0;
    std::wstring wurl((size_t)wlen, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, url.c_str(), -1, &wurl[0], wlen);
    if (!wurl.empty() && wurl.back() == L'\0') wurl.pop_back();

    URL_COMPONENTSW uc;
    memset(&uc, 0, sizeof(uc));
    uc.dwStructSize = sizeof(uc);
    wchar_t host[256] = {0};
    wchar_t path[2048] = {0};
    uc.lpszHostName = host;
    uc.dwHostNameLength = 256;
    uc.lpszUrlPath = path;
    uc.dwUrlPathLength = 2048;
    if (!WinHttpCrackUrl(wurl.c_str(), (DWORD)wurl.size(), 0, &uc)) return 0;

    HINTERNET hSess = WinHttpOpen(
        L"Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
        WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, NULL, NULL, 0
    );
    if (!hSess) return 0;
    WinHttpSetTimeouts(hSess, 4000, 4000, 4000, 5000);

    std::wstring whdr;
    if (!referer.empty()) {
        int rlen = MultiByteToWideChar(CP_UTF8, 0, referer.c_str(), -1, NULL, 0);
        if (rlen > 1) {
            std::wstring wr((size_t)rlen - 1, L'\0');
            MultiByteToWideChar(CP_UTF8, 0, referer.c_str(), -1, &wr[0], rlen);
            whdr = L"Referer: " + wr + L"\r\n";
        }
    }

    HINTERNET hConn = WinHttpConnect(hSess, host, uc.nPort, 0);
    HINTERNET hReq = NULL;
    int ok = 0;
    if (hConn) {
        DWORD flags = (uc.nScheme == INTERNET_SCHEME_HTTPS) ? WINHTTP_FLAG_SECURE : 0;
        hReq = WinHttpOpenRequest(hConn, L"GET", path, NULL, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, flags);
    }
    if (hReq &&
        WinHttpSendRequest(hReq, whdr.empty() ? WINHTTP_NO_ADDITIONAL_HEADERS : whdr.c_str(),
                           (DWORD)whdr.size(), WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
        WinHttpReceiveResponse(hReq, NULL)) {
        DWORD status = 0, st_sz = sizeof(status);
        WinHttpQueryHeaders(hReq, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                            WINHTTP_HEADER_NAME_BY_INDEX, &status, &st_sz, WINHTTP_NO_HEADER_INDEX);
        if (out_status) *out_status = status;
        if (status == 200 || status == 206) {
            uint8_t tmp[8192];
            while (out_buf.size() < max_bytes) {
                DWORD want = (DWORD)((max_bytes - out_buf.size() < sizeof(tmp)) ? (max_bytes - out_buf.size()) : sizeof(tmp));
                DWORD rd = 0;
                if (!WinHttpReadData(hReq, tmp, want, &rd) || rd == 0) break;
                out_buf.insert(out_buf.end(), tmp, tmp + rd);
            }
            ok = !out_buf.empty();
        }
    }
    if (hReq) WinHttpCloseHandle(hReq);
    if (hConn) WinHttpCloseHandle(hConn);
    WinHttpCloseHandle(hSess);
    return ok;
}

static int up_send_all(SOCKET s, const uint8_t *data, size_t len) {
    size_t sent = 0;
    while (sent < len) {
        int n = send(s, (const char *)(data + sent), (int)(len - sent), 0);
        if (n <= 0) return 0;
        sent += (size_t)n;
    }
    return 1;
}

struct UpSegJob {
    SOCKET sock;
    LONG my_gen;
    std::string url;
    std::string referer;
    int is_mp4;
};

static DWORD WINAPI up_hls_seg_worker(LPVOID param) {
    UpSegJob *job = (UpSegJob *)param;
    if (!job) return 0;

    DWORD sto = 8000;
    setsockopt(job->sock, SOL_SOCKET, SO_SNDTIMEO, (const char *)&sto, sizeof(sto));

    int wlen = MultiByteToWideChar(CP_UTF8, 0, job->url.c_str(), -1, NULL, 0);
    if (wlen <= 1) {
        closesocket(job->sock);
        delete job;
        return 0;
    }
    std::wstring wurl((size_t)wlen, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, job->url.c_str(), -1, &wurl[0], wlen);
    if (!wurl.empty() && wurl.back() == L'\0') wurl.pop_back();

    URL_COMPONENTSW uc;
    memset(&uc, 0, sizeof(uc));
    uc.dwStructSize = sizeof(uc);
    wchar_t host[256] = {0};
    wchar_t path[2048] = {0};
    uc.lpszHostName = host;
    uc.dwHostNameLength = 256;
    uc.lpszUrlPath = path;
    uc.dwUrlPathLength = 2048;

    HINTERNET hSess = NULL, hConn = NULL, hReq = NULL;
    int header_sent = 0;

    if (WinHttpCrackUrl(wurl.c_str(), (DWORD)wurl.size(), 0, &uc)) {
        hSess = WinHttpOpen(
            L"Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
            WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, NULL, NULL, 0
        );
    }
    if (hSess) {
        WinHttpSetTimeouts(hSess, 5000, 5000, 5000, 10000);
        hConn = WinHttpConnect(hSess, host, uc.nPort, 0);
    }
    if (hConn) {
        DWORD flags = (uc.nScheme == INTERNET_SCHEME_HTTPS) ? WINHTTP_FLAG_SECURE : 0;
        hReq = WinHttpOpenRequest(hConn, L"GET", path, NULL, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, flags);
    }

    std::wstring whdr;
    if (!job->referer.empty()) {
        int rlen = MultiByteToWideChar(CP_UTF8, 0, job->referer.c_str(), -1, NULL, 0);
        if (rlen > 1) {
            std::wstring wr((size_t)rlen - 1, L'\0');
            MultiByteToWideChar(CP_UTF8, 0, job->referer.c_str(), -1, &wr[0], rlen);
            whdr = L"Referer: " + wr + L"\r\n";
        }
    }

    if (hReq &&
        WinHttpSendRequest(hReq, whdr.empty() ? WINHTTP_NO_ADDITIONAL_HEADERS : whdr.c_str(),
                           (DWORD)whdr.size(), WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
        WinHttpReceiveResponse(hReq, NULL)) {
        DWORD status = 0, st_sz = sizeof(status);
        WinHttpQueryHeaders(hReq, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                            WINHTTP_HEADER_NAME_BY_INDEX, &status, &st_sz, WINHTTP_NO_HEADER_INDEX);
        if (status == 200 || status == 206) {
            std::vector<uint8_t> init_buf;
            init_buf.reserve(65536);
            int off = -1;
            uint8_t chunk[32768];
            while (!g_up.stop_req && g_up.generation == job->my_gen && init_buf.size() < 65536) {
                DWORD rd = 0;
                if (!WinHttpReadData(hReq, chunk, sizeof(chunk), &rd) || rd == 0) break;
                init_buf.insert(init_buf.end(), chunk, chunk + rd);
                off = job->is_mp4 ? up_find_mp4_offset(init_buf.data(), init_buf.size())
                                  : up_find_mpegts_offset(init_buf.data(), init_buf.size());
                if (off >= 0) break;
            }
            if (off < 0) off = 0;

            const char *ctype = job->is_mp4 ? "video/iso.segment" : "video/mp2t";
            char hdr[256];
            int hl = snprintf(hdr, sizeof(hdr),
                "HTTP/1.0 200 OK\r\n"
                "Content-Type: %s\r\n"
                "Connection: close\r\n\r\n", ctype);
            if (up_send_all(job->sock, (const uint8_t *)hdr, (size_t)hl)) {
                header_sent = 1;
                if ((size_t)off < init_buf.size()) {
                    if (!up_send_all(job->sock, init_buf.data() + off, init_buf.size() - (size_t)off)) {
                        goto seg_done;
                    }
                }
                while (!g_up.stop_req && g_up.generation == job->my_gen) {
                    DWORD rd = 0;
                    if (!WinHttpReadData(hReq, chunk, sizeof(chunk), &rd) || rd == 0) break;
                    if (!up_send_all(job->sock, chunk, rd)) break;
                }
            }
        }
    }

seg_done:
    if (!header_sent) {
        const char *err_r = "HTTP/1.0 502 Bad Gateway\r\nConnection: close\r\n\r\n";
        send(job->sock, err_r, (int)strlen(err_r), 0);
    }
    if (hReq) WinHttpCloseHandle(hReq);
    if (hConn) WinHttpCloseHandle(hConn);
    if (hSess) WinHttpCloseHandle(hSess);
    closesocket(job->sock);
    delete job;
    return 0;
}

static std::string up_build_sliced_media_m3u8(const UpHlsTrack &tr, size_t start_idx,
                                              uint16_t proxy_port, int slice_seq,
                                              int proxy_segs, int is_mp4) {
    if (tr.segs.empty()) return std::string();
    if (start_idx >= tr.segs.size()) start_idx = tr.segs.size() - 1;

    std::string out = "#EXTM3U\n";
    int has_ver = 0;
    for (size_t i = 0; i < tr.headers.size(); i++) {
        if (tr.headers[i].rfind("#EXT-X-VERSION:", 0) == 0) has_ver = 1;
        out += tr.headers[i] + "\n";
    }
    if (!has_ver) out += "#EXT-X-VERSION:6\n";

    char tmp[160];
    snprintf(tmp, sizeof(tmp), "#EXT-X-TARGETDURATION:%d\n#EXT-X-MEDIA-SEQUENCE:%d\n#EXT-X-PLAYLIST-TYPE:VOD\n",
             tr.target_dur > 0 ? tr.target_dur : 6, tr.media_seq + (int)start_idx);
    out += tmp;

    std::string last_map;
    std::string last_key;
    for (size_t i = start_idx; i < tr.segs.size(); i++) {
        const UpHlsSeg &sg = tr.segs[i];
        if (!sg.map_line.empty() && sg.map_line != last_map) {
            out += sg.map_line + "\n";
            last_map = sg.map_line;
        }
        if (!sg.key_line.empty() && sg.key_line != last_key) {
            out += sg.key_line + "\n";
            last_key = sg.key_line;
        }
        if (i > start_idx && sg.discontinuity) {
            out += "#EXT-X-DISCONTINUITY\n";
        }
        snprintf(tmp, sizeof(tmp), "#EXTINF:%.6f,\n", sg.dur_sec);
        out += tmp;
        if (!sg.byterange_line.empty()) {
            out += sg.byterange_line + "\n";
        }
        if (proxy_segs && proxy_port > 0) {
            snprintf(tmp, sizeof(tmp), "http://127.0.0.1:%u/seg/v/%zu%s?s=%d\n",
                     (unsigned)proxy_port, i, is_mp4 ? ".m4s" : ".ts", slice_seq);
            out += tmp;
        } else {
            out += sg.url + "\n";
        }
    }
    out += "#EXT-X-ENDLIST\n";
    return out;
}

static DWORD WINAPI up_hls_proxy_thread(LPVOID param) {
    UpHlsLocalProxy *p = (UpHlsLocalProxy *)param;
    while (!p->stop) {
        fd_set rfds;
        FD_ZERO(&rfds);
        FD_SET(p->listen_sock, &rfds);
        struct timeval tv = { 0, 50000 };
        int sel = select(0, &rfds, NULL, NULL, &tv);
        if (sel <= 0) continue;

        SOCKET c = accept(p->listen_sock, NULL, NULL);
        if (c == INVALID_SOCKET) continue;

        DWORD rto = 1500;
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, (const char *)&rto, sizeof(rto));
        setsockopt(c, SOL_SOCKET, SO_SNDTIMEO, (const char *)&rto, sizeof(rto));

        char req[1024];
        int r = recv(c, req, (int)sizeof(req) - 1, 0);
        if (r > 0) {
            req[r] = '\0';
            const char *sp = strstr(req, "GET /seg/v/");
            if (sp != NULL) {
                size_t idx = (size_t)strtoull(sp + 11, NULL, 10);
                std::string seg_url, ref;
                LONG gen = 0;
                int is_mp4 = 0;
                EnterCriticalSection(&p->cs);
                if (idx < p->video.segs.size()) {
                    seg_url = p->video.segs[idx].url;
                    ref = p->referer;
                    gen = p->my_gen;
                    is_mp4 = p->video_is_mp4;
                }
                LeaveCriticalSection(&p->cs);
                if (!seg_url.empty()) {
                    UpSegJob *job = new UpSegJob{ c, gen, seg_url, ref, is_mp4 };
                    HANDLE th = CreateThread(NULL, 0, up_hls_seg_worker, job, 0, NULL);
                    if (th) {
                        CloseHandle(th);
                        continue; /* El worker cierra el socket c */
                    }
                    delete job;
                }
                const char *nf = "HTTP/1.0 404 Not Found\r\nConnection: close\r\n\r\n";
                send(c, nf, (int)strlen(nf), 0);
                closesocket(c);
                continue;
            }

            std::string body;
            EnterCriticalSection(&p->cs);
            if (strstr(req, "GET /v.m3u8") != NULL) body = p->cur_video;
            else if (strstr(req, "GET /a.m3u8") != NULL) body = p->cur_audio;
            else if (strstr(req, "GET /master.m3u8") != NULL) body = p->cur_master;
            LeaveCriticalSection(&p->cs);

            char hdr[256];
            if (!body.empty()) {
                int hl = snprintf(hdr, sizeof(hdr),
                    "HTTP/1.1 200 OK\r\n"
                    "Content-Type: application/vnd.apple.mpegurl\r\n"
                    "Content-Length: %zu\r\n"
                    "Connection: close\r\n\r\n",
                    body.size());
                send(c, hdr, hl, 0);
                up_send_all(c, (const uint8_t *)body.data(), body.size());
            } else {
                const char *nf = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                send(c, nf, (int)strlen(nf), 0);
            }
        }
        closesocket(c);
    }
    return 0;
}

static void up_hls_proxy_destroy(UpHlsLocalProxy *p) {
    if (!p) return;
    InterlockedExchange(&p->stop, 1);
    if (p->listen_sock != INVALID_SOCKET && p->listen_sock != 0) {
        closesocket(p->listen_sock);
        p->listen_sock = INVALID_SOCKET;
    }
    if (p->thread) {
        WaitForSingleObject(p->thread, 1500);
        CloseHandle(p->thread);
        p->thread = NULL;
    }
    if (p->cs_ready) {
        DeleteCriticalSection(&p->cs);
        p->cs_ready = 0;
    }
    p->active = 0;
}

static std::string up_hls_build_slice(UpHlsLocalProxy *p, double target_sec, double *out_slice_start) {
    size_t vi = 0;
    for (size_t i = 0; i < p->video.segs.size(); i++) {
        if (p->video.segs[i].start_sec <= target_sec + 0.05) vi = i;
        else break;
    }
    int seq = ++p->slice_seq;
    double v_start = p->video.segs[vi].start_sec;
    std::string vm = up_build_sliced_media_m3u8(p->video, vi, p->port, seq, p->proxy_video_segs, p->video_is_mp4);
    std::string am;
    if (p->audio.valid) {
        size_t ai = 0;
        for (size_t i = 0; i < p->audio.segs.size(); i++) {
            if (p->audio.segs[i].start_sec <= v_start + 0.05) ai = i;
            else break;
        }
        am = up_build_sliced_media_m3u8(p->audio, ai, p->port, seq, 0, 0);
    }
    char mbuf[512];
    std::string mm;
    if (!am.empty()) {
        snprintf(mbuf, sizeof(mbuf),
            "#EXTM3U\n"
            "#EXT-X-VERSION:6\n"
            "#EXT-X-INDEPENDENT-SEGMENTS\n"
            "#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"aud\",NAME=\"Audio\",DEFAULT=YES,AUTOSELECT=YES,URI=\"http://127.0.0.1:%u/a.m3u8?s=%d\"\n"
            "#EXT-X-STREAM-INF:BANDWIDTH=6000000,AUDIO=\"aud\"\n"
            "http://127.0.0.1:%u/v.m3u8?s=%d\n",
            (unsigned)p->port, seq, (unsigned)p->port, seq);
        mm = mbuf;
    } else {
        mm = vm;
    }

    EnterCriticalSection(&p->cs);
    p->cur_master = mm;
    p->cur_video = vm;
    p->cur_audio = am;
    LeaveCriticalSection(&p->cs);

    if (out_slice_start) *out_slice_start = v_start;
    char ubuf[128];
    snprintf(ubuf, sizeof(ubuf), "http://127.0.0.1:%u/%s?s=%d",
             (unsigned)p->port, !am.empty() ? "master.m3u8" : "v.m3u8", seq);
    return std::string(ubuf);
}

static double up_parse_vtt_ts(const std::string &tok) {
    int a = 0, b = 0, c = 0, ms = 0;
    std::string s = up_trim(tok);
    for (size_t i = 0; i < s.size(); i++) if (s[i] == ',') s[i] = '.';
    if (sscanf(s.c_str(), "%d:%d:%d.%d", &a, &b, &c, &ms) == 4) return a * 3600.0 + b * 60.0 + c + ms / 1000.0;
    if (sscanf(s.c_str(), "%d:%d.%d", &a, &b, &ms) == 3) return a * 60.0 + b + ms / 1000.0;
    if (sscanf(s.c_str(), "%d:%d:%d", &a, &b, &c) == 3) return a * 3600.0 + b * 60.0 + c;
    if (sscanf(s.c_str(), "%d:%d", &a, &b) == 2) return a * 60.0 + b;
    return -1.0;
}

static std::wstring up_utf8_to_wide_clean(const std::string &raw) {
    std::string clean;
    clean.reserve(raw.size());
    int in_tag = 0;
    for (size_t i = 0; i < raw.size(); i++) {
        char ch = raw[i];
        if (ch == '<') { in_tag = 1; continue; }
        if (ch == '>') { in_tag = 0; continue; }
        if (!in_tag) clean.push_back(ch);
    }
    clean = up_trim(clean);
    if (clean.empty()) return L"";
    int wlen = MultiByteToWideChar(CP_UTF8, 0, clean.c_str(), -1, NULL, 0);
    if (wlen <= 1) return L"";
    std::wstring ws((size_t)(wlen - 1), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, clean.c_str(), -1, &ws[0], wlen);
    return ws;
}

static void up_parse_vtt_text(const std::string &body, std::vector<UpSubCue> &out) {
    size_t pos = 0;
    while (pos < body.size()) {
        size_t nl = body.find('\n', pos);
        size_t end = (nl == std::string::npos) ? body.size() : nl;
        std::string line = up_trim(body.substr(pos, end - pos));
        pos = (nl == std::string::npos) ? body.size() : (nl + 1);
        size_t arrow = line.find("-->");
        if (arrow == std::string::npos) continue;

        double st = up_parse_vtt_ts(line.substr(0, arrow));
        std::string rest = up_trim(line.substr(arrow + 3));
        size_t sp = rest.find_first_of(" \t");
        double en = up_parse_vtt_ts(sp == std::string::npos ? rest : rest.substr(0, sp));
        if (st < 0.0 || en <= st) continue;

        std::string txt;
        while (pos < body.size()) {
            size_t nl2 = body.find('\n', pos);
            size_t end2 = (nl2 == std::string::npos) ? body.size() : nl2;
            std::string l2 = up_trim(body.substr(pos, end2 - pos));
            pos = (nl2 == std::string::npos) ? body.size() : (nl2 + 1);
            if (l2.empty()) break;
            if (!txt.empty()) txt.push_back('\n');
            txt += l2;
        }
        std::wstring wt = up_utf8_to_wide_clean(txt);
        if (!wt.empty()) {
            if (!out.empty() && fabs(out.back().start_s - st) < 0.05 && out.back().text == wt) {
                if (en > out.back().end_s) out.back().end_s = en;
            } else {
                out.push_back(UpSubCue{ st, en, wt });
            }
        }
    }
}

struct UpVttJob {
    std::string uri;
    LONG gen;
};

static DWORD WINAPI up_vtt_loader_thread(LPVOID param) {
    UpVttJob *job = (UpVttJob *)param;
    if (!job) return 0;
    std::string uri = job->uri;
    LONG gen = job->gen;
    delete job;

    std::string body, final_u;
    if (!up_http_get_text(uri, body, final_u)) return 0;
    if (g_up.stop_req || g_up.generation != gen) return 0;

    std::vector<UpSubCue> cues;
    if (body.find("#EXTM3U") != std::string::npos) {
        size_t pos = 0;
        int fetched = 0;
        while (pos < body.size() && !g_up.stop_req && g_up.generation == gen && fetched < 400) {
            size_t nl = body.find('\n', pos);
            size_t end = (nl == std::string::npos) ? body.size() : nl;
            std::string line = up_trim(body.substr(pos, end - pos));
            pos = (nl == std::string::npos) ? body.size() : (nl + 1);
            if (line.empty() || line[0] == '#') continue;
            std::string seg_u = up_resolve_url(final_u, line);
            std::string seg_b, seg_f;
            if (up_http_get_text(seg_u, seg_b, seg_f)) {
                up_parse_vtt_text(seg_b, cues);
                fetched++;
            }
        }
    } else {
        up_parse_vtt_text(body, cues);
    }

    if (!cues.empty() && !g_up.stop_req && g_up.generation == gen && g_up.lock_ready) {
        size_t loaded_n = 0;
        EnterCriticalSection(&g_up.lock);
        if (g_up.generation == gen) {
            if (g_up.subs_gen != gen) g_up.subs_enabled = 1;
            g_up.subs.swap(cues);
            g_up.subs_gen = gen;
            g_up.last_sub_idx = -1;
            loaded_n = g_up.subs.size();
        }
        LeaveCriticalSection(&g_up.lock);
        if (loaded_n > 0) {
            up_log("Subtitulos WebVTT cargados: %u lineas (tecla S para activar/desactivar)", (unsigned)loaded_n);
        }
    }
    return 0;
}

static int up_hls_proxy_prepare(UpHlsLocalProxy *p, const std::string &url, LONG my_gen) {
    p->cs_ready = 0;
    p->listen_sock = INVALID_SOCKET;
    p->port = 0;
    p->thread = NULL;
    p->stop = 0;
    p->active = 0;
    p->total_dur = 0.0;
    p->slice_seq = 0;
    p->my_gen = my_gen;
    p->proxy_video_segs = 0;
    p->video_is_mp4 = 0;
    p->referer.clear();
    if (url.find("m3u8") == std::string::npos &&
        url.find(".txt") == std::string::npos &&
        url.find("master") == std::string::npos &&
        url.find("playlist") == std::string::npos) return 0;

    std::string body, final_url;
    if (!up_http_get_text(url, body, final_url)) return 0;
    if (body.find("#EXTM3U") == std::string::npos) return 0;

    if (body.find("#EXT-X-STREAM-INF:") != std::string::npos) {
        struct AudOpt { std::string group; std::string uri; int is_def; };
        struct SubOpt { std::string uri; int score; };
        std::vector<AudOpt> auds;
        std::vector<SubOpt> subs_opts;
        std::string best_v_uri, best_v_aud;
        int best_score = -1;
        double best_fps = -1.0;
        long long best_bw = -1;
        int expect_uri = 0;
        int cur_score = 0;
        double cur_fps = 0.0;
        long long cur_bw = 0;
        std::string cur_aud;

        size_t pos = 0;
        while (pos < body.size()) {
            size_t nl = body.find('\n', pos);
            size_t end = (nl == std::string::npos) ? body.size() : nl;
            std::string line = up_trim(body.substr(pos, end - pos));
            pos = (nl == std::string::npos) ? body.size() : (nl + 1);
            if (line.empty()) continue;

            if (line.rfind("#EXT-X-MEDIA:", 0) == 0) {
                std::string tp = up_extract_attr(line, "TYPE");
                std::string uri = up_extract_attr(line, "URI");
                if (tp == "AUDIO" && !uri.empty()) {
                    AudOpt ao;
                    ao.group = up_extract_attr(line, "GROUP-ID");
                    ao.uri = up_resolve_url(final_url, uri);
                    ao.is_def = (up_extract_attr(line, "DEFAULT") == "YES") ? 1 : 0;
                    auds.push_back(ao);
                } else if (tp == "SUBTITLES" && !uri.empty()) {
                    SubOpt so;
                    so.uri = up_resolve_url(final_url, uri);
                    std::string lang = up_extract_attr(line, "LANGUAGE");
                    std::string def = up_extract_attr(line, "DEFAULT");
                    int sc = 1;
                    if (lang.rfind("es", 0) == 0 || lang.rfind("ES", 0) == 0 || lang == "spa") sc += 20;
                    if (def == "YES") sc += 10;
                    so.score = sc;
                    subs_opts.push_back(so);
                }
            } else if (line.rfind("#EXT-X-STREAM-INF:", 0) == 0) {
                cur_bw = strtoll(up_extract_attr(line, "BANDWIDTH").c_str(), NULL, 10);
                cur_fps = strtod(up_extract_attr(line, "FRAME-RATE").c_str(), NULL);
                cur_aud = up_extract_attr(line, "AUDIO");
                std::string res = up_extract_attr(line, "RESOLUTION");
                int rw = 0, rh = 0;
                if (!res.empty()) sscanf(res.c_str(), "%dx%d", &rw, &rh);
                cur_score = (rh > 0 && rh <= 1080) ? (rw * rh) : (rh > 1080 ? (1920 * 1080 - rh) : 1);
                expect_uri = 1;
            } else if (line[0] != '#' && expect_uri) {
                int better_fps = (cur_score == best_score && cur_fps > best_fps + 1.0);
                int same_fps_bw = (cur_score == best_score && fabs(cur_fps - best_fps) <= 1.0 && cur_bw > best_bw);
                if (cur_score > best_score || better_fps || same_fps_bw) {
                    best_score = cur_score;
                    best_fps = cur_fps;
                    best_bw = cur_bw;
                    best_v_uri = up_resolve_url(final_url, line);
                    best_v_aud = cur_aud;
                }
                expect_uri = 0;
            }
        }
        if (best_v_uri.empty()) return 0;

        if (!subs_opts.empty()) {
            size_t bi = 0;
            for (size_t si = 1; si < subs_opts.size(); si++) {
                if (subs_opts[si].score > subs_opts[bi].score) bi = si;
            }
            UpVttJob *vj = new UpVttJob{ subs_opts[bi].uri, my_gen };
            HANDLE vth = CreateThread(NULL, 0, up_vtt_loader_thread, vj, 0, NULL);
            if (vth) CloseHandle(vth);
            else delete vj;
        }

        std::string vbody, vfinal;
        if (!up_http_get_text(best_v_uri, vbody, vfinal)) return 0;
        if (!up_parse_media_playlist(vbody, vfinal, &p->video)) return 0;

        std::string chosen_a_uri;
        for (size_t i = 0; i < auds.size(); i++) {
            if (!best_v_aud.empty() && auds[i].group == best_v_aud) {
                chosen_a_uri = auds[i].uri;
                if (auds[i].is_def) break;
            }
        }
        if (chosen_a_uri.empty() && !auds.empty()) {
            chosen_a_uri = auds[0].uri;
            for (size_t i = 0; i < auds.size(); i++) {
                if (auds[i].is_def) { chosen_a_uri = auds[i].uri; break; }
            }
        }
        if (!chosen_a_uri.empty()) {
            std::string abody, afinal;
            if (up_http_get_text(chosen_a_uri, abody, afinal)) {
                up_parse_media_playlist(abody, afinal, &p->audio);
            }
        }
    } else {
        if (!up_parse_media_playlist(body, final_url, &p->video)) return 0;
    }

    /* Sondear primer segmento en hosts no-Twitter para detectar cabeceras falsas (PNG/JPG sobre TS) o Referer */
    if (url.find("twimg.com") == std::string::npos && !p->video.segs.empty()) {
        std::string origin_ref;
        size_t sc = final_url.find("://");
        if (sc != std::string::npos) {
            size_t ps = final_url.find('/', sc + 3);
            origin_ref = ((ps == std::string::npos) ? final_url : final_url.substr(0, ps)) + "/";
        }
        std::vector<uint8_t> pbuf;
        DWORD pst = 0;
        int pok = up_http_get_head_bytes(p->video.segs[0].url, "", pbuf, 65536, &pst);
        if ((!pok || (pst != 200 && pst != 206)) && !origin_ref.empty()) {
            DWORD pst2 = 0;
            std::vector<uint8_t> pbuf2;
            if (up_http_get_head_bytes(p->video.segs[0].url, origin_ref, pbuf2, 65536, &pst2) &&
                (pst2 == 200 || pst2 == 206)) {
                pbuf.swap(pbuf2);
                pst = pst2;
                p->referer = origin_ref;
                p->proxy_video_segs = 1;
            }
        }
        int ts_off = up_find_mpegts_offset(pbuf.data(), pbuf.size());
        int mp4_off = up_find_mp4_offset(pbuf.data(), pbuf.size());
        if (ts_off > 0) {
            p->proxy_video_segs = 1;
            p->video_is_mp4 = 0;
        } else if (ts_off < 0 && mp4_off > 0) {
            p->proxy_video_segs = 1;
            p->video_is_mp4 = 1;
        }
        char hex_s[64] = {0};
        size_t hn = (pbuf.size() < 16) ? pbuf.size() : 16;
        for (size_t hi = 0; hi < hn; hi++) {
            snprintf(hex_s + hi * 3, sizeof(hex_s) - hi * 3, "%02X ", pbuf[hi]);
        }
        up_log("v_seg0 probe: http=%lu bytes=%zu ts_off=%d mp4_off=%d map=%d key=%d proxy=%d hex=%s",
               (unsigned long)pst, pbuf.size(), ts_off, mp4_off,
               p->video.segs[0].map_line.empty() ? 0 : 1,
               p->video.segs[0].key_line.empty() ? 0 : 1,
               p->proxy_video_segs, hex_s);
    }

    SOCKET ls = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (ls == INVALID_SOCKET) return 0;
    struct sockaddr_in sin;
    memset(&sin, 0, sizeof(sin));
    sin.sin_family = AF_INET;
    sin.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    sin.sin_port = 0;
    if (bind(ls, (struct sockaddr *)&sin, sizeof(sin)) != 0 || listen(ls, 8) != 0) {
        closesocket(ls);
        return 0;
    }
    int slen = sizeof(sin);
    if (getsockname(ls, (struct sockaddr *)&sin, &slen) != 0) {
        closesocket(ls);
        return 0;
    }

    InitializeCriticalSection(&p->cs);
    p->cs_ready = 1;
    p->listen_sock = ls;
    p->port = ntohs(sin.sin_port);
    p->stop = 0;
    p->total_dur = p->video.total_dur;
    p->thread = CreateThread(NULL, 0, up_hls_proxy_thread, p, 0, NULL);
    if (!p->thread) {
        up_hls_proxy_destroy(p);
        return 0;
    }
    p->active = 1;
    up_log("HLS VOD proxy local listo (port=%u, v_segs=%zu, a_segs=%zu, dur=%.1fs)",
           (unsigned)p->port, p->video.segs.size(), p->audio.valid ? p->audio.segs.size() : (size_t)0, p->total_dur);
    return 1;
}

static DWORD WINAPI up_playback_thread(LPVOID param) {
    LONG my_gen = (LONG)(intptr_t)param;
    std::string url_copy;
    double init_start = 0.0;

    EnterCriticalSection(&g_up.lock);
    url_copy = g_up.url;
    init_start = g_up.start_pos;
    LeaveCriticalSection(&g_up.lock);

    int is_local_proxy = (url_copy.rfind("http://localhost:", 0) == 0 ||
                          url_copy.rfind("http://127.0.0.1:", 0) == 0);
    if (is_local_proxy) {
        size_t mq = url_copy.find("/master.m3u8?");
        if (mq != std::string::npos) {
            url_copy = url_copy.substr(0, mq + 12);
        }
    }

    printf("[URL-VIDEO] Abriendo: %s (inicio=%.2fs)\n", url_copy.c_str(), init_start);
    fflush(stdout);

    UpHlsLocalProxy hls_proxy{};
    hls_proxy.listen_sock = INVALID_SOCKET;
    double cur_slice_start = 0.0;
    std::string open_url = url_copy;

    AVFormatContext *fmt = NULL;
    AVCodecContext *v_ctx = NULL;
    AVCodecContext *a_ctx = NULL;
    AVPacket *pkt = av_packet_alloc();
    int eof_reached = 0;
    double t_open0 = up_qpc_sec();
    double t_after_open = t_open0;
    int did_early_seek = 0;

    if (!pkt) goto cleanup;

    if (!is_local_proxy && up_hls_proxy_prepare(&hls_proxy, url_copy, my_gen)) {
        double clamped_init = init_start;
        if (clamped_init < 0.0) clamped_init = 0.0;
        if (hls_proxy.total_dur > 1.5 && clamped_init > hls_proxy.total_dur - 1.0) {
            clamped_init = hls_proxy.total_dur - 1.0;
        }
        open_url = up_hls_build_slice(&hls_proxy, clamped_init, &cur_slice_start);
        did_early_seek = 1;
    }

    {
        auto open_av_input = [&](const std::string &target_u, int use_local_http, int deep_probe) -> AVFormatContext * {
            AVFormatContext *f = avformat_alloc_context();
            if (!f) return NULL;
            f->interrupt_callback.callback = up_interrupt_cb;
            f->interrupt_callback.opaque = (void *)(intptr_t)my_gen;

            AVDictionary *opts = NULL;
            av_dict_set(&opts, "user_agent", "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", 0);
            av_dict_set(&opts, "rw_timeout", "10000000", 0);
            av_dict_set(&opts, "reconnect", "1", 0);
            av_dict_set(&opts, "reconnect_streamed", "1", 0);
            av_dict_set(&opts, "reconnect_delay_max", "2", 0);
            av_dict_set(&opts, "http_persistent", (use_local_http || deep_probe) ? "0" : "1", 0);
            av_dict_set(&opts, "extension_picky", "0", 0);
            av_dict_set(&opts, "allowed_extensions", "ALL", 0);
            av_dict_set(&opts, "allowed_segment_extensions", "ALL", 0);
            av_dict_set(&opts, "protocol_whitelist", "file,http,https,tcp,tls,crypto,data,hls", 0);

            if (deep_probe) {
                f->probesize = 5 * 1024 * 1024;
                f->max_analyze_duration = 5000000;
                f->fps_probe_size = -1;
            } else {
                f->probesize = use_local_http ? (512 * 1024) : (512 * 1024);
                f->max_analyze_duration = use_local_http ? 1200000 : 1200000;
                f->fps_probe_size = 2;
            }

            int ret = avformat_open_input(&f, target_u.c_str(), NULL, &opts);
            av_dict_free(&opts);
            if (ret < 0) {
                char errb[128] = {0};
                av_strerror(ret, errb, sizeof(errb));
                up_log("Error abriendo URL: %s", errb);
                return NULL;
            }
            if (avformat_find_stream_info(f, NULL) < 0) {
                up_log("No se pudo leer stream_info.");
                avformat_close_input(&f);
                return NULL;
            }
            return f;
        };

        auto select_streams = [](AVFormatContext *f, int *out_v, int *out_a) {
            int v_i = -1, best_v_score = -1;
            double best_v_fps = -1.0;
            int64_t best_v_br = -1;
            for (unsigned i = 0; i < f->nb_streams; i++) {
                AVCodecParameters *cp = f->streams[i]->codecpar;
                if (cp->codec_type != AVMEDIA_TYPE_VIDEO) continue;
                if (!avcodec_find_decoder(cp->codec_id)) continue;
                int w = cp->width, h = cp->height;
                int score = (h > 0 && h <= 1080) ? (w * h) : (h > 1080 ? (1920 * 1080 - h) : 1);
                double fps = 0.0;
                AVRational fr = f->streams[i]->avg_frame_rate;
                if (fr.num <= 0 || fr.den <= 0) fr = f->streams[i]->r_frame_rate;
                if (fr.num > 0 && fr.den > 0) fps = (double)fr.num / (double)fr.den;
                if (fps > 120.0) fps = 0.0;
                int64_t br = cp->bit_rate;
                if (br <= 0) {
                    AVDictionaryEntry *e = av_dict_get(f->streams[i]->metadata, "variant_bitrate", NULL, 0);
                    if (e && e->value) br = strtoll(e->value, NULL, 10);
                }
                int better_fps = (score == best_v_score && fps > best_v_fps + 1.0);
                int same_fps_bw = (score == best_v_score && fabs(fps - best_v_fps) <= 1.0 && br > best_v_br);
                if (score > best_v_score || better_fps || same_fps_bw) {
                    best_v_score = score;
                    best_v_fps = fps;
                    best_v_br = br;
                    v_i = (int)i;
                }
            }
            if (v_i < 0) v_i = av_find_best_stream(f, AVMEDIA_TYPE_VIDEO, -1, -1, NULL, 0);

            int a_i = -1;
            int64_t best_a_br = -1;
            for (unsigned i = 0; i < f->nb_streams; i++) {
                AVCodecParameters *cp = f->streams[i]->codecpar;
                if (cp->codec_type != AVMEDIA_TYPE_AUDIO) continue;
                if (!avcodec_find_decoder(cp->codec_id)) continue;
                int64_t br = cp->bit_rate;
                if (br <= 0) {
                    AVDictionaryEntry *e = av_dict_get(f->streams[i]->metadata, "variant_bitrate", NULL, 0);
                    if (e && e->value) br = strtoll(e->value, NULL, 10);
                }
                if (f->streams[i]->disposition & AV_DISPOSITION_DEFAULT) br += 1000000000LL;
                if (br > best_a_br) { best_a_br = br; a_i = (int)i; }
            }
            if (a_i < 0) a_i = av_find_best_stream(f, AVMEDIA_TYPE_AUDIO, -1, -1, NULL, 0);

            for (unsigned i = 0; i < f->nb_streams; i++) {
                if ((int)i != v_i && (int)i != a_i) f->streams[i]->discard = AVDISCARD_ALL;
            }
            *out_v = v_i;
            *out_a = a_i;
        };

        fmt = open_av_input(open_url, (is_local_proxy || hls_proxy.active) ? 1 : 0, 0);
        if (!fmt) goto cleanup;
        t_after_open = up_qpc_sec();

        int v_idx = -1, a_idx = -1;
        select_streams(fmt, &v_idx, &a_idx);

        if (v_idx < 0 && !g_up.stop_req && g_up.generation == my_gen) {
            up_log("Sin video en probe rapido (nb_streams=%u, a=%d); reintentando con deep_probe=5MB...", fmt->nb_streams, a_idx);
            avformat_close_input(&fmt);
            fmt = open_av_input(open_url, (is_local_proxy || hls_proxy.active) ? 1 : 0, 1);
            if (!fmt) goto cleanup;
            select_streams(fmt, &v_idx, &a_idx);
            if (v_idx < 0) {
                for (unsigned si = 0; si < fmt->nb_streams; si++) {
                    AVCodecParameters *cp = fmt->streams[si]->codecpar;
                    up_log("  stream[%u]: type=%d codec=%s(%d) %dx%d", si, (int)cp->codec_type,
                           avcodec_get_name(cp->codec_id), (int)cp->codec_id, cp->width, cp->height);
                }
            }
        }

        if (v_idx >= 0) {
            const AVCodec *vc = avcodec_find_decoder(fmt->streams[v_idx]->codecpar->codec_id);
            if (vc) {
                v_ctx = avcodec_alloc_context3(vc);
                if (v_ctx) {
                    avcodec_parameters_to_context(v_ctx, fmt->streams[v_idx]->codecpar);
                    v_ctx->thread_count = 6;
                    v_ctx->flags2 |= AV_CODEC_FLAG2_FAST;
                    v_ctx->pkt_timebase = AVRational{ 1, AV_TIME_BASE };
                    if (avcodec_open2(v_ctx, vc, NULL) < 0) avcodec_free_context(&v_ctx);
                }
            }
        }
        if (a_idx >= 0) {
            const AVCodec *ac = avcodec_find_decoder(fmt->streams[a_idx]->codecpar->codec_id);
            if (ac) {
                a_ctx = avcodec_alloc_context3(ac);
                if (a_ctx) {
                    avcodec_parameters_to_context(a_ctx, fmt->streams[a_idx]->codecpar);
                    a_ctx->pkt_timebase = AVRational{ 1, AV_TIME_BASE };
                    if (avcodec_open2(a_ctx, ac, NULL) < 0) avcodec_free_context(&a_ctx);
                }
            }
        }

        if (!v_ctx && !a_ctx) {
            up_log("El stream no tiene video ni audio decodificable.");
            goto cleanup;
        }

        double dur_sec = 0.0;
        if (hls_proxy.active && hls_proxy.total_dur > 0.5) {
            dur_sec = hls_proxy.total_dur;
        } else if (fmt->duration != AV_NOPTS_VALUE && fmt->duration > 0) {
            dur_sec = (double)fmt->duration / (double)AV_TIME_BASE;
        } else if (v_idx >= 0 && fmt->streams[v_idx]->duration != AV_NOPTS_VALUE && fmt->streams[v_idx]->duration > 0) {
            dur_sec = (double)fmt->streams[v_idx]->duration * av_q2d(fmt->streams[v_idx]->time_base);
        } else if (a_idx >= 0 && fmt->streams[a_idx]->duration != AV_NOPTS_VALUE && fmt->streams[a_idx]->duration > 0) {
            dur_sec = (double)fmt->streams[a_idx]->duration * av_q2d(fmt->streams[a_idx]->time_base);
        }

        UpSession sess{};
        sess.my_gen = my_gen;
        sess.v_ctx = v_ctx;
        sess.a_ctx = a_ctx;
        sess.v_tb = (v_idx >= 0) ? av_q2d(fmt->streams[v_idx]->time_base) : 0.0;
        sess.a_tb = (a_idx >= 0) ? av_q2d(fmt->streams[a_idx]->time_base) : 0.0;
        sess.v_frame_dur = 1.0 / 30.0;
        if (v_idx >= 0) {
            AVRational fr = av_guess_frame_rate(fmt, fmt->streams[v_idx], NULL);
            if (fr.num > 0 && fr.den > 0) {
                double fps = av_q2d(fr);
                if (fps >= 10.0 && fps <= 120.0) sess.v_frame_dur = 1.0 / fps;
            }
        }
        sess.init_start = init_start;
        sess.is_local_proxy = is_local_proxy;
        sess.slice_start_sec = cur_slice_start;
        if (fmt->start_time != AV_NOPTS_VALUE) {
            double st_s = (double)fmt->start_time / (double)AV_TIME_BASE;
            if (cur_slice_start > 0.5) {
                sess.base_start_sec = (st_s < cur_slice_start * 0.5) ? (st_s - cur_slice_start) : 0.0;
            } else {
                sess.base_start_sec = (init_start < 1.0 && st_s > 5.0) ? st_s : 0.0;
            }
            sess.base_start_set = 1;
        }
        sess.wait_first_video = (v_ctx != NULL) ? 1 : 0;
        sess.wait_video_since = up_qpc_sec();
        sess.v_eof_idle = (v_ctx == NULL) ? 1 : 0;
        sess.a_eof_idle = (a_ctx == NULL) ? 1 : 0;
        sess.v_done = (v_ctx == NULL) ? 1 : 0;
        sess.a_done = (a_ctx == NULL) ? 1 : 0;

        up_pq_init(&sess.vq);
        up_pq_init(&sess.aq);
        InitializeCriticalSection(&sess.clk_lock);

        int is_hls_fmt = (fmt->iformat && fmt->iformat->name && strstr(fmt->iformat->name, "hls") != NULL) ? 1 : 0;
        int consec_read_err = 0;

        if (hls_proxy.active && init_start > cur_slice_start + 0.25) {
            sess.seek_goal_pts = init_start;
            if (v_ctx) InterlockedExchange(&sess.seek_skip_active, 1);
            if (a_ctx) InterlockedExchange(&sess.a_seek_skip_active, 1);
        } else if (!did_early_seek && init_start > 0.5 && dur_sec > 1.5) {
            double clamped = init_start;
            if (clamped > dur_sec - 1.0) clamped = dur_sec - 1.0;
            if (clamped < 0.0) clamped = 0.0;
            int64_t ts = (int64_t)((sess.base_start_sec + clamped) * (double)AV_TIME_BASE);
            int iskr = av_seek_frame(fmt, -1, ts, AVSEEK_FLAG_BACKWARD);
            up_log("Seek inicial req=%.2fs dur=%.2fs hls=%d ret=%d", clamped, dur_sec, is_hls_fmt, iskr);
            if (iskr >= 0) {
                sess.seek_goal_pts = clamped;
                if (v_ctx) InterlockedExchange(&sess.seek_skip_active, 1);
                if (a_ctx) InterlockedExchange(&sess.a_seek_skip_active, 1);
            }
        }

        EnterCriticalSection(&g_up.lock);
        g_up.duration = dur_sec;
        g_up.position = (init_start > 0.0) ? init_start : 0.0;
        g_up.ready = 1;
        g_up.finished = 0;
        g_up.hud_wake_until_ms = GetTickCount64() + 1500;
        LeaveCriticalSection(&g_up.lock);

        audio_flush_buffer();
        video_on_url_started();
        int vw_log = 0, vh_log = 0;
        double vfps_log = 0.0;
        const char *vcodec_log = "none";
        if (v_idx >= 0 && v_idx < (int)fmt->nb_streams) {
            AVCodecParameters *vcp = fmt->streams[v_idx]->codecpar;
            vw_log = vcp->width; vh_log = vcp->height;
            AVRational fr = fmt->streams[v_idx]->avg_frame_rate;
            if (fr.num <= 0 || fr.den <= 0) fr = fmt->streams[v_idx]->r_frame_rate;
            if (fr.num > 0 && fr.den > 0) vfps_log = (double)fr.num / (double)fr.den;
            const char *cn = avcodec_get_name(vcp->codec_id);
            if (cn) vcodec_log = cn;
        }
        up_log("Listo (dur=%.1fs, v=%d [%dx%d@%.2ffps %s], a=%d, hls=%d, slicer=%d, carga=%.2fs)",
               dur_sec, v_idx, vw_log, vh_log, vfps_log, vcodec_log, a_idx, is_hls_fmt, hls_proxy.active, up_qpc_sec() - t_open0);

        HANDLE h_a = a_ctx ? CreateThread(NULL, 0, up_audio_thread, &sess, 0, NULL) : NULL;
        HANDLE h_v = v_ctx ? CreateThread(NULL, 0, up_video_thread, &sess, 0, NULL) : NULL;

        while (!g_up.stop_req && g_up.generation == my_gen) {
            int do_seek = 0;
            double seek_to = 0.0;
            int is_paused = 0;

            EnterCriticalSection(&g_up.lock);
            if (g_up.seek_pending) {
                do_seek = 1;
                seek_to = g_up.seek_target;
                g_up.seek_pending = 0;
            }
            is_paused = g_up.paused;
            LeaveCriticalSection(&g_up.lock);

            if (do_seek) {
                if (dur_sec > 1.5) {
                    if (seek_to < 0.0) seek_to = 0.0;
                    if (seek_to > dur_sec - 1.0) seek_to = dur_sec - 1.0;
                } else if (dur_sec > 0.5) {
                    if (seek_to < 0.0) seek_to = 0.0;
                    if (seek_to > dur_sec - 0.5) seek_to = dur_sec - 0.5;
                } else if (seek_to < 0.0) {
                    seek_to = 0.0;
                }

                if (hls_proxy.active) {
                    double new_slice_start = 0.0;
                    std::string slice_u = up_hls_build_slice(&hls_proxy, seek_to, &new_slice_start);
                    avformat_close_input(&fmt);
                    AVFormatContext *nfmt = open_av_input(slice_u, 1, 0);
                    if (!nfmt) {
                        if (g_up.stop_req || g_up.generation != my_gen) break;
                        up_log("HLS slice-seek fallo al abrir %.2fs", seek_to);
                        eof_reached = 1;
                        break;
                    }
                    fmt = nfmt;
                    select_streams(fmt, &v_idx, &a_idx);
                    cur_slice_start = new_slice_start;

                    up_pq_clear(&sess.vq);
                    up_pq_clear(&sess.aq);
                    up_pq_set_eof(&sess.vq, 0);
                    up_pq_set_eof(&sess.aq, 0);
                    if (v_ctx) InterlockedExchange(&sess.v_eof_idle, 0);
                    if (a_ctx) InterlockedExchange(&sess.a_eof_idle, 0);
                    audio_flush_buffer();
                    consec_read_err = 0;

                    EnterCriticalSection(&sess.clk_lock);
                    sess.has_audio_clock = 0;
                    sess.slice_start_sec = new_slice_start;
                    sess.seek_goal_pts = seek_to;
                    if (fmt->start_time != AV_NOPTS_VALUE) {
                        double st_s = (double)fmt->start_time / (double)AV_TIME_BASE;
                        if (new_slice_start > 0.5) {
                            sess.base_start_sec = (st_s < new_slice_start * 0.5) ? (st_s - new_slice_start) : 0.0;
                        } else {
                            sess.base_start_sec = (st_s > 5.0) ? st_s : 0.0;
                        }
                        sess.base_start_set = 1;
                    } else {
                        sess.base_start_set = 0;
                    }
                    LeaveCriticalSection(&sess.clk_lock);

                    int need_trim = ((seek_to - new_slice_start) > 0.25) ? 1 : 0;
                    InterlockedExchange(&sess.seek_skip_active, (v_ctx && need_trim) ? 1 : 0);
                    InterlockedExchange(&sess.a_seek_skip_active, (a_ctx && need_trim) ? 1 : 0);
                    InterlockedExchange(&sess.need_pause_frame, is_paused ? 1 : 0);
                    if (v_ctx) {
                        sess.wait_video_since = up_qpc_sec();
                        InterlockedExchange(&sess.wait_first_video, 1);
                    }
                    EnterCriticalSection(&g_up.lock);
                    if (!g_up.seek_pending) {
                        g_up.position = seek_to;
                        g_up.seek_hold_pos = seek_to;
                        g_up.seek_hold_until_ms = GetTickCount64() + 1400;
                    }
                    LeaveCriticalSection(&g_up.lock);
                    up_log("HLS slice-seek OK req=%.2fs seg=%.2fs v=%d a=%d", seek_to, new_slice_start, v_idx, a_idx);
                } else {
                    int64_t ts = (int64_t)((sess.base_start_sec + seek_to) * (double)AV_TIME_BASE);
                    int sk_ret = av_seek_frame(fmt, -1, ts, AVSEEK_FLAG_BACKWARD);
                    if (sk_ret < 0) sk_ret = avformat_seek_file(fmt, -1, INT64_MIN, ts, INT64_MAX, 0);
                    up_log("Seek req=%.2fs dur=%.2fs hls=%d ret=%d", seek_to, dur_sec, is_hls_fmt, sk_ret);
                    if (sk_ret >= 0) {
                        up_pq_clear(&sess.vq);
                        up_pq_clear(&sess.aq);
                        up_pq_set_eof(&sess.vq, 0);
                        up_pq_set_eof(&sess.aq, 0);
                        if (v_ctx) InterlockedExchange(&sess.v_eof_idle, 0);
                        if (a_ctx) InterlockedExchange(&sess.a_eof_idle, 0);
                        audio_flush_buffer();
                        consec_read_err = 0;
                        EnterCriticalSection(&sess.clk_lock);
                        sess.has_audio_clock = 0;
                        sess.seek_goal_pts = seek_to;
                        LeaveCriticalSection(&sess.clk_lock);
                        int do_trim = (seek_to > 0.25) ? 1 : 0;
                        InterlockedExchange(&sess.seek_skip_active, (v_ctx && do_trim) ? 1 : 0);
                        InterlockedExchange(&sess.a_seek_skip_active, (a_ctx && do_trim) ? 1 : 0);
                        InterlockedExchange(&sess.need_pause_frame, is_paused ? 1 : 0);
                        if (v_ctx) {
                            sess.wait_video_since = up_qpc_sec();
                            InterlockedExchange(&sess.wait_first_video, 1);
                        }
                        EnterCriticalSection(&g_up.lock);
                        if (!g_up.seek_pending) {
                            g_up.position = seek_to;
                            g_up.seek_hold_pos = seek_to;
                            g_up.seek_hold_until_ms = GetTickCount64() + 1400;
                        }
                        LeaveCriticalSection(&g_up.lock);
                    } else {
                        EnterCriticalSection(&g_up.lock);
                        if (!g_up.seek_pending) g_up.seek_hold_until_ms = 0;
                        LeaveCriticalSection(&g_up.lock);
                    }
                }
            }

            size_t vc = 0, vb = 0, ac = 0, ab = 0;
            up_pq_stats(&sess.vq, &vc, &vb);
            up_pq_stats(&sess.aq, &ac, &ab);
            int full = 0;
            if (v_ctx && a_ctx) {
                if (vc > 0 && ac > 0 && ((vc >= 160 && ac >= 160) || (vb + ab >= 24 * 1024 * 1024) || vc >= 420 || ac >= 640)) {
                    full = 1;
                } else if (vb + ab >= 64 * 1024 * 1024) {
                    full = 1;
                }
            } else if (v_ctx) {
                if (vc >= 160 || vb >= 24 * 1024 * 1024) full = 1;
            } else if (a_ctx) {
                if (ac >= 200 || ab >= 8 * 1024 * 1024) full = 1;
            }
            if (full) {
                Sleep(10);
                continue;
            }

            int rret = av_read_frame(fmt, pkt);
            if (rret < 0) {
                if (rret == AVERROR_EOF) {
                    up_pq_set_eof(&sess.vq, 1);
                    up_pq_set_eof(&sess.aq, 1);
                    while (!g_up.stop_req && g_up.generation == my_gen && (!sess.v_eof_idle || !sess.a_eof_idle)) {
                        int sp = 0;
                        EnterCriticalSection(&g_up.lock);
                        sp = g_up.seek_pending;
                        LeaveCriticalSection(&g_up.lock);
                        if (sp) break;
                        Sleep(20);
                    }
                    int sp_eof = 0;
                    EnterCriticalSection(&g_up.lock);
                    sp_eof = g_up.seek_pending;
                    LeaveCriticalSection(&g_up.lock);
                    if (g_up.stop_req || g_up.generation != my_gen) break;
                    if (sp_eof) {
                        up_pq_set_eof(&sess.vq, 0);
                        up_pq_set_eof(&sess.aq, 0);
                        continue;
                    }
                    while (!g_up.stop_req && g_up.generation == my_gen && audio_get_buffered_ms() > 40) {
                        EnterCriticalSection(&g_up.lock);
                        sp_eof = g_up.seek_pending;
                        LeaveCriticalSection(&g_up.lock);
                        if (sp_eof) break;
                        Sleep(20);
                    }
                    if (sp_eof) {
                        up_pq_set_eof(&sess.vq, 0);
                        up_pq_set_eof(&sess.aq, 0);
                        continue;
                    }
                    eof_reached = 1;
                    break;
                }
                if (g_up.stop_req || g_up.generation != my_gen) break;
                if (rret != AVERROR(EAGAIN)) {
                    consec_read_err++;
                    if (consec_read_err == 1 || consec_read_err == 12) {
                        char eb[128] = {0};
                        av_strerror(rret, eb, sizeof(eb));
                        up_log("av_read_frame error #%d: %s (%d)", consec_read_err, eb, rret);
                    }
                    if (consec_read_err >= 12) {
                        eof_reached = 1;
                        break;
                    }
                }
                Sleep(15);
                continue;
            }
            consec_read_err = 0;

            const AVRational tb_us = { 1, AV_TIME_BASE };
            if (pkt->stream_index == v_idx && v_ctx) {
                av_packet_rescale_ts(pkt, fmt->streams[v_idx]->time_base, tb_us);
                AVPacket *cp = av_packet_alloc();
                if (cp) {
                    av_packet_move_ref(cp, pkt);
                    up_pq_push(&sess.vq, cp);
                } else {
                    av_packet_unref(pkt);
                }
            } else if (pkt->stream_index == a_idx && a_ctx) {
                av_packet_rescale_ts(pkt, fmt->streams[a_idx]->time_base, tb_us);
                AVPacket *cp = av_packet_alloc();
                if (cp) {
                    av_packet_move_ref(cp, pkt);
                    up_pq_push(&sess.aq, cp);
                } else {
                    av_packet_unref(pkt);
                }
            } else {
                av_packet_unref(pkt);
            }
        }

        up_pq_set_abort(&sess.vq, 1);
        up_pq_set_abort(&sess.aq, 1);
        if (h_v) { WaitForSingleObject(h_v, 3000); CloseHandle(h_v); }
        if (h_a) { WaitForSingleObject(h_a, 3000); CloseHandle(h_a); }
        up_pq_destroy(&sess.vq);
        up_pq_destroy(&sess.aq);
        DeleteCriticalSection(&sess.clk_lock);
    }

cleanup:
    if (v_ctx) avcodec_free_context(&v_ctx);
    if (a_ctx) avcodec_free_context(&a_ctx);
    if (fmt) avformat_close_input(&fmt);
    if (pkt) av_packet_free(&pkt);
    up_hls_proxy_destroy(&hls_proxy);
    audio_flush_buffer();

    int notify_eos = 0;
    int failed_open = 0;
    UrlPlayerEosCb cb = NULL;
    EnterCriticalSection(&g_up.lock);
    if (g_up.generation == my_gen) {
        g_up.finished = (!g_up.stop_req) ? 1 : 0;
        g_up.ready = 0;
        InterlockedExchange(&g_up.active, 0);
        if (eof_reached && !g_up.stop_req) {
            notify_eos = 1;
            cb = g_up.on_eos;
        } else if (!g_up.stop_req) {
            failed_open = 1;
        }
    }
    LeaveCriticalSection(&g_up.lock);

    if (notify_eos) {
        printf("[URL-VIDEO] Reproduccion finalizada (EOS).\n");
        fflush(stdout);
        if (cb) cb();
    } else if (failed_open) {
        up_log("Apertura/decodificacion interrumpida sin EOS; cerrando pantalla de carga.");
        video_on_url_stopped();
    }
    return 0;
}
static void up_stop_thread_only(void) {
    if (!g_up.lock_ready) return;
    InterlockedIncrement(&g_up.generation);
    InterlockedExchange(&g_up.stop_req, 1);

    HANDLE th = NULL;
    EnterCriticalSection(&g_up.lock);
    th = g_up.thread;
    g_up.thread = NULL;
    g_up.ready = 0;
    g_up.finished = 0;
    g_up.paused = 0;
    g_up.seek_pending = 0;
    g_up.hud_dragging = 0;
    InterlockedExchange(&g_up.active, 0);
    LeaveCriticalSection(&g_up.lock);

    if (th) {
        WaitForSingleObject(th, 4000);
        CloseHandle(th);
    }
    audio_flush_buffer();
}

extern "C" void url_player_init(UrlPlayerEosCb on_eos) {
    memset(&g_up, 0, sizeof(g_up));
    InitializeCriticalSection(&g_up.lock);
    g_up.lock_ready = 1;
    g_up.on_eos = on_eos;
    av_log_set_level(AV_LOG_FATAL);
    avformat_network_init();
}

extern "C" void url_player_play(const char *url, float start_pos_sec) {
    if (!g_up.lock_ready) return;
    if (!url || !url[0]) {
        up_stop_thread_only();
        EnterCriticalSection(&g_up.lock);
        g_up.duration = 0.0;
        g_up.position = 0.0;
        g_up.ready = 0;
        g_up.finished = 1;
        LeaveCriticalSection(&g_up.lock);
        video_on_url_stopped();
        return;
    }
    up_stop_thread_only();

    LONG new_gen = InterlockedIncrement(&g_up.generation);
    InterlockedExchange(&g_up.stop_req, 0);
    InterlockedExchange(&g_up.active, 1);

    EnterCriticalSection(&g_up.lock);
    g_up.url = url;
    g_up.start_pos = (start_pos_sec > 0.0f) ? (double)start_pos_sec : 0.0;
    g_up.duration = 0.0;
    g_up.position = g_up.start_pos;
    g_up.ready = 0;
    g_up.finished = 0;
    g_up.paused = 0;
    g_up.seek_pending = 0;
    g_up.seek_hold_pos = g_up.start_pos;
    g_up.seek_hold_until_ms = 0;
    g_up.hud_alpha = 1.0f;
    g_up.hud_mouse_inside = 0;
    g_up.hud_wake_until_ms = GetTickCount64() + 2400;
    g_up.hud_vol_expand = 0.0f;
    g_up.hud_prog_expand = 0.0f;
    g_up.hud_prog_vis_inited = 0;
    g_up.hud_vol_active_until_ms = 0;
    g_up.hud_prog_active_until_ms = 0;
    g_up.last_hud_sec = up_qpc_sec();
    g_up.thread = CreateThread(NULL, 0, up_playback_thread, (LPVOID)(intptr_t)new_gen, 0, NULL);
    LeaveCriticalSection(&g_up.lock);
    video_on_connecting();
}

extern "C" void url_player_scrub(float pos_sec) {
    if (!g_up.lock_ready || !g_up.active) return;
    EnterCriticalSection(&g_up.lock);
    double tgt = (pos_sec > 0.0f) ? (double)pos_sec : 0.0;
    if (g_up.duration > 0.5 && tgt > g_up.duration - 0.5) tgt = g_up.duration - 0.5;
    g_up.seek_target = tgt;
    g_up.seek_pending = 1;
    g_up.position = tgt;
    g_up.seek_hold_pos = tgt;
    g_up.seek_hold_until_ms = GetTickCount64() + 1800;
    g_up.hud_wake_until_ms = GetTickCount64() + 1300;
    LeaveCriticalSection(&g_up.lock);
}

extern "C" void url_player_set_rate(float rate) {
    if (!g_up.lock_ready || !g_up.active) return;
    EnterCriticalSection(&g_up.lock);
    g_up.paused = (rate <= 0.01f) ? 1 : 0;
    g_up.hud_wake_until_ms = GetTickCount64() + 1300;
    LeaveCriticalSection(&g_up.lock);
    printf("[URL-VIDEO] Estado: %s\n", (rate <= 0.01f) ? "Pausado" : "Reproduciendo");
    fflush(stdout);
}

extern "C" void url_player_toggle_pause(void) {
    if (!g_up.lock_ready || !g_up.active) return;
    int now_p = 0;
    EnterCriticalSection(&g_up.lock);
    g_up.paused = !g_up.paused;
    now_p = g_up.paused;
    g_up.hud_wake_until_ms = GetTickCount64() + 1300;
    LeaveCriticalSection(&g_up.lock);
    printf("[URL-VIDEO] Toggle pausa -> %s\n", now_p ? "Pausado" : "Reproduciendo");
    fflush(stdout);
}

extern "C" void url_player_seek_relative(double delta_sec) {
    if (!g_up.lock_ready || !g_up.active) return;
    EnterCriticalSection(&g_up.lock);
    if (g_up.duration > 0.5) {
        ULONGLONG now_ms = GetTickCount64();
        double base = g_up.seek_pending ? g_up.seek_target
                    : ((now_ms < g_up.seek_hold_until_ms) ? g_up.seek_hold_pos : g_up.position);
        double nxt = base + delta_sec;
        if (nxt < 0.0) nxt = 0.0;
        if (nxt > g_up.duration - 0.5) nxt = g_up.duration - 0.5;
        g_up.seek_target = nxt;
        g_up.seek_pending = 1;
        g_up.position = nxt;
        g_up.seek_hold_pos = nxt;
        g_up.seek_hold_until_ms = now_ms + 1800;
        g_up.hud_wake_until_ms = now_ms + 2800;
    }
    LeaveCriticalSection(&g_up.lock);
}

extern "C" void url_player_stop(void) {
    int was_act = g_up.active;
    up_stop_thread_only();
    if (was_act) {
        video_on_url_stopped();
    }
}

extern "C" void url_player_finish_clean(void) {
    int was_act = g_up.active;
    up_stop_thread_only();
    if (g_up.lock_ready) {
        EnterCriticalSection(&g_up.lock);
        g_up.finished = 1;
        LeaveCriticalSection(&g_up.lock);
    }
    if (was_act) {
        video_on_url_stopped();
    }
}

extern "C" float url_player_playlist_remove(void) {
    float pos = 0.0f;
    if (g_up.lock_ready) {
        EnterCriticalSection(&g_up.lock);
        pos = (float)g_up.position;
        LeaveCriticalSection(&g_up.lock);
    }
    url_player_stop();
    return pos;
}

extern "C" int url_player_is_active(void) {
    return g_up.active ? 1 : 0;
}

extern "C" void url_player_get_playback_info(double *duration, double *position, float *rate, int *ready, int *finished) {
    if (!g_up.lock_ready) {
        if (duration) *duration = -1.0;
        if (position) *position = -1.0;
        if (rate) *rate = 0.0f;
        if (ready) *ready = 0;
        if (finished) *finished = 1;
        return;
    }
    EnterCriticalSection(&g_up.lock);
    if (duration) *duration = g_up.duration;
    if (position) {
        if (g_up.seek_pending || GetTickCount64() < g_up.seek_hold_until_ms) {
            *position = g_up.seek_hold_pos;
        } else {
            *position = g_up.position;
        }
    }
    if (rate) *rate = g_up.paused ? 0.0f : 1.0f;
    if (ready) *ready = (g_up.active && g_up.ready) ? 1 : 0;
    if (finished) *finished = g_up.finished ? 1 : 0;
    LeaveCriticalSection(&g_up.lock);
}

extern "C" void url_player_hud_wake(void) {
    if (!g_up.lock_ready) return;
    EnterCriticalSection(&g_up.lock);
    g_up.hud_wake_until_ms = GetTickCount64() + 1300;
    g_up.last_hud_sec = up_qpc_sec();
    LeaveCriticalSection(&g_up.lock);
}

struct IosHudLayout {
    float w, h, s, m;
    float close_cx, close_cy, close_r;
    float win_x, win_y, win_w, win_h;
    float vol_x, vol_y, vol_w, vol_h;
    float vol_bx, vol_bw, vol_cy;
    float mute_cx, mute_cy, mute_r;
    float play_cx, play_cy, play_r;
    float rew_cx, rew_cy, skip_r;
    float fwd_cx, fwd_cy;
    float bot_x, bot_y, bot_w, bot_h;
    float bar_x, bar_w, bar_cy;
};

static void ios_hud_calc_layout(int iw, int ih, IosHudLayout *L) {
    float w = (float)(iw > 160 ? iw : URL_HUD_W);
    float h = (float)(ih > 120 ? ih : URL_HUD_H);
    float s = h / 720.0f;
    if (w / 1280.0f < s) s = w / 1280.0f;
    if (s < 0.56f) s = 0.56f;
    if (s > 1.35f) s = 1.35f;

    L->w = w; L->h = h; L->s = s;
    L->m = 32.0f * s;

    L->close_r  = 21.0f * s;
    L->close_cx = L->m + L->close_r;
    L->close_cy = L->m + L->close_r;

    L->win_h = 42.0f * s;
    L->win_w = 92.0f * s;
    L->win_x = L->close_cx + L->close_r + 8.0f * s;
    L->win_y = L->m;

    L->vol_h  = 42.0f * s;
    L->vol_w  = 200.0f * s;
    if (L->vol_w > w * 0.36f) L->vol_w = w * 0.36f;
    L->vol_x  = w - L->m - L->vol_w;
    L->vol_y  = L->m;
    L->vol_cy = L->vol_y + L->vol_h * 0.5f;
    L->vol_bx = L->vol_x + 4.0f * s;
    L->vol_bw = L->vol_w - 48.0f * s;
    if (L->vol_bw < 40.0f * s) L->vol_bw = 40.0f * s;
    L->mute_cx = L->vol_x + L->vol_w - 20.0f * s;
    L->mute_cy = L->vol_cy;
    L->mute_r  = 21.0f * s;

    L->play_cx = w * 0.5f;
    L->play_cy = h * 0.5f;
    L->play_r  = 46.0f * s;
    L->skip_r  = 35.0f * s;
    float gap  = 150.0f * s;
    if (gap > w * 0.28f) gap = w * 0.28f;
    L->rew_cx  = L->play_cx - gap;
    L->rew_cy  = L->play_cy;
    L->fwd_cx  = L->play_cx + gap;
    L->fwd_cy  = L->play_cy;

    L->bot_h  = 44.0f * s;
    L->bot_x  = L->m;
    L->bot_w  = w - 2.0f * L->m;
    L->bot_y  = h - L->m - L->bot_h + 6.0f * s;
    L->bar_x  = L->bot_x;
    L->bar_w  = L->bot_w;
    if (L->bar_w < 80.0f) L->bar_w = 80.0f;
    L->bar_cy = L->bot_y + 14.0f * s;
}

static void ios_hud_round_rect(Gdiplus::GraphicsPath &path, float x, float y, float w, float h, float r) {
    if (r * 2.0f > w) r = w * 0.5f;
    if (r * 2.0f > h) r = h * 0.5f;
    if (r < 0.5f) r = 0.5f;
    float d = r * 2.0f;
    path.AddArc(x, y, d, d, 180.0f, 90.0f);
    path.AddArc(x + w - d, y, d, d, 270.0f, 90.0f);
    path.AddArc(x + w - d, y + h - d, d, d, 0.0f, 90.0f);
    path.AddArc(x, y + h - d, d, d, 90.0f, 90.0f);
    path.CloseFigure();
}

static void ios_hud_fmt_time(double sec, int neg, wchar_t *out, int cap) {
    if (sec < 0.0) sec = 0.0;
    int total = (int)llround(sec);
    int hh = total / 3600;
    int mm = (total % 3600) / 60;
    int ss = total % 60;
    const wchar_t *pfx = neg ? L"-" : L"";
    if (hh > 0) swprintf(out, cap, L"%ls%d:%02d:%02d", pfx, hh, mm, ss);
    else        swprintf(out, cap, L"%ls%02d:%02d", pfx, mm, ss);
}

static int ios_hud_hit_internal(float ux, float uy, const IosHudLayout &L) {
    auto in_circle = [](float px, float py, float cx, float cy, float r) -> int {
        float dx = px - cx, dy = py - cy;
        return (dx * dx + dy * dy <= r * r) ? 1 : 0;
    };

    if (in_circle(ux, uy, L.play_cx, L.play_cy, L.play_r + 4.0f)) return URL_HUD_PLAYPAUSE;
    if (in_circle(ux, uy, L.rew_cx,  L.rew_cy,  L.skip_r + 4.0f)) return URL_HUD_REW10;
    if (in_circle(ux, uy, L.fwd_cx,  L.fwd_cy,  L.skip_r + 4.0f)) return URL_HUD_FWD10;
    if (in_circle(ux, uy, L.close_cx, L.close_cy, L.close_r + 3.0f)) return URL_HUD_CLOSE;

    if (ux >= L.win_x && ux <= L.win_x + L.win_w && uy >= L.win_y && uy <= L.win_y + L.win_h) {
        return (ux < L.win_x + L.win_w * 0.5f) ? URL_HUD_TOPMOST : URL_HUD_FULLSCREEN;
    }

    if (ux >= L.vol_x && ux <= L.vol_x + L.vol_w && uy >= L.vol_y && uy <= L.vol_y + L.vol_h) {
        if (ux >= L.mute_cx - L.mute_r) return URL_HUD_MUTE;
        return URL_HUD_VOL_BAR;
    }

    if (ux >= L.bar_x - 10.0f && ux <= L.bar_x + L.bar_w + 10.0f &&
        uy >= L.bar_cy - 18.0f * L.s && uy <= L.bar_cy + 18.0f * L.s) {
        return URL_HUD_BAR;
    }
    return URL_HUD_NONE;
}

extern "C" void url_player_hud_set_viewport(int w, int h, int is_fullscreen, int is_topmost) {
    if (!g_up.lock_ready) return;
    EnterCriticalSection(&g_up.lock);
    if (w > 160) g_up.hud_vw = w;
    if (h > 120) g_up.hud_vh = h;
    g_up.hud_is_fs = is_fullscreen ? 1 : 0;
    g_up.hud_is_topmost = is_topmost ? 1 : 0;
    LeaveCriticalSection(&g_up.lock);
}

extern "C" void url_player_toggle_subtitles(void) {
    if (!g_up.lock_ready) return;
    EnterCriticalSection(&g_up.lock);
    if (g_up.subs_gen != g_up.generation) {
        g_up.subs.clear();
        g_up.subs_gen = g_up.generation;
        g_up.subs_enabled = 1;
    }
    g_up.subs_enabled = g_up.subs_enabled ? 0 : 1;
    g_up.last_sub_idx = -2;
    LeaveCriticalSection(&g_up.lock);
}

extern "C" int url_player_is_paused(void) {
    if (!g_up.lock_ready || !g_up.active) return 0;
    EnterCriticalSection(&g_up.lock);
    int p = g_up.paused ? 1 : 0;
    LeaveCriticalSection(&g_up.lock);
    return p;
}

extern "C" int url_player_hud_hit_test(float ux, float uy) {
    if (!g_up.lock_ready) return URL_HUD_NONE;
    int vw = URL_HUD_W, vh = URL_HUD_H;
    EnterCriticalSection(&g_up.lock);
    if (g_up.hud_vw > 160) vw = g_up.hud_vw;
    if (g_up.hud_vh > 120) vh = g_up.hud_vh;
    LeaveCriticalSection(&g_up.lock);
    IosHudLayout L;
    ios_hud_calc_layout(vw, vh, &L);
    return ios_hud_hit_internal(ux, uy, L);
}

extern "C" int url_player_hud_needs_tick(void) {
    if (!g_up.lock_ready || !g_up.active) return 0;
    int need = 0;
    float cur_vol = audio_get_volume_linear();
    if (cur_vol < 0.0f) cur_vol = 0.0f;
    if (cur_vol > 1.0f) cur_vol = 1.0f;
    EnterCriticalSection(&g_up.lock);
    ULONGLONG now = GetTickCount64();
    float pp_tgt = g_up.paused ? 0.0f : 1.0f;
    float vol_exp_tgt = (g_up.hud_vol_dragging || g_up.hud_hover == URL_HUD_VOL_BAR ||
                         g_up.hud_hover == URL_HUD_MUTE || now < g_up.hud_vol_active_until_ms) ? 1.0f : 0.0f;
    float prog_exp_tgt = (g_up.hud_dragging || g_up.hud_hover == URL_HUD_BAR ||
                          now < g_up.hud_prog_active_until_ms) ? 1.0f : 0.0f;
    double p_pos = g_up.hud_dragging ? g_up.hud_drag_pos : g_up.position;
    float prog_tgt = (g_up.duration > 0.5) ? (float)(p_pos / g_up.duration) : 0.0f;
    if (prog_tgt < 0.0f) prog_tgt = 0.0f;
    if (prog_tgt > 1.0f) prog_tgt = 1.0f;
    int sub_changed = 0;
    if (g_up.subs_gen != g_up.generation) {
        if (!g_up.subs.empty()) sub_changed = 1;
        g_up.subs.clear();
        g_up.subs_gen = g_up.generation;
        g_up.subs_enabled = 1;
        g_up.last_sub_idx = -1;
    }
    if (g_up.subs_enabled && !g_up.subs.empty()) {
        int cur_si = -1;
        for (size_t si = 0; si < g_up.subs.size(); si++) {
            if (p_pos >= g_up.subs[si].start_s && p_pos <= g_up.subs[si].end_s) { cur_si = (int)si; break; }
        }
        if (cur_si != g_up.last_sub_idx) sub_changed = 1;
    } else if (g_up.last_sub_idx >= 0) {
        sub_changed = 1;
    }
    if (sub_changed || g_up.hud_alpha > 0.005f || (g_up.paused && g_up.hud_mouse_inside) || g_up.hud_dragging || g_up.hud_vol_dragging ||
        g_up.hud_hover != URL_HUD_NONE || now < g_up.hud_wake_until_ms ||
        fabsf(pp_tgt - g_up.hud_pp_val) > 0.003f || fabsf(g_up.hud_pp_vel) > 0.01f || g_up.hud_pp_flash > 0.008f ||
        fabsf(vol_exp_tgt - g_up.hud_vol_expand) > 0.003f || fabsf(prog_exp_tgt - g_up.hud_prog_expand) > 0.003f ||
        (g_up.hud_vol_vis_inited && fabsf(cur_vol - g_up.hud_vol_vis_frac) > 0.0015f) ||
        (g_up.hud_prog_vis_inited && fabsf(prog_tgt - g_up.hud_prog_vis_frac) > 0.0015f)) {
        need = 1;
    }
    LeaveCriticalSection(&g_up.lock);
    return need;
}

extern "C" int url_player_hud_on_mouse_move(float ux, float uy) {
    if (!g_up.lock_ready) return 0;
    int need_redraw = 0, hand = 0;
    float new_vol = -1.0f;

    EnterCriticalSection(&g_up.lock);
    int vw = (g_up.hud_vw > 160) ? g_up.hud_vw : URL_HUD_W;
    int vh = (g_up.hud_vh > 120) ? g_up.hud_vh : URL_HUD_H;
    IosHudLayout L;
    ios_hud_calc_layout(vw, vh, &L);

    g_up.hud_mouse_inside = 1;
    g_up.hud_wake_until_ms = GetTickCount64() + 1300;

    if (g_up.hud_dragging && g_up.duration > 0.5) {
        double frac = (double)(ux - L.bar_x) / (double)L.bar_w;
        if (frac < 0.0) frac = 0.0;
        if (frac > 1.0) frac = 1.0;
        g_up.hud_drag_pos = frac * g_up.duration;
        g_up.hud_hover = URL_HUD_BAR;
        need_redraw = 1;
        hand = 1;
    } else if (g_up.hud_vol_dragging) {
        float vf = (ux - L.vol_bx) / L.vol_bw;
        if (vf < 0.0f) vf = 0.0f;
        if (vf > 1.0f) vf = 1.0f;
        new_vol = vf;
        if (vf > 0.02f) g_up.hud_pre_mute_vol = vf;
        g_up.hud_hover = URL_HUD_VOL_BAR;
        need_redraw = 1;
        hand = 1;
    } else {
        int nh = ios_hud_hit_internal(ux, uy, L);
        if (nh != g_up.hud_hover) {
            g_up.hud_hover = nh;
            need_redraw = 1;
        }
        if (nh != URL_HUD_NONE) hand = 1;
        if (g_up.hud_alpha < 0.98f) need_redraw = 1;
    }
    LeaveCriticalSection(&g_up.lock);

    if (new_vol >= 0.0f) {
        audio_set_volume_linear(new_vol);
    }
    if (need_redraw && hand) return 2;
    if (need_redraw) return 1;
    if (hand) return 3;
    return 0;
}

extern "C" void url_player_hud_on_mouse_leave(void) {
    if (!g_up.lock_ready) return;
    EnterCriticalSection(&g_up.lock);
    g_up.hud_mouse_inside = 0;
    if (!g_up.hud_dragging && !g_up.hud_vol_dragging) {
        g_up.hud_hover = URL_HUD_NONE;
        g_up.hud_pressed = URL_HUD_NONE;
        g_up.hud_wake_until_ms = 0;
        g_up.hud_vol_active_until_ms = 0;
        g_up.hud_prog_active_until_ms = 0;
        g_up.last_hud_sec = up_qpc_sec();
    }
    LeaveCriticalSection(&g_up.lock);
}

extern "C" int url_player_hud_on_mouse_down(float ux, float uy) {
    if (!g_up.lock_ready) return URL_HUD_NONE;
    int hit = URL_HUD_NONE;
    float new_vol = -1.0f;

    EnterCriticalSection(&g_up.lock);
    int vw = (g_up.hud_vw > 160) ? g_up.hud_vw : URL_HUD_W;
    int vh = (g_up.hud_vh > 120) ? g_up.hud_vh : URL_HUD_H;
    IosHudLayout L;
    ios_hud_calc_layout(vw, vh, &L);

    g_up.hud_mouse_inside = 1;
    g_up.hud_wake_until_ms = GetTickCount64() + 1500;
    hit = ios_hud_hit_internal(ux, uy, L);
    g_up.hud_hover = hit;
    g_up.hud_pressed = hit;

    if (hit == URL_HUD_BAR && g_up.duration > 0.5) {
        double frac = (double)(ux - L.bar_x) / (double)L.bar_w;
        if (frac < 0.0) frac = 0.0;
        if (frac > 1.0) frac = 1.0;
        g_up.hud_dragging = 1;
        g_up.hud_drag_pos = frac * g_up.duration;
    } else if (hit == URL_HUD_VOL_BAR) {
        float vf = (ux - L.vol_bx) / L.vol_bw;
        if (vf < 0.0f) vf = 0.0f;
        if (vf > 1.0f) vf = 1.0f;
        g_up.hud_vol_dragging = 1;
        new_vol = vf;
        if (vf > 0.02f) g_up.hud_pre_mute_vol = vf;
    }
    LeaveCriticalSection(&g_up.lock);

    if (new_vol >= 0.0f) {
        audio_set_volume_linear(new_vol);
    }
    return hit;
}

extern "C" int url_player_hud_on_mouse_up(float ux, float uy) {
    if (!g_up.lock_ready) return URL_HUD_NONE;
    int act = URL_HUD_NONE;
    int do_seek = 0;
    double seek_val = 0.0;
    int do_toggle_mute = 0;
    float restore_vol = 0.6f;

    EnterCriticalSection(&g_up.lock);
    int vw = (g_up.hud_vw > 160) ? g_up.hud_vw : URL_HUD_W;
    int vh = (g_up.hud_vh > 120) ? g_up.hud_vh : URL_HUD_H;
    IosHudLayout L;
    ios_hud_calc_layout(vw, vh, &L);

    int pressed = g_up.hud_pressed;
    g_up.hud_pressed = URL_HUD_NONE;
    g_up.hud_wake_until_ms = g_up.hud_mouse_inside ? (GetTickCount64() + 2800) : 0;

    if (g_up.hud_dragging) {
        g_up.hud_dragging = 0;
        do_seek = 1;
        seek_val = g_up.hud_drag_pos;
        act = URL_HUD_BAR;
    } else if (g_up.hud_vol_dragging) {
        g_up.hud_vol_dragging = 0;
        act = URL_HUD_VOL_BAR;
    } else if (pressed != URL_HUD_NONE) {
        int cur = ios_hud_hit_internal(ux, uy, L);
        if (cur == pressed) {
            act = cur;
            if (act == URL_HUD_MUTE) {
                do_toggle_mute = 1;
                restore_vol = (g_up.hud_pre_mute_vol > 0.04f) ? g_up.hud_pre_mute_vol : 0.6f;
            }
        }
    }
    LeaveCriticalSection(&g_up.lock);

    if (do_seek) {
        url_player_scrub((float)seek_val);
    } else if (act == URL_HUD_PLAYPAUSE) {
        url_player_toggle_pause();
    } else if (act == URL_HUD_REW10) {
        url_player_seek_relative(-10.0);
    } else if (act == URL_HUD_FWD10) {
        url_player_seek_relative(10.0);
    } else if (do_toggle_mute) {
        float cur_v = audio_get_volume_linear();
        if (cur_v > 0.01f) {
            EnterCriticalSection(&g_up.lock);
            g_up.hud_pre_mute_vol = cur_v;
            LeaveCriticalSection(&g_up.lock);
            audio_set_volume_linear(0.0f);
        } else {
            audio_set_volume_linear(restore_vol);
        }
    }
    return act;
}

extern "C" float url_player_hud_render_bgra(uint8_t *out_bgra, int w, int h) {
    if (!out_bgra || w < 160 || h < 120 || !g_up.lock_ready) return 0.0f;

    double dur = 0.0, pos = 0.0;
    int paused = 0, hover = URL_HUD_NONE, pressed = URL_HUD_NONE;
    int dragging = 0, vol_drag = 0, is_fs = 0, is_top = 0;
    float a = 0.0f;

    EnterCriticalSection(&g_up.lock);
    g_up.hud_vw = w;
    g_up.hud_vh = h;
    double now_s = up_qpc_sec();
    float dt = (g_up.last_hud_sec > 0.0) ? (float)(now_s - g_up.last_hud_sec) : 0.016f;
    if (dt < 0.001f) dt = 0.001f;
    if (dt > 0.1f) dt = 0.1f;
    g_up.last_hud_sec = now_s;

    ULONGLONG now_ms = GetTickCount64();
    float target = ((g_up.paused && g_up.hud_mouse_inside) || g_up.hud_dragging || g_up.hud_vol_dragging ||
                    g_up.hud_hover != URL_HUD_NONE || now_ms < g_up.hud_wake_until_ms) ? 1.0f : 0.0f;
    float speed = (target > g_up.hud_alpha) ? 15.0f : (g_up.hud_mouse_inside ? 7.5f : 18.0f);
    g_up.hud_alpha += (target - g_up.hud_alpha) * (1.0f - expf(-speed * dt));
    if (fabsf(target - g_up.hud_alpha) < 0.006f) g_up.hud_alpha = target;

    float pp_target = g_up.paused ? 0.0f : 1.0f;
    if (!g_up.hud_pp_inited) {
        g_up.hud_pp_val = pp_target;
        g_up.hud_pp_vel = 0.0f;
        g_up.hud_pp_flash = 0.0f;
        g_up.hud_pp_prev_paused = g_up.paused;
        g_up.hud_pp_inited = 1;
    } else {
        if (g_up.paused != g_up.hud_pp_prev_paused) {
            g_up.hud_pp_prev_paused = g_up.paused;
            g_up.hud_pp_flash = 1.0f;
        }
        float rem = dt;
        while (rem > 0.0f) {
            float hstep = (rem > 0.004f) ? 0.004f : rem;
            float acc = 170.0f * (pp_target - g_up.hud_pp_val) - 15.0f * g_up.hud_pp_vel;
            g_up.hud_pp_vel += acc * hstep;
            g_up.hud_pp_val += g_up.hud_pp_vel * hstep;
            rem -= hstep;
        }
        if (fabsf(pp_target - g_up.hud_pp_val) < 0.002f && fabsf(g_up.hud_pp_vel) < 0.008f) {
            g_up.hud_pp_val = pp_target;
            g_up.hud_pp_vel = 0.0f;
        }
        if (g_up.hud_pp_flash > 0.0f) {
            g_up.hud_pp_flash -= dt / 0.24f;
            if (g_up.hud_pp_flash < 0.0f) g_up.hud_pp_flash = 0.0f;
        }
    }

    float cur_vol = audio_get_volume_linear();
    if (cur_vol < 0.0f) cur_vol = 0.0f;
    if (cur_vol > 1.0f) cur_vol = 1.0f;

    /* Fisica de volumen estilo Apple Music (expand + recorrido suave) */
    if (!g_up.hud_vol_vis_inited) {
        g_up.hud_vol_vis_frac = cur_vol;
        g_up.hud_vol_last_val = cur_vol;
        g_up.hud_vol_vis_inited = 1;
    } else if (fabsf(cur_vol - g_up.hud_vol_last_val) > 0.005f) {
        g_up.hud_vol_last_val = cur_vol;
        g_up.hud_vol_active_until_ms = now_ms + 650;
    }
    float target_vol_exp = (g_up.hud_vol_dragging || g_up.hud_hover == URL_HUD_VOL_BAR ||
                            g_up.hud_hover == URL_HUD_MUTE || now_ms < g_up.hud_vol_active_until_ms) ? 1.0f : 0.0f;
    float k_exp = 1.0f - expf(-16.0f * dt);
    if (fabsf(target_vol_exp - g_up.hud_vol_expand) < 0.003f) g_up.hud_vol_expand = target_vol_exp;
    else g_up.hud_vol_expand += (target_vol_exp - g_up.hud_vol_expand) * k_exp;

    float k_vol_vis = g_up.hud_vol_dragging ? (1.0f - expf(-22.0f * dt)) : (1.0f - expf(-13.5f * dt));
    if (fabsf(cur_vol - g_up.hud_vol_vis_frac) < 0.0015f) g_up.hud_vol_vis_frac = cur_vol;
    else g_up.hud_vol_vis_frac += (cur_vol - g_up.hud_vol_vis_frac) * k_vol_vis;

    /* Fisica de barra de progreso estilo Apple Music (expand + recorrido suave) */
    double cur_pos = g_up.hud_dragging ? g_up.hud_drag_pos : g_up.position;
    float target_prog_frac = (g_up.duration > 0.5) ? (float)(cur_pos / g_up.duration) : 0.0f;
    if (target_prog_frac < 0.0f) target_prog_frac = 0.0f;
    if (target_prog_frac > 1.0f) target_prog_frac = 1.0f;
    if (!g_up.hud_prog_vis_inited) {
        if (g_up.duration > 0.5) {
            g_up.hud_prog_vis_frac = target_prog_frac;
            g_up.hud_prog_last_pos = cur_pos;
            g_up.hud_prog_vis_inited = 1;
        } else {
            g_up.hud_prog_vis_frac = 0.0f;
        }
    } else {
        if (!g_up.hud_dragging && fabs(cur_pos - g_up.hud_prog_last_pos) > 2.5) {
            g_up.hud_prog_active_until_ms = now_ms + 550;
        }
        g_up.hud_prog_last_pos = cur_pos;
    }
    float target_prog_exp = (g_up.hud_dragging || g_up.hud_hover == URL_HUD_BAR ||
                             now_ms < g_up.hud_prog_active_until_ms) ? 1.0f : 0.0f;
    if (fabsf(target_prog_exp - g_up.hud_prog_expand) < 0.003f) g_up.hud_prog_expand = target_prog_exp;
    else g_up.hud_prog_expand += (target_prog_exp - g_up.hud_prog_expand) * k_exp;

    float k_prog_vis = g_up.hud_dragging ? (1.0f - expf(-22.0f * dt)) : (1.0f - expf(-13.5f * dt));
    if (fabsf(target_prog_frac - g_up.hud_prog_vis_frac) < 0.0008f) g_up.hud_prog_vis_frac = target_prog_frac;
    else g_up.hud_prog_vis_frac += (target_prog_frac - g_up.hud_prog_vis_frac) * k_prog_vis;

    float pp_val = g_up.hud_pp_val;
    float pp_flash = g_up.hud_pp_flash;
    float vol_exp = g_up.hud_vol_expand;
    float vol_vis = g_up.hud_vol_vis_frac;
    float prog_exp = g_up.hud_prog_expand;
    float prog_vis = g_up.hud_prog_vis_frac;
    a = g_up.hud_alpha;
    dur = g_up.duration;
    pos = cur_pos;
    paused = g_up.paused;
    hover = g_up.hud_hover;
    pressed = g_up.hud_pressed;
    dragging = g_up.hud_dragging;
    vol_drag = g_up.hud_vol_dragging;
    is_fs = g_up.hud_is_fs;
    is_top = g_up.hud_is_topmost;
    if (g_up.subs_gen != g_up.generation) {
        g_up.subs.clear();
        g_up.subs_gen = g_up.generation;
        g_up.subs_enabled = 1;
        g_up.last_sub_idx = -1;
    }
    std::wstring active_sub;
    int active_si = -1;
    if (g_up.subs_enabled && !g_up.subs.empty()) {
        for (size_t si = 0; si < g_up.subs.size(); si++) {
            if (pos >= g_up.subs[si].start_s && pos <= g_up.subs[si].end_s) {
                active_si = (int)si;
                active_sub = g_up.subs[si].text;
                break;
            }
        }
    }
    g_up.last_sub_idx = active_si;
    LeaveCriticalSection(&g_up.lock);

    if (a <= 0.005f && active_sub.empty()) return 0.0f;

    memset(out_bgra, 0, (size_t)w * (size_t)h * 4);
    Gdiplus::Bitmap bmp(w, h, w * 4, PixelFormat32bppPARGB, out_bgra);
    Gdiplus::Graphics g(&bmp);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
    g.SetCompositingQuality(Gdiplus::CompositingQualityHighQuality);
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAlias);

    auto A = [&](int base) -> BYTE {
        int v = (int)lround((float)base * a);
        return (BYTE)(v < 0 ? 0 : (v > 255 ? 255 : v));
    };

    IosHudLayout L;
    ios_hud_calc_layout(w, h, &L);
    float s = L.s;

    /* Degradados sutiles arriba y abajo para legibilidad (estilo flotante iOS / Apple TV+) */
    {
        float top_h = 132.0f * s;
        if (top_h > (float)h * 0.35f) top_h = (float)h * 0.35f;
        Gdiplus::LinearGradientBrush bg_top(
            Gdiplus::PointF(0.0f, -1.0f),
            Gdiplus::PointF(0.0f, top_h),
            Gdiplus::Color(A(118), 0, 0, 0),
            Gdiplus::Color(0, 0, 0, 0)
        );
        bg_top.SetWrapMode(Gdiplus::WrapModeTileFlipXY);
        g.FillRectangle(&bg_top, 0.0f, 0.0f, (float)w, top_h);

        float bot_h = 148.0f * s;
        if (bot_h > (float)h * 0.38f) bot_h = (float)h * 0.38f;
        Gdiplus::LinearGradientBrush bg_bot(
            Gdiplus::PointF(0.0f, (float)h - bot_h),
            Gdiplus::PointF(0.0f, (float)h + 1.0f),
            Gdiplus::Color(0, 0, 0, 0),
            Gdiplus::Color(A(148), 0, 0, 0)
        );
        bg_bot.SetWrapMode(Gdiplus::WrapModeTileFlipXY);
        g.FillRectangle(&bg_bot, 0.0f, (float)h - bot_h, (float)w, bot_h);
    }

    const float sh_y = 1.6f * s;
    Gdiplus::Color col_sh(A(92), 0, 0, 0);

    auto draw_hover_circle = [&](float cx, float cy, float r, int is_hov, int is_prs) {
        if (!is_hov && !is_prs) return;
        Gdiplus::SolidBrush bh(Gdiplus::Color(A(is_prs ? 64 : 30), 255, 255, 255));
        g.FillEllipse(&bh, cx - r, cy - r, r * 2.0f, r * 2.0f);
    };

    /* 1) ARRIBA IZQUIERDA: X flotante */
    draw_hover_circle(L.close_cx, L.close_cy, L.close_r, hover == URL_HUD_CLOSE, pressed == URL_HUD_CLOSE);
    {
        float xr = 8.8f * s;
        int ia = (hover == URL_HUD_CLOSE || pressed == URL_HUD_CLOSE) ? 255 : 236;
        Gdiplus::Pen px_sh(col_sh, 2.7f * s);
        px_sh.SetStartCap(Gdiplus::LineCapRound);
        px_sh.SetEndCap(Gdiplus::LineCapRound);
        g.DrawLine(&px_sh, L.close_cx - xr, L.close_cy - xr + sh_y, L.close_cx + xr, L.close_cy + xr + sh_y);
        g.DrawLine(&px_sh, L.close_cx + xr, L.close_cy - xr + sh_y, L.close_cx - xr, L.close_cy + xr + sh_y);

        Gdiplus::Pen px(Gdiplus::Color(A(ia), 255, 255, 255), 2.55f * s);
        px.SetStartCap(Gdiplus::LineCapRound);
        px.SetEndCap(Gdiplus::LineCapRound);
        g.DrawLine(&px, L.close_cx - xr, L.close_cy - xr, L.close_cx + xr, L.close_cy + xr);
        g.DrawLine(&px, L.close_cx + xr, L.close_cy - xr, L.close_cx - xr, L.close_cy + xr);
    }

    /* 2) ARRIBA IZQUIERDA: Siempre visible (PiP) y Pantalla completa flotantes */
    {
        float icx = L.win_x + L.win_w * 0.25f;
        float icy = L.win_y + L.win_h * 0.5f;
        draw_hover_circle(icx, icy, 20.0f * s, hover == URL_HUD_TOPMOST, pressed == URL_HUD_TOPMOST);

        float rw = 22.0f * s, rh = 16.0f * s;
        int ia = (is_top || hover == URL_HUD_TOPMOST || pressed == URL_HUD_TOPMOST) ? 255 : 215;

        Gdiplus::GraphicsPath outer_sh, outer;
        ios_hud_round_rect(outer_sh, icx - rw * 0.5f, icy - rh * 0.5f + sh_y, rw, rh, 3.0f * s);
        Gdiplus::Pen po_sh(col_sh, 2.0f * s);
        g.DrawPath(&po_sh, &outer_sh);

        ios_hud_round_rect(outer, icx - rw * 0.5f, icy - rh * 0.5f, rw, rh, 3.0f * s);
        Gdiplus::Pen po(Gdiplus::Color(A(ia), 255, 255, 255), 1.9f * s);
        g.DrawPath(&po, &outer);

        Gdiplus::GraphicsPath inner;
        ios_hud_round_rect(inner, icx - 1.0f * s, icy - 0.5f * s, 12.2f * s, 9.2f * s, 2.2f * s);
        Gdiplus::SolidBrush bi(Gdiplus::Color(A(ia), 255, 255, 255));
        g.FillPath(&bi, &inner);

        if (is_top) {
            Gdiplus::SolidBrush bdot(Gdiplus::Color(A(235), 255, 255, 255));
            float dr = 2.2f * s;
            g.FillEllipse(&bdot, icx - dr, icy + rh * 0.5f + 4.5f * s - dr, dr * 2.0f, dr * 2.0f);
        }
    }
    {
        float icx = L.win_x + L.win_w * 0.75f;
        float icy = L.win_y + L.win_h * 0.5f;
        draw_hover_circle(icx, icy, 20.0f * s, hover == URL_HUD_FULLSCREEN, pressed == URL_HUD_FULLSCREEN);

        float r = 8.6f * s, arm = 5.4f * s;
        int ia = (hover == URL_HUD_FULLSCREEN || pressed == URL_HUD_FULLSCREEN) ? 255 : 232;
        auto draw_fs_corners = [&](Gdiplus::Pen &pen, float dy) {
            if (!is_fs) {
                g.DrawLine(&pen, icx - r, icy - r + dy, icx - r + arm, icy - r + dy);
                g.DrawLine(&pen, icx - r, icy - r + dy, icx - r, icy - r + arm + dy);
                g.DrawLine(&pen, icx + r, icy - r + dy, icx + r - arm, icy - r + dy);
                g.DrawLine(&pen, icx + r, icy - r + dy, icx + r, icy - r + arm + dy);
                g.DrawLine(&pen, icx - r, icy + r + dy, icx - r + arm, icy + r + dy);
                g.DrawLine(&pen, icx - r, icy + r + dy, icx - r, icy + r - arm + dy);
                g.DrawLine(&pen, icx + r, icy + r + dy, icx + r - arm, icy + r + dy);
                g.DrawLine(&pen, icx + r, icy + r + dy, icx + r, icy + r - arm + dy);
            } else {
                float m2 = 3.0f * s;
                g.DrawLine(&pen, icx - m2, icy - m2 + dy, icx - m2 - arm, icy - m2 + dy);
                g.DrawLine(&pen, icx - m2, icy - m2 + dy, icx - m2, icy - m2 - arm + dy);
                g.DrawLine(&pen, icx + m2, icy - m2 + dy, icx + m2 + arm, icy - m2 + dy);
                g.DrawLine(&pen, icx + m2, icy - m2 + dy, icx + m2, icy - m2 - arm + dy);
                g.DrawLine(&pen, icx - m2, icy + m2 + dy, icx - m2 - arm, icy + m2 + dy);
                g.DrawLine(&pen, icx - m2, icy + m2 + dy, icx - m2, icy + m2 + arm + dy);
                g.DrawLine(&pen, icx + m2, icy + m2 + dy, icx + m2 + arm, icy + m2 + dy);
                g.DrawLine(&pen, icx + m2, icy + m2 + dy, icx + m2, icy + m2 + arm + dy);
            }
        };
        Gdiplus::Pen pf_sh(col_sh, 2.3f * s);
        pf_sh.SetStartCap(Gdiplus::LineCapRound);
        pf_sh.SetEndCap(Gdiplus::LineCapRound);
        draw_fs_corners(pf_sh, sh_y);

        Gdiplus::Pen pf(Gdiplus::Color(A(ia), 255, 255, 255), 2.15f * s);
        pf.SetStartCap(Gdiplus::LineCapRound);
        pf.SetEndCap(Gdiplus::LineCapRound);
        draw_fs_corners(pf, 0.0f);
    }

    /* 3) ARRIBA DERECHA: Barra de volumen + parlante flotantes (sin capsula ni borde) */
    draw_hover_circle(L.mute_cx, L.mute_cy, L.mute_r, hover == URL_HUD_MUTE, pressed == URL_HUD_MUTE);
    {
        float vol = (vol_vis < 0.0f) ? 0.0f : (vol_vis > 1.0f ? 1.0f : vol_vis);
        float vh_bar = (6.0f + (10.5f - 6.0f) * vol_exp) * s;
        float vy_bar = L.vol_cy - vh_bar * 0.5f;

        Gdiplus::GraphicsPath trk_sh;
        ios_hud_round_rect(trk_sh, L.vol_bx, vy_bar + 1.2f * s, L.vol_bw, vh_bar, vh_bar * 0.5f);
        Gdiplus::SolidBrush br_tsh(Gdiplus::Color(A(62), 0, 0, 0));
        g.FillPath(&br_tsh, &trk_sh);

        Gdiplus::GraphicsPath trk;
        ios_hud_round_rect(trk, L.vol_bx, vy_bar, L.vol_bw, vh_bar, vh_bar * 0.5f);
        Gdiplus::SolidBrush br_trk(Gdiplus::Color(A((int)lround(74.0f + 24.0f * vol_exp)), 255, 255, 255));
        g.FillPath(&br_trk, &trk);

        float fw = L.vol_bw * vol;
        if (fw > 0.8f) {
            if (fw < vh_bar) fw = vh_bar;
            Gdiplus::GraphicsPath fl;
            ios_hud_round_rect(fl, L.vol_bx, vy_bar, fw, vh_bar, vh_bar * 0.5f);
            Gdiplus::SolidBrush br_vf(Gdiplus::Color(A((int)lround(234.0f + 21.0f * vol_exp)), 255, 255, 255));
            g.FillPath(&br_vf, &fl);
        }

        int spk_a = (int)lround(220.0f + 35.0f * vol_exp);
        float sx = L.mute_cx - 3.5f * s;
        float sy = L.mute_cy;
        Gdiplus::PointF spk_sh[6] = {
            Gdiplus::PointF(sx - 9.0f * s, sy - 4.0f * s + sh_y),
            Gdiplus::PointF(sx - 4.5f * s, sy - 4.0f * s + sh_y),
            Gdiplus::PointF(sx + 1.5f * s, sy - 9.0f * s + sh_y),
            Gdiplus::PointF(sx + 1.5f * s, sy + 9.0f * s + sh_y),
            Gdiplus::PointF(sx - 4.5f * s, sy + 4.0f * s + sh_y),
            Gdiplus::PointF(sx - 9.0f * s, sy + 4.0f * s + sh_y)
        };
        Gdiplus::SolidBrush br_spk_sh(col_sh);
        g.FillPolygon(&br_spk_sh, spk_sh, 6);

        Gdiplus::SolidBrush br_spk(Gdiplus::Color(A(spk_a), 255, 255, 255));
        Gdiplus::PointF spk[6] = {
            Gdiplus::PointF(sx - 9.0f * s, sy - 4.0f * s),
            Gdiplus::PointF(sx - 4.5f * s, sy - 4.0f * s),
            Gdiplus::PointF(sx + 1.5f * s, sy - 9.0f * s),
            Gdiplus::PointF(sx + 1.5f * s, sy + 9.0f * s),
            Gdiplus::PointF(sx - 4.5f * s, sy + 4.0f * s),
            Gdiplus::PointF(sx - 9.0f * s, sy + 4.0f * s)
        };
        g.FillPolygon(&br_spk, spk, 6);

        if (vol <= 0.01f) {
            Gdiplus::Pen pm(Gdiplus::Color(A(spk_a), 255, 255, 255), 2.1f * s);
            pm.SetStartCap(Gdiplus::LineCapRound);
            pm.SetEndCap(Gdiplus::LineCapRound);
            g.DrawLine(&pm, sx + 5.0f * s, sy - 4.5f * s, sx + 12.5f * s, sy + 4.5f * s);
            g.DrawLine(&pm, sx + 12.5f * s, sy - 4.5f * s, sx + 5.0f * s, sy + 4.5f * s);
        } else {
            Gdiplus::Pen pw1(Gdiplus::Color(A(spk_a), 255, 255, 255), 1.9f * s);
            pw1.SetStartCap(Gdiplus::LineCapRound);
            pw1.SetEndCap(Gdiplus::LineCapRound);
            g.DrawArc(&pw1, sx - 2.0f * s, sy - 6.0f * s, 12.0f * s, 12.0f * s, -45.0f, 90.0f);
            if (vol > 0.35f) {
                int w2_a = (int)lround((vol > 0.65f ? 0.92f : 0.56f) * (float)spk_a);
                Gdiplus::Pen pw2(Gdiplus::Color(A(w2_a), 255, 255, 255), 1.9f * s);
                pw2.SetStartCap(Gdiplus::LineCapRound);
                pw2.SetEndCap(Gdiplus::LineCapRound);
                g.DrawArc(&pw2, sx - 5.5f * s, sy - 9.5f * s, 19.0f * s, 19.0f * s, -45.0f, 90.0f);
            }
        }
    }

    /* 4) CENTRO: Flechas circulares iOS 10s + Play/Pause flotantes sin borde */
    Gdiplus::FontFamily ff(L"Segoe UI");
    Gdiplus::Font f_num(&ff, 15.5f * s, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
    Gdiplus::Font f_time(&ff, 14.5f * s, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);

    Gdiplus::StringFormat sf_c, sf_l, sf_r;
    sf_c.SetAlignment(Gdiplus::StringAlignmentCenter);
    sf_c.SetLineAlignment(Gdiplus::StringAlignmentCenter);
    sf_l.SetAlignment(Gdiplus::StringAlignmentNear);
    sf_l.SetLineAlignment(Gdiplus::StringAlignmentNear);
    sf_r.SetAlignment(Gdiplus::StringAlignmentFar);
    sf_r.SetLineAlignment(Gdiplus::StringAlignmentNear);

    auto draw_ios_skip10 = [&](float cx, float cy, float r_btn, int forward, int is_hov, int is_prs) {
        draw_hover_circle(cx, cy, r_btn, is_hov, is_prs);
        int base_a = (dur > 0.5) ? ((is_hov || is_prs) ? 255 : 238) : 115;
        Gdiplus::Color col(A(base_a), 255, 255, 255);
        float ar = 18.5f * s;
        float ay = cy + 1.5f * s;
        float tip_y = ay - ar;

        /* Sombra sutil */
        Gdiplus::Pen pen_sh(col_sh, 3.0f * s);
        pen_sh.SetStartCap(Gdiplus::LineCapRound);
        pen_sh.SetEndCap(Gdiplus::LineCapRound);
        Gdiplus::GraphicsPath arc_sh;
        if (forward) arc_sh.AddArc(cx - ar, ay - ar + sh_y, ar * 2.0f, ar * 2.0f, -90.0f, -295.0f);
        else         arc_sh.AddArc(cx - ar, ay - ar + sh_y, ar * 2.0f, ar * 2.0f, -90.0f, 295.0f);
        g.DrawPath(&pen_sh, &arc_sh);

        Gdiplus::Pen pen_arc(col, 2.85f * s);
        pen_arc.SetStartCap(Gdiplus::LineCapRound);
        pen_arc.SetEndCap(Gdiplus::LineCapRound);
        Gdiplus::GraphicsPath arc_p;
        if (forward) arc_p.AddArc(cx - ar, ay - ar, ar * 2.0f, ar * 2.0f, -90.0f, -295.0f);
        else         arc_p.AddArc(cx - ar, ay - ar, ar * 2.0f, ar * 2.0f, -90.0f, 295.0f);
        g.DrawPath(&pen_arc, &arc_p);

        Gdiplus::SolidBrush br_arr(col);
        if (forward) {
            Gdiplus::PointF tip[3] = {
                Gdiplus::PointF(cx + 6.8f * s, tip_y),
                Gdiplus::PointF(cx - 2.2f * s, tip_y - 5.4f * s),
                Gdiplus::PointF(cx - 2.2f * s, tip_y + 5.4f * s)
            };
            g.FillPolygon(&br_arr, tip, 3);
        } else {
            Gdiplus::PointF tip[3] = {
                Gdiplus::PointF(cx - 6.8f * s, tip_y),
                Gdiplus::PointF(cx + 2.2f * s, tip_y - 5.4f * s),
                Gdiplus::PointF(cx + 2.2f * s, tip_y + 5.4f * s)
            };
            g.FillPolygon(&br_arr, tip, 3);
        }

        Gdiplus::SolidBrush br_num_sh(col_sh);
        g.DrawString(L"10", -1, &f_num,
                     Gdiplus::RectF(cx - ar, ay - ar + 0.5f * s + sh_y, ar * 2.0f, ar * 2.0f),
                     &sf_c, &br_num_sh);
        Gdiplus::SolidBrush br_num(col);
        g.DrawString(L"10", -1, &f_num,
                     Gdiplus::RectF(cx - ar, ay - ar + 0.5f * s, ar * 2.0f, ar * 2.0f),
                     &sf_c, &br_num);
    };

    draw_ios_skip10(L.rew_cx, L.rew_cy, L.skip_r, 0, hover == URL_HUD_REW10, pressed == URL_HUD_REW10);
    draw_ios_skip10(L.fwd_cx, L.fwd_cy, L.skip_r, 1, hover == URL_HUD_FWD10, pressed == URL_HUD_FWD10);

    draw_hover_circle(L.play_cx, L.play_cy, L.play_r, hover == URL_HUD_PLAYPAUSE, pressed == URL_HUD_PLAYPAUSE);
    if (pp_flash > 0.01f) {
        float fl_e = pp_flash * pp_flash;
        float fr = L.play_r * (0.90f + 0.14f * (1.0f - pp_flash));
        Gdiplus::SolidBrush br_fl(Gdiplus::Color(A((int)lround(72.0f * fl_e)), 255, 255, 255));
        g.FillEllipse(&br_fl, L.play_cx - fr, L.play_cy - fr, fr * 2.0f, fr * 2.0f);
    }
    /* Capa 1: Icono Play (escala + opacidad con resorte iOS) */
    {
        float sc_play = 1.0f - pp_val;
        float op_play = (sc_play < 0.0f) ? 0.0f : (sc_play > 1.0f ? 1.0f : sc_play);
        if (sc_play > 0.02f && op_play > 0.02f) {
            Gdiplus::GraphicsState gs = g.Save();
            g.TranslateTransform(L.play_cx, L.play_cy);
            g.ScaleTransform(sc_play, sc_play);
            Gdiplus::SolidBrush bp_sh(Gdiplus::Color(A((int)lround(96.0f * op_play)), 0, 0, 0));
            Gdiplus::PointF tri_sh[3] = {
                Gdiplus::PointF(-13.5f * s, -22.0f * s + sh_y),
                Gdiplus::PointF( 24.0f * s,   0.0f + sh_y),
                Gdiplus::PointF(-13.5f * s,  22.0f * s + sh_y)
            };
            g.FillPolygon(&bp_sh, tri_sh, 3);
            Gdiplus::SolidBrush bp(Gdiplus::Color(A((int)lround(252.0f * op_play)), 255, 255, 255));
            Gdiplus::PointF tri[3] = {
                Gdiplus::PointF(-13.5f * s, -22.0f * s),
                Gdiplus::PointF( 24.0f * s,   0.0f),
                Gdiplus::PointF(-13.5f * s,  22.0f * s)
            };
            g.FillPolygon(&bp, tri, 3);
            g.Restore(gs);
        }
    }
    /* Capa 2: Icono Pausa (escala + opacidad con resorte iOS) */
    {
        float sc_pause = pp_val;
        float op_pause = (sc_pause < 0.0f) ? 0.0f : (sc_pause > 1.0f ? 1.0f : sc_pause);
        if (sc_pause > 0.02f && op_pause > 0.02f) {
            Gdiplus::GraphicsState gs = g.Save();
            g.TranslateTransform(L.play_cx, L.play_cy);
            g.ScaleTransform(sc_pause, sc_pause);
            Gdiplus::SolidBrush bp_sh(Gdiplus::Color(A((int)lround(96.0f * op_pause)), 0, 0, 0));
            Gdiplus::GraphicsPath p1s, p2s;
            ios_hud_round_rect(p1s, -17.0f * s, -21.0f * s + sh_y, 12.0f * s, 42.0f * s, 4.0f * s);
            ios_hud_round_rect(p2s,   5.0f * s, -21.0f * s + sh_y, 12.0f * s, 42.0f * s, 4.0f * s);
            g.FillPath(&bp_sh, &p1s);
            g.FillPath(&bp_sh, &p2s);

            Gdiplus::SolidBrush bp(Gdiplus::Color(A((int)lround(252.0f * op_pause)), 255, 255, 255));
            Gdiplus::GraphicsPath p1, p2;
            ios_hud_round_rect(p1, -17.0f * s, -21.0f * s, 12.0f * s, 42.0f * s, 4.0f * s);
            ios_hud_round_rect(p2,   5.0f * s, -21.0f * s, 12.0f * s, 42.0f * s, 4.0f * s);
            g.FillPath(&bp, &p1);
            g.FillPath(&bp, &p2);
            g.Restore(gs);
        }
    }

    /* 5) ABAJO: Barra de progreso flotante a todo lo ancho + tiempos debajo (sin capsula ni titulo) */
    {
        float bh = (6.0f + (11.5f - 6.0f) * prog_exp) * s;
        float by = L.bar_cy - bh * 0.5f;

        Gdiplus::GraphicsPath bsh;
        ios_hud_round_rect(bsh, L.bar_x, by + 1.3f * s, L.bar_w, bh, bh * 0.5f);
        Gdiplus::SolidBrush br_bsh(Gdiplus::Color(A(72), 0, 0, 0));
        g.FillPath(&br_bsh, &bsh);

        Gdiplus::GraphicsPath btrk;
        ios_hud_round_rect(btrk, L.bar_x, by, L.bar_w, bh, bh * 0.5f);
        Gdiplus::SolidBrush br_btrk(Gdiplus::Color(A((int)lround(74.0f + 28.0f * prog_exp)), 255, 255, 255));
        g.FillPath(&br_btrk, &btrk);

        float pf_val = (prog_vis < 0.0f) ? 0.0f : (prog_vis > 1.0f ? 1.0f : prog_vis);
        float pfw = L.bar_w * pf_val;
        if (pfw > 0.8f) {
            if (pfw < bh) pfw = bh;
            Gdiplus::GraphicsPath bfl;
            ios_hud_round_rect(bfl, L.bar_x, by, pfw, bh, bh * 0.5f);
            Gdiplus::SolidBrush br_bfl(Gdiplus::Color(A((int)lround(236.0f + 19.0f * prog_exp)), 255, 255, 255));
            g.FillPath(&br_bfl, &bfl);
        }

        wchar_t t_left[32], t_right[32];
        ios_hud_fmt_time(pos, 0, t_left, 32);
        if (dur > 0.5) {
            double rem = dur - pos;
            if (rem < 0.0) rem = 0.0;
            ios_hud_fmt_time(rem, 1, t_right, 32);
        } else {
            wcscpy(t_right, L"--:--");
        }

        float ty = L.bar_cy + 10.5f * s;
        float th = 22.0f * s;
        Gdiplus::SolidBrush br_tsh(col_sh);
        Gdiplus::SolidBrush br_time(Gdiplus::Color(A((int)lround(192.0f + 58.0f * prog_exp)), 245, 245, 248));

        g.DrawString(t_left, -1, &f_time,
                     Gdiplus::RectF(L.bar_x, ty + 1.1f * s, 96.0f * s, th),
                     &sf_l, &br_tsh);
        g.DrawString(t_left, -1, &f_time,
                     Gdiplus::RectF(L.bar_x, ty, 96.0f * s, th),
                     &sf_l, &br_time);

        g.DrawString(t_right, -1, &f_time,
                     Gdiplus::RectF(L.bar_x + L.bar_w - 96.0f * s, ty + 1.1f * s, 96.0f * s, th),
                     &sf_r, &br_tsh);
        g.DrawString(t_right, -1, &f_time,
                     Gdiplus::RectF(L.bar_x + L.bar_w - 96.0f * s, ty, 96.0f * s, th),
                     &sf_r, &br_time);
    }

    /* 6) SUBTITULOS WebVTT (se dibujan incluso con el HUD oculto; tecla S para alternar) */
    if (!active_sub.empty()) {
        Gdiplus::Font f_sub(&ff, 26.0f * s, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
        Gdiplus::StringFormat sf_sub;
        sf_sub.SetAlignment(Gdiplus::StringAlignmentCenter);
        sf_sub.SetLineAlignment(Gdiplus::StringAlignmentFar);
        float max_w = (float)w * 0.84f;
        Gdiplus::RectF layout_rc(((float)w - max_w) * 0.5f, 0.0f, max_w, (float)h * 0.5f);
        Gdiplus::RectF box;
        g.MeasureString(active_sub.c_str(), -1, &f_sub, layout_rc, &sf_sub, &box);
        float pad_x = 16.0f * s, pad_y = 8.0f * s;
        float bw = box.Width + pad_x * 2.0f;
        float bh = box.Height + pad_y * 2.0f;
        float bx = ((float)w - bw) * 0.5f;
        float base_bottom = (a > 0.05f) ? (L.bar_cy - 22.0f * s) : ((float)h - 32.0f * s);
        float by = base_bottom - bh;
        if (by < 16.0f * s) by = 16.0f * s;

        Gdiplus::GraphicsPath sp;
        ios_hud_round_rect(sp, bx, by, bw, bh, 9.0f * s);
        Gdiplus::SolidBrush br_sbg(Gdiplus::Color(176, 8, 8, 12));
        g.FillPath(&br_sbg, &sp);

        Gdiplus::RectF trc(bx + pad_x, by + pad_y, box.Width + 2.0f, box.Height + 2.0f);
        Gdiplus::SolidBrush br_ssh(Gdiplus::Color(180, 0, 0, 0));
        Gdiplus::SolidBrush br_stx(Gdiplus::Color(250, 255, 255, 255));
        g.DrawString(active_sub.c_str(), -1, &f_sub,
                     Gdiplus::RectF(trc.X, trc.Y + 1.5f * s, trc.Width, trc.Height), &sf_sub, &br_ssh);
        g.DrawString(active_sub.c_str(), -1, &f_sub, trc, &sf_sub, &br_stx);
    }

    return (a > 0.005f) ? a : (!active_sub.empty() ? 0.015f : 0.0f);
}
extern "C" void url_player_destroy(void) {
    up_stop_thread_only();
    if (g_up.lock_ready) {
        DeleteCriticalSection(&g_up.lock);
        g_up.lock_ready = 0;
    }
    avformat_network_deinit();
}