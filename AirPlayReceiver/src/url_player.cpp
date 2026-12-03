#define _WIN32_WINNT 0x0600
#include <winsock2.h>
#include <windows.h>
#include <objidl.h>
#include <gdiplus.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <string>
#include <algorithm>
#include <deque>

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

struct UrlPlayerState {
    CRITICAL_SECTION lock;
    int lock_ready;
    HANDLE thread;
    volatile LONG active;
    volatile LONG stop_req;
    volatile LONG generation;

    std::string url;
    double start_pos;
    double duration;
    double position;
    int ready;
    int finished;
    int paused;
    int seek_pending;
    double seek_target;
    UrlPlayerEosCb on_eos;

    /* Estado del overlay HUD */
    float hud_alpha;
    ULONGLONG hud_wake_until_ms;
    int hud_hover;
    int hud_pressed;
    int hud_dragging;
    int hud_vol_dragging;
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
        return -1;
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

    if (!a_frame) {
        InterlockedExchange(&s->a_done, 1);
        return 0;
    }

    while (!g_up.stop_req && g_up.generation == s->my_gen) {
        if (s->wait_first_video) {
            if ((up_qpc_sec() - s->wait_video_since) > 3.5) {
                InterlockedExchange(&s->wait_first_video, 0);
            } else {
                Sleep(5);
                continue;
            }
        }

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
        if (pop_r < 0) break;
        if (pop_r == 0) {
            Sleep(4);
            continue;
        }

        if (pkt_serial != local_serial) {
            avcodec_flush_buffers(s->a_ctx);
            audio_flush_buffer();
            EnterCriticalSection(&s->clk_lock);
            s->has_audio_clock = 0;
            LeaveCriticalSection(&s->clk_lock);
            local_serial = pkt_serial;
        }

        int sret = avcodec_send_packet(s->a_ctx, pkt);
        av_packet_free(&pkt);
        if (sret != 0) continue;

        while (!g_up.stop_req && g_up.generation == s->my_gen) {
            int ar = avcodec_receive_frame(s->a_ctx, a_frame);
            if (ar != 0) break;

            while (!g_up.stop_req && g_up.generation == s->my_gen && audio_get_buffered_ms() > 280) {
                int brk = 0;
                EnterCriticalSection(&g_up.lock);
                brk = g_up.paused;
                LeaveCriticalSection(&g_up.lock);
                if (brk || s->aq.serial != local_serial) break;
                Sleep(5);
            }
            if (g_up.stop_req || g_up.generation != s->my_gen || s->aq.serial != local_serial) {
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
                    if (got > 0) {
                        audio_push_raw_pcm(pcm_buf, got * 4);

                        double pos_audio_only = -1.0;
                        EnterCriticalSection(&s->clk_lock);
                        if (a_frame->best_effort_timestamp != AV_NOPTS_VALUE) {
                            double raw_a = (double)a_frame->best_effort_timestamp / (double)AV_TIME_BASE;
                            if (!s->base_start_set) {
                                s->base_start_sec = (s->init_start < 1.0 && raw_a > 5.0) ? raw_a : 0.0;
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
    int wait_video_keyframe = (s->is_local_proxy && s->init_start > 0.5) ? 1 : 0;
    int skipped_nonkey = 0;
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
        if (pop_r < 0) break;
        if (pop_r == 0) {
            Sleep(4);
            continue;
        }

        if (pkt_serial != local_serial) {
            avcodec_flush_buffers(s->v_ctx);
            clock_synced = 0;
            dropped_streak = 0;
            wait_video_keyframe = s->is_local_proxy ? 1 : 0;
            skipped_nonkey = 0;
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

            if (s->wait_first_video) {
                InterlockedExchange(&s->wait_first_video, 0);
                clock_synced = 0;
                dropped_streak = 0;
            }

            double rel_pts = last_rel_pts;
            if (v_frame->best_effort_timestamp != AV_NOPTS_VALUE) {
                double raw_v = (double)v_frame->best_effort_timestamp / (double)AV_TIME_BASE;
                EnterCriticalSection(&s->clk_lock);
                if (!s->base_start_set) {
                    s->base_start_sec = (s->init_start < 1.0 && raw_v > 5.0) ? raw_v : 0.0;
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

                if (has_a) {
                    double aud_clk = a_end - (double)audio_get_buffered_ms() / 1000.0;
                    double diff = aud_clk - wall_clk;
                    if (fabs(aud_clk - rel_pts) < 8.0) {
                        if (fabs(diff) >= 0.45) {
                            clock_base_pts = aud_clk;
                            clock_base_wall = now_s;
                            wall_clk = aud_clk;
                        } else if (fabs(diff) > 0.015) {
                            clock_base_pts += diff * 0.15;
                            wall_clk = clock_base_pts + (now_s - clock_base_wall);
                        }
                    }
                }

                double delay = rel_pts - wall_clk;
                if (delay > 1.5 || delay < -1.5) {
                    clock_base_pts = rel_pts;
                    clock_base_wall = now_s;
                    delay = 0.0;
                    dropped_streak = 0;
                }
                if (delay > 0.004) {
                    dropped_streak = 0;
                    double target_wall = now_s + delay;
                    while (!g_up.stop_req && g_up.generation == s->my_gen) {
                        double rem = target_wall - up_qpc_sec();
                        if (rem <= 0.002) break;
                        int brk = 0;
                        EnterCriticalSection(&g_up.lock);
                        brk = g_up.paused;
                        LeaveCriticalSection(&g_up.lock);
                        if (brk || s->vq.serial != local_serial) break;
                        Sleep(rem > 0.012 ? 8 : 2);
                    }
                } else if (delay < -0.35 && dropped_streak < 2) {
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
            if (w > 0 && h > 0) {
                AVPixelFormat src_fmt = (AVPixelFormat)v_frame->format;
                int src_range = (v_frame->color_range == AVCOL_RANGE_JPEG) ? 1 : 0;
                if (src_fmt == AV_PIX_FMT_YUVJ420P) { src_fmt = AV_PIX_FMT_YUV420P; src_range = 1; }
                else if (src_fmt == AV_PIX_FMT_YUVJ422P) { src_fmt = AV_PIX_FMT_YUV422P; src_range = 1; }
                else if (src_fmt == AV_PIX_FMT_YUVJ444P) { src_fmt = AV_PIX_FMT_YUV444P; src_range = 1; }
                int cs = (v_frame->colorspace == AVCOL_SPC_BT470BG || v_frame->colorspace == AVCOL_SPC_SMPTE170M)
                         ? SWS_CS_ITU601 : SWS_CS_ITU709;

                if (!sws || sws_w != w || sws_h != h || sws_fmt != (int)src_fmt || sws_range != src_range || sws_cs != cs) {
                    if (sws) sws_freeContext(sws);
                    sws = sws_getContext(w, h, src_fmt, w, h, AV_PIX_FMT_BGRA, SWS_BILINEAR, NULL, NULL, NULL);
                    if (sws) {
                        const int *inv_tbl = sws_getCoefficients(cs);
                        const int *dst_tbl = sws_getCoefficients(SWS_CS_ITU709);
                        sws_setColorspaceDetails(sws, inv_tbl, src_range, dst_tbl, 1, 0, 1 << 16, 1 << 16);
                        sws_w = w; sws_h = h; sws_fmt = (int)src_fmt; sws_range = src_range; sws_cs = cs;
                    }
                }
                if (sws) {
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
            g_up.position = rel_pts;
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

    AVFormatContext *fmt = avformat_alloc_context();
    AVCodecContext *v_ctx = NULL;
    AVCodecContext *a_ctx = NULL;
    AVPacket *pkt = av_packet_alloc();
    int eof_reached = 0;
    double t_open0 = 0.0;
    int did_early_seek = 0;
    double t_after_open = 0.0;

    if (!fmt || !pkt) goto cleanup;

    fmt->interrupt_callback.callback = up_interrupt_cb;
    fmt->interrupt_callback.opaque = (void *)(intptr_t)my_gen;

    t_open0 = up_qpc_sec();
    t_after_open = t_open0;
    {
        AVDictionary *opts = NULL;
        av_dict_set(&opts, "user_agent", "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", 0);
        av_dict_set(&opts, "rw_timeout", "10000000", 0);
        av_dict_set(&opts, "reconnect", "1", 0);
        av_dict_set(&opts, "reconnect_streamed", "1", 0);
        av_dict_set(&opts, "reconnect_delay_max", "2", 0);
        if (is_local_proxy) {
            av_dict_set(&opts, "http_persistent", "0", 0);
        } else {
            av_dict_set(&opts, "http_persistent", "1", 0);
        }
        av_dict_set(&opts, "extension_picky", "0", 0);
        av_dict_set(&opts, "allowed_extensions", "ALL", 0);
        av_dict_set(&opts, "allowed_segment_extensions", "ALL", 0);
        av_dict_set(&opts, "protocol_whitelist", "file,http,https,tcp,tls,crypto,data,hls", 0);

        fmt->probesize = is_local_proxy ? (384 * 1024) : (128 * 1024);
        fmt->max_analyze_duration = is_local_proxy ? 700000 : 300000;
        fmt->fps_probe_size = 2;

        int ret = avformat_open_input(&fmt, url_copy.c_str(), NULL, &opts);
        av_dict_free(&opts);
        if (ret < 0) {
            char errb[128] = {0};
            av_strerror(ret, errb, sizeof(errb));
            fprintf(stderr, "[URL-VIDEO] Error abriendo URL: %s\n", errb);
            fflush(stderr);
            goto cleanup;
        }
    }

    /* Seek inicial siempre tras find_stream_info para respetar start_time real */
    t_after_open = up_qpc_sec();
    if (avformat_find_stream_info(fmt, NULL) < 0) {
        fprintf(stderr, "[URL-VIDEO] No se pudo leer la informacion del stream.\n");
        fflush(stderr);
        goto cleanup;
    }

    {
        int v_idx = -1;
        int best_v_score = -1;
        for (unsigned i = 0; i < fmt->nb_streams; i++) {
            AVCodecParameters *cp = fmt->streams[i]->codecpar;
            if (cp->codec_type != AVMEDIA_TYPE_VIDEO) continue;
            if (!avcodec_find_decoder(cp->codec_id)) continue;
            int w = cp->width, h = cp->height;
            int score = (h > 0 && h <= 1080) ? (w * h) : (h > 1080 ? (1920 * 1080 - h) : 1);
            if (score > best_v_score) {
                best_v_score = score;
                v_idx = (int)i;
            }
        }
        if (v_idx < 0) v_idx = av_find_best_stream(fmt, AVMEDIA_TYPE_VIDEO, -1, -1, NULL, 0);

        int a_idx = -1;
        int64_t best_a_br = -1;
        for (unsigned i = 0; i < fmt->nb_streams; i++) {
            AVCodecParameters *cp = fmt->streams[i]->codecpar;
            if (cp->codec_type != AVMEDIA_TYPE_AUDIO) continue;
            if (!avcodec_find_decoder(cp->codec_id)) continue;
            int64_t br = cp->bit_rate;
            if (br <= 0) {
                AVDictionaryEntry *e = av_dict_get(fmt->streams[i]->metadata, "variant_bitrate", NULL, 0);
                if (e && e->value) br = strtoll(e->value, NULL, 10);
            }
            if (fmt->streams[i]->disposition & AV_DISPOSITION_DEFAULT) br += 1000000000LL;
            if (br > best_a_br) {
                best_a_br = br;
                a_idx = (int)i;
            }
        }
        if (a_idx < 0) a_idx = av_find_best_stream(fmt, AVMEDIA_TYPE_AUDIO, -1, -1, NULL, 0);

        for (unsigned i = 0; i < fmt->nb_streams; i++) {
            if ((int)i != v_idx && (int)i != a_idx) {
                fmt->streams[i]->discard = AVDISCARD_ALL;
            }
        }

        if (v_idx >= 0) {
            const AVCodec *vc = avcodec_find_decoder(fmt->streams[v_idx]->codecpar->codec_id);
            if (vc) {
                v_ctx = avcodec_alloc_context3(vc);
                if (v_ctx) {
                    avcodec_parameters_to_context(v_ctx, fmt->streams[v_idx]->codecpar);
                    v_ctx->thread_count = 4;
                    v_ctx->pkt_timebase = AVRational{ 1, AV_TIME_BASE };
                    if (avcodec_open2(v_ctx, vc, NULL) < 0) {
                        avcodec_free_context(&v_ctx);
                    }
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
                    if (avcodec_open2(a_ctx, ac, NULL) < 0) {
                        avcodec_free_context(&a_ctx);
                    }
                }
            }
        }

        if (!v_ctx && !a_ctx) {
            fprintf(stderr, "[URL-VIDEO] El stream no tiene video ni audio decodificable.\n");
            fflush(stderr);
            goto cleanup;
        }

        double dur_sec = 0.0;
        if (fmt->duration != AV_NOPTS_VALUE && fmt->duration > 0) {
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
        if (fmt->start_time != AV_NOPTS_VALUE) {
            sess.base_start_sec = (double)fmt->start_time / (double)AV_TIME_BASE;
            sess.base_start_set = 1;
        }
        sess.wait_first_video = (v_ctx != NULL) ? 1 : 0;
        sess.wait_video_since = up_qpc_sec();
        sess.v_done = (v_ctx == NULL) ? 1 : 0;
        sess.a_done = (a_ctx == NULL) ? 1 : 0;

        up_pq_init(&sess.vq);
        up_pq_init(&sess.aq);
        InitializeCriticalSection(&sess.clk_lock);

        if (!did_early_seek && init_start > 0.5 && dur_sec > 1.0) {
            double clamped = init_start;
            if (clamped > dur_sec - 1.0) clamped = dur_sec - 1.0;
            if (clamped < 0.0) clamped = 0.0;
            int64_t ts = (int64_t)((sess.base_start_sec + clamped) * (double)AV_TIME_BASE);
            av_seek_frame(fmt, -1, ts, AVSEEK_FLAG_BACKWARD);
        }

        EnterCriticalSection(&g_up.lock);
        g_up.duration = dur_sec;
        g_up.position = (init_start > 0.0) ? init_start : 0.0;
        g_up.ready = 1;
        g_up.finished = 0;
        g_up.hud_wake_until_ms = GetTickCount64() + 3000;
        LeaveCriticalSection(&g_up.lock);

        audio_flush_buffer();
        video_on_url_started();
        printf("[URL-VIDEO] Listo (duracion=%.1fs, video=%d, audio=%d, carga=%.2fs [open=%.2fs])\n", dur_sec, v_idx, a_idx, up_qpc_sec() - t_open0, t_after_open - t_open0);
        fflush(stdout);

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
                if (dur_sec > 0.5) {
                    if (seek_to < 0.0) seek_to = 0.0;
                    if (seek_to > dur_sec - 0.5) seek_to = dur_sec - 0.5;
                } else if (seek_to < 0.0) {
                    seek_to = 0.0;
                }
                int64_t ts = (int64_t)((sess.base_start_sec + seek_to) * (double)AV_TIME_BASE);
                if (av_seek_frame(fmt, -1, ts, AVSEEK_FLAG_BACKWARD) >= 0) {
                    up_pq_clear(&sess.vq);
                    up_pq_clear(&sess.aq);
                    up_pq_set_eof(&sess.vq, 0);
                    up_pq_set_eof(&sess.aq, 0);
                    audio_flush_buffer();
                    EnterCriticalSection(&sess.clk_lock);
                    sess.has_audio_clock = 0;
                    LeaveCriticalSection(&sess.clk_lock);
                    InterlockedExchange(&sess.need_pause_frame, is_paused ? 1 : 0);
                    if (v_ctx) {
                        sess.wait_video_since = up_qpc_sec();
                        InterlockedExchange(&sess.wait_first_video, 1);
                    }
                    EnterCriticalSection(&g_up.lock);
                    g_up.position = seek_to;
                    LeaveCriticalSection(&g_up.lock);
                    printf("[URL-VIDEO] Seek -> %.1fs\n", seek_to);
                    fflush(stdout);
                }
            }

            /* Pre-lectura en RAM (~4-6s) absorbe latencia TLS y desfases de MPEG-TS */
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
                    while (!g_up.stop_req && g_up.generation == my_gen && (!sess.v_done || !sess.a_done)) {
                        int sp = 0;
                        EnterCriticalSection(&g_up.lock);
                        sp = g_up.seek_pending;
                        LeaveCriticalSection(&g_up.lock);
                        if (sp) break;
                        Sleep(20);
                    }
                    if (!sess.v_done || !sess.a_done) {
                        /* Interrumpido por seek o stop */
                        if (g_up.stop_req || g_up.generation != my_gen) break;
                        continue;
                    }
                    while (!g_up.stop_req && g_up.generation == my_gen && audio_get_buffered_ms() > 40) {
                        Sleep(20);
                    }
                    eof_reached = 1;
                    break;
                }
                if (g_up.stop_req || g_up.generation != my_gen) break;
                Sleep(10);
                continue;
            }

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
    audio_flush_buffer();

    int notify_eos = 0;
    UrlPlayerEosCb cb = NULL;
    EnterCriticalSection(&g_up.lock);
    if (g_up.generation == my_gen) {
        g_up.finished = (!g_up.stop_req) ? 1 : 0;
        g_up.ready = 0;
        InterlockedExchange(&g_up.active, 0);
        if (eof_reached && !g_up.stop_req) {
            notify_eos = 1;
            cb = g_up.on_eos;
        }
    }
    LeaveCriticalSection(&g_up.lock);

    if (notify_eos) {
        printf("[URL-VIDEO] Reproduccion finalizada (EOS).\n");
        fflush(stdout);
        if (cb) cb();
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
    if (!g_up.lock_ready || !url || !url[0]) return;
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
    g_up.hud_alpha = 1.0f;
    g_up.hud_wake_until_ms = GetTickCount64() + 3000;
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
    g_up.seek_target = (pos_sec > 0.0f) ? (double)pos_sec : 0.0;
    g_up.seek_pending = 1;
    g_up.hud_wake_until_ms = GetTickCount64() + 2800;
    LeaveCriticalSection(&g_up.lock);
}

extern "C" void url_player_set_rate(float rate) {
    if (!g_up.lock_ready || !g_up.active) return;
    EnterCriticalSection(&g_up.lock);
    g_up.paused = (rate <= 0.01f) ? 1 : 0;
    g_up.hud_wake_until_ms = GetTickCount64() + 2800;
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
    g_up.hud_wake_until_ms = GetTickCount64() + 2800;
    LeaveCriticalSection(&g_up.lock);
    printf("[URL-VIDEO] Toggle pausa -> %s\n", now_p ? "Pausado" : "Reproduciendo");
    fflush(stdout);
}

extern "C" void url_player_seek_relative(double delta_sec) {
    if (!g_up.lock_ready || !g_up.active) return;
    EnterCriticalSection(&g_up.lock);
    if (g_up.duration > 0.5) {
        double base = g_up.seek_pending ? g_up.seek_target : g_up.position;
        double nxt = base + delta_sec;
        if (nxt < 0.0) nxt = 0.0;
        if (nxt > g_up.duration - 0.5) nxt = g_up.duration - 0.5;
        g_up.seek_target = nxt;
        g_up.seek_pending = 1;
        g_up.position = nxt;
        g_up.hud_wake_until_ms = GetTickCount64() + 2800;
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
    if (position) *position = g_up.position;
    if (rate) *rate = g_up.paused ? 0.0f : 1.0f;
    if (ready) *ready = (g_up.active && g_up.ready) ? 1 : 0;
    if (finished) *finished = g_up.finished ? 1 : 0;
    LeaveCriticalSection(&g_up.lock);
}

extern "C" void url_player_hud_wake(void) {
    if (!g_up.lock_ready) return;
    EnterCriticalSection(&g_up.lock);
    g_up.hud_wake_until_ms = GetTickCount64() + 2800;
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
    L->m = 26.0f * s;

    L->close_r  = 27.0f * s;
    L->close_cx = L->m + L->close_r;
    L->close_cy = L->m + L->close_r;

    L->win_h = 54.0f * s;
    L->win_w = 114.0f * s;
    L->win_x = L->close_cx + L->close_r + 14.0f * s;
    L->win_y = L->m;

    L->vol_h  = 54.0f * s;
    L->vol_w  = 226.0f * s;
    if (L->vol_w > w * 0.40f) L->vol_w = w * 0.40f;
    L->vol_x  = w - L->m - L->vol_w;
    L->vol_y  = L->m;
    L->vol_cy = L->vol_y + L->vol_h * 0.5f;
    L->vol_bx = L->vol_x + 22.0f * s;
    L->vol_bw = L->vol_w - 78.0f * s;
    if (L->vol_bw < 40.0f * s) L->vol_bw = 40.0f * s;
    L->mute_cx = L->vol_x + L->vol_w - 28.0f * s;
    L->mute_cy = L->vol_cy;
    L->mute_r  = 24.0f * s;

    L->play_cx = w * 0.5f;
    L->play_cy = h * 0.5f;
    L->play_r  = 46.0f * s;
    L->skip_r  = 35.0f * s;
    float gap  = 146.0f * s;
    if (gap > w * 0.28f) gap = w * 0.28f;
    L->rew_cx  = L->play_cx - gap;
    L->rew_cy  = L->play_cy;
    L->fwd_cx  = L->play_cx + gap;
    L->fwd_cy  = L->play_cy;

    L->bot_h  = 54.0f * s;
    L->bot_x  = L->m;
    L->bot_w  = w - 2.0f * L->m;
    L->bot_y  = h - L->m - L->bot_h;
    L->bar_cy = L->bot_y + L->bot_h * 0.5f;
    float tpad = 78.0f * s;
    L->bar_x  = L->bot_x + tpad;
    L->bar_w  = L->bot_w - 2.0f * tpad;
    if (L->bar_w < 80.0f) L->bar_w = 80.0f;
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
        uy >= L.bot_y && uy <= L.bot_y + L.bot_h) {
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
    if (g_up.hud_alpha > 0.005f || g_up.paused || g_up.hud_dragging || g_up.hud_vol_dragging ||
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

    g_up.hud_wake_until_ms = GetTickCount64() + 2800;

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
    if (!g_up.hud_dragging && !g_up.hud_vol_dragging) {
        g_up.hud_hover = URL_HUD_NONE;
        g_up.hud_pressed = URL_HUD_NONE;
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

    g_up.hud_wake_until_ms = GetTickCount64() + 3000;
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
    g_up.hud_wake_until_ms = GetTickCount64() + 2800;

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
    float target = (g_up.paused || g_up.hud_dragging || g_up.hud_vol_dragging ||
                    g_up.hud_hover != URL_HUD_NONE || now_ms < g_up.hud_wake_until_ms) ? 1.0f : 0.0f;
    float speed = (target > g_up.hud_alpha) ? 15.0f : 7.5f;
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
    LeaveCriticalSection(&g_up.lock);

    if (a <= 0.005f) return 0.0f;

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

    auto draw_glass_pill = [&](float x, float y, float pw, float ph, float rad, int is_hov, int is_prs) {
        Gdiplus::GraphicsPath sh;
        ios_hud_round_rect(sh, x, y + 2.0f * s, pw, ph, rad);
        Gdiplus::SolidBrush br_sh(Gdiplus::Color(A(42), 0, 0, 0));
        g.FillPath(&br_sh, &sh);

        Gdiplus::GraphicsPath gp;
        ios_hud_round_rect(gp, x, y, pw, ph, rad);

        int top_a = is_prs ? 140 : (is_hov ? 116 : 92);
        int mid_a = is_prs ? 132 : (is_hov ? 106 : 82);
        int bot_a = is_prs ? 156 : (is_hov ? 132 : 108);
        Gdiplus::LinearGradientBrush br_fill(
            Gdiplus::PointF(x, y - 1.0f),
            Gdiplus::PointF(x, y + ph + 1.0f),
            Gdiplus::Color(A(top_a), 86, 86, 94),
            Gdiplus::Color(A(bot_a), 24, 24, 30)
        );
        br_fill.SetWrapMode(Gdiplus::WrapModeTileFlipXY);
        Gdiplus::Color fill_cols[3] = {
            Gdiplus::Color(A(top_a), 94, 94, 102),
            Gdiplus::Color(A(mid_a), 42, 42, 48),
            Gdiplus::Color(A(bot_a), 24, 24, 30)
        };
        Gdiplus::REAL fill_pos[3] = { 0.0f, 0.48f, 1.0f };
        br_fill.SetInterpolationColors(fill_cols, fill_pos, 3);
        g.FillPath(&br_fill, &gp);

        Gdiplus::LinearGradientBrush br_rim(
            Gdiplus::PointF(x, y - 1.0f),
            Gdiplus::PointF(x, y + ph + 1.0f),
            Gdiplus::Color(A(is_hov ? 205 : 168), 255, 255, 255),
            Gdiplus::Color(A(is_hov ? 152 : 122), 255, 255, 255)
        );
        br_rim.SetWrapMode(Gdiplus::WrapModeTileFlipXY);
        Gdiplus::Color rim_cols[3] = {
            Gdiplus::Color(A(is_hov ? 205 : 168), 255, 255, 255),
            Gdiplus::Color(A(is_hov ? 78 : 56), 255, 255, 255),
            Gdiplus::Color(A(is_hov ? 156 : 122), 255, 255, 255)
        };
        Gdiplus::REAL rim_pos[3] = { 0.0f, 0.50f, 1.0f };
        br_rim.SetInterpolationColors(rim_cols, rim_pos, 3);
        Gdiplus::Pen pen_rim(&br_rim, 1.45f * s);
        g.DrawPath(&pen_rim, &gp);
    };

    auto draw_glass_circle = [&](float cx, float cy, float r, int is_hov, int is_prs) {
        draw_glass_pill(cx - r, cy - r, r * 2.0f, r * 2.0f, r, is_hov, is_prs);
    };

    Gdiplus::SolidBrush br_white(Gdiplus::Color(A(248), 255, 255, 255));
    Gdiplus::SolidBrush br_muted(Gdiplus::Color(A(222), 245, 245, 248));

    /* 1) ARRIBA IZQUIERDA: Circulo X */
    draw_glass_circle(L.close_cx, L.close_cy, L.close_r, hover == URL_HUD_CLOSE, pressed == URL_HUD_CLOSE);
    {
        float xr = 9.0f * s;
        Gdiplus::Pen px(Gdiplus::Color(A(245), 255, 255, 255), 2.5f * s);
        px.SetStartCap(Gdiplus::LineCapRound);
        px.SetEndCap(Gdiplus::LineCapRound);
        g.DrawLine(&px, L.close_cx - xr, L.close_cy - xr, L.close_cx + xr, L.close_cy + xr);
        g.DrawLine(&px, L.close_cx + xr, L.close_cy - xr, L.close_cx - xr, L.close_cy + xr);
    }

    /* 2) ARRIBA IZQUIERDA: Capsula ventana (Siempre visible | Pantalla completa) */
    draw_glass_pill(L.win_x, L.win_y, L.win_w, L.win_h, L.win_h * 0.5f,
                    hover == URL_HUD_TOPMOST || hover == URL_HUD_FULLSCREEN,
                    pressed == URL_HUD_TOPMOST || pressed == URL_HUD_FULLSCREEN);
    if (hover == URL_HUD_TOPMOST || pressed == URL_HUD_TOPMOST) {
        Gdiplus::GraphicsPath hp;
        ios_hud_round_rect(hp, L.win_x + 4.0f * s, L.win_y + 4.0f * s, L.win_w * 0.5f - 6.0f * s, L.win_h - 8.0f * s, (L.win_h - 8.0f * s) * 0.5f);
        Gdiplus::SolidBrush bh(Gdiplus::Color(A(pressed == URL_HUD_TOPMOST ? 68 : 38), 255, 255, 255));
        g.FillPath(&bh, &hp);
    }
    if (hover == URL_HUD_FULLSCREEN || pressed == URL_HUD_FULLSCREEN) {
        Gdiplus::GraphicsPath hp;
        ios_hud_round_rect(hp, L.win_x + L.win_w * 0.5f + 2.0f * s, L.win_y + 4.0f * s, L.win_w * 0.5f - 6.0f * s, L.win_h - 8.0f * s, (L.win_h - 8.0f * s) * 0.5f);
        Gdiplus::SolidBrush bh(Gdiplus::Color(A(pressed == URL_HUD_FULLSCREEN ? 68 : 38), 255, 255, 255));
        g.FillPath(&bh, &hp);
    }
    {
        float icx = L.win_x + L.win_w * 0.27f;
        float icy = L.win_y + L.win_h * 0.5f;
        float rw = 22.0f * s, rh = 16.0f * s;
        Gdiplus::GraphicsPath outer;
        ios_hud_round_rect(outer, icx - rw * 0.5f, icy - rh * 0.5f, rw, rh, 3.0f * s);
        Gdiplus::Pen po(Gdiplus::Color(A(is_top ? 255 : 220), 255, 255, 255), 1.9f * s);
        g.DrawPath(&po, &outer);

        Gdiplus::GraphicsPath inner;
        ios_hud_round_rect(inner, icx - 1.0f * s, icy - 0.5f * s, 12.5f * s, 9.5f * s, 2.2f * s);
        Gdiplus::SolidBrush bi(Gdiplus::Color(A(is_top ? 255 : 230), 255, 255, 255));
        g.FillPath(&bi, &inner);
    }
    {
        float icx = L.win_x + L.win_w * 0.73f;
        float icy = L.win_y + L.win_h * 0.5f;
        float r = 9.0f * s, arm = 5.5f * s;
        Gdiplus::Pen pf(Gdiplus::Color(A(245), 255, 255, 255), 2.1f * s);
        pf.SetStartCap(Gdiplus::LineCapRound);
        pf.SetEndCap(Gdiplus::LineCapRound);
        if (!is_fs) {
            g.DrawLine(&pf, icx - r, icy - r, icx - r + arm, icy - r);
            g.DrawLine(&pf, icx - r, icy - r, icx - r, icy - r + arm);
            g.DrawLine(&pf, icx + r, icy - r, icx + r - arm, icy - r);
            g.DrawLine(&pf, icx + r, icy - r, icx + r, icy - r + arm);
            g.DrawLine(&pf, icx - r, icy + r, icx - r + arm, icy + r);
            g.DrawLine(&pf, icx - r, icy + r, icx - r, icy + r - arm);
            g.DrawLine(&pf, icx + r, icy + r, icx + r - arm, icy + r);
            g.DrawLine(&pf, icx + r, icy + r, icx + r, icy + r - arm);
        } else {
            float m2 = 3.2f * s;
            g.DrawLine(&pf, icx - m2, icy - m2, icx - m2 - arm, icy - m2);
            g.DrawLine(&pf, icx - m2, icy - m2, icx - m2, icy - m2 - arm);
            g.DrawLine(&pf, icx + m2, icy - m2, icx + m2 + arm, icy - m2);
            g.DrawLine(&pf, icx + m2, icy - m2, icx + m2, icy - m2 - arm);
            g.DrawLine(&pf, icx - m2, icy + m2, icx - m2 - arm, icy + m2);
            g.DrawLine(&pf, icx - m2, icy + m2, icx - m2, icy + m2 + arm);
            g.DrawLine(&pf, icx + m2, icy + m2, icx + m2 + arm, icy + m2);
            g.DrawLine(&pf, icx + m2, icy + m2, icx + m2, icy + m2 + arm);
        }
    }

    /* 3) ARRIBA DERECHA: Capsula de volumen + parlante (animacion suave estilo Musica) */
    draw_glass_pill(L.vol_x, L.vol_y, L.vol_w, L.vol_h, L.vol_h * 0.5f,
                    hover == URL_HUD_VOL_BAR || hover == URL_HUD_MUTE || vol_drag,
                    pressed == URL_HUD_VOL_BAR || pressed == URL_HUD_MUTE || vol_drag);
    {
        float vol = (vol_vis < 0.0f) ? 0.0f : (vol_vis > 1.0f ? 1.0f : vol_vis);
        float vh_bar = (7.2f + (12.8f - 7.2f) * vol_exp) * s;
        float vy_bar = L.vol_cy - vh_bar * 0.5f;

        Gdiplus::GraphicsPath trk;
        ios_hud_round_rect(trk, L.vol_bx, vy_bar, L.vol_bw, vh_bar, vh_bar * 0.5f);
        Gdiplus::SolidBrush br_trk(Gdiplus::Color(A((int)lround(60.0f + 22.0f * vol_exp)), 255, 255, 255));
        g.FillPath(&br_trk, &trk);

        float fw = L.vol_bw * vol;
        if (fw > 0.8f) {
            if (fw < vh_bar) fw = vh_bar;
            Gdiplus::GraphicsPath fl;
            ios_hud_round_rect(fl, L.vol_bx, vy_bar, fw, vh_bar, vh_bar * 0.5f);
            Gdiplus::SolidBrush br_vf(Gdiplus::Color(A((int)lround(212.0f + 40.0f * vol_exp)), 255, 255, 255));
            g.FillPath(&br_vf, &fl);
        }

        int spk_a = (int)lround(196.0f + 54.0f * vol_exp);
        Gdiplus::SolidBrush br_spk(Gdiplus::Color(A(spk_a), 255, 255, 255));
        float sx = L.mute_cx - 4.0f * s;
        float sy = L.mute_cy;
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

    /* 4) CENTRO: Flechas circulares iOS con el 10 adentro + Play/Pause */
    Gdiplus::FontFamily ff(L"Segoe UI");
    Gdiplus::Font f_num(&ff, 15.0f * s, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
    Gdiplus::Font f_time(&ff, 17.5f * s, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);

    Gdiplus::StringFormat sf_c, sf_l, sf_r;
    sf_c.SetAlignment(Gdiplus::StringAlignmentCenter);
    sf_c.SetLineAlignment(Gdiplus::StringAlignmentCenter);
    sf_l.SetAlignment(Gdiplus::StringAlignmentNear);
    sf_l.SetLineAlignment(Gdiplus::StringAlignmentCenter);
    sf_r.SetAlignment(Gdiplus::StringAlignmentFar);
    sf_r.SetLineAlignment(Gdiplus::StringAlignmentCenter);

    auto draw_ios_skip10 = [&](float cx, float cy, float r_btn, int forward, int is_hov, int is_prs) {
        draw_glass_circle(cx, cy, r_btn, is_hov, is_prs);
        BYTE col_a = (dur > 0.5) ? A(250) : A(115);
        Gdiplus::Color col(col_a, 255, 255, 255);
        float ar = 17.5f * s;
        float ay = cy + 1.5f * s;

        Gdiplus::Pen pen_arc(col, 2.75f * s);
        pen_arc.SetStartCap(Gdiplus::LineCapRound);
        pen_arc.SetEndCap(Gdiplus::LineCapRound);
        Gdiplus::GraphicsPath arc_p;
        if (forward) {
            arc_p.AddArc(cx - ar, ay - ar, ar * 2.0f, ar * 2.0f, -90.0f, -295.0f);
        } else {
            arc_p.AddArc(cx - ar, ay - ar, ar * 2.0f, ar * 2.0f, -90.0f, 295.0f);
        }
        g.DrawPath(&pen_arc, &arc_p);

        Gdiplus::SolidBrush br_arr(col);
        float tip_y = ay - ar;
        if (forward) {
            Gdiplus::PointF tip[3] = {
                Gdiplus::PointF(cx + 6.5f * s, tip_y),
                Gdiplus::PointF(cx - 2.2f * s, tip_y - 5.2f * s),
                Gdiplus::PointF(cx - 2.2f * s, tip_y + 5.2f * s)
            };
            g.FillPolygon(&br_arr, tip, 3);
        } else {
            Gdiplus::PointF tip[3] = {
                Gdiplus::PointF(cx - 6.5f * s, tip_y),
                Gdiplus::PointF(cx + 2.2f * s, tip_y - 5.2f * s),
                Gdiplus::PointF(cx + 2.2f * s, tip_y + 5.2f * s)
            };
            g.FillPolygon(&br_arr, tip, 3);
        }

        Gdiplus::SolidBrush br_num(col);
        g.DrawString(L"10", -1, &f_num,
                     Gdiplus::RectF(cx - ar, ay - ar + 0.5f * s, ar * 2.0f, ar * 2.0f),
                     &sf_c, &br_num);
    };

    draw_ios_skip10(L.rew_cx, L.rew_cy, L.skip_r, 0, hover == URL_HUD_REW10, pressed == URL_HUD_REW10);
    draw_ios_skip10(L.fwd_cx, L.fwd_cy, L.skip_r, 1, hover == URL_HUD_FWD10, pressed == URL_HUD_FWD10);

    draw_glass_circle(L.play_cx, L.play_cy, L.play_r, hover == URL_HUD_PLAYPAUSE, pressed == URL_HUD_PLAYPAUSE);
    if (pp_flash > 0.01f) {
        float fl_e = pp_flash * pp_flash;
        float fr = L.play_r * (0.94f + 0.06f * (1.0f - pp_flash));
        Gdiplus::SolidBrush br_fl(Gdiplus::Color(A((int)lround(115.0f * fl_e)), 255, 255, 255));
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
            Gdiplus::SolidBrush bp(Gdiplus::Color(A((int)lround(248.0f * op_play)), 255, 255, 255));
            Gdiplus::PointF tri[3] = {
                Gdiplus::PointF(-12.0f * s, -19.0f * s),
                Gdiplus::PointF( 21.0f * s,   0.0f),
                Gdiplus::PointF(-12.0f * s,  19.0f * s)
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
            Gdiplus::SolidBrush bp(Gdiplus::Color(A((int)lround(248.0f * op_pause)), 255, 255, 255));
            Gdiplus::GraphicsPath p1, p2;
            ios_hud_round_rect(p1, -15.0f * s, -18.0f * s, 10.5f * s, 36.0f * s, 3.8f * s);
            ios_hud_round_rect(p2,   4.5f * s, -18.0f * s, 10.5f * s, 36.0f * s, 3.8f * s);
            g.FillPath(&bp, &p1);
            g.FillPath(&bp, &p2);
            g.Restore(gs);
        }
    }

    /* 5) ABAJO: Capsula de progreso con transcurrido y restante (-MM:SS) y animacion suave estilo Musica */
    draw_glass_pill(L.bot_x, L.bot_y, L.bot_w, L.bot_h, L.bot_h * 0.5f,
                    hover == URL_HUD_BAR || dragging, dragging);
    {
        wchar_t t_left[32], t_right[32];
        ios_hud_fmt_time(pos, 0, t_left, 32);
        if (dur > 0.5) {
            double rem = dur - pos;
            if (rem < 0.0) rem = 0.0;
            ios_hud_fmt_time(rem, 1, t_right, 32);
        } else {
            wcscpy(t_right, L"--:--");
        }

        Gdiplus::SolidBrush br_time(Gdiplus::Color(A((int)lround(202.0f + 46.0f * prog_exp)), 245, 245, 248));
        g.DrawString(t_left, -1, &f_time,
                     Gdiplus::RectF(L.bot_x + 18.0f * s, L.bot_y, 64.0f * s, L.bot_h),
                     &sf_l, &br_time);
        g.DrawString(t_right, -1, &f_time,
                     Gdiplus::RectF(L.bot_x + L.bot_w - 86.0f * s, L.bot_y, 68.0f * s, L.bot_h),
                     &sf_r, &br_time);

        float bh = (7.5f + (13.2f - 7.5f) * prog_exp) * s;
        float by = L.bar_cy - bh * 0.5f;
        Gdiplus::GraphicsPath btrk;
        ios_hud_round_rect(btrk, L.bar_x, by, L.bar_w, bh, bh * 0.5f);
        Gdiplus::SolidBrush br_btrk(Gdiplus::Color(A((int)lround(60.0f + 22.0f * prog_exp)), 255, 255, 255));
        g.FillPath(&br_btrk, &btrk);

        float frac = (prog_vis < 0.0f) ? 0.0f : (prog_vis > 1.0f ? 1.0f : prog_vis);
        float fw = L.bar_w * frac;
        if (fw > 0.8f) {
            if (fw < bh) fw = bh;
            Gdiplus::GraphicsPath bfl;
            ios_hud_round_rect(bfl, L.bar_x, by, fw, bh, bh * 0.5f);
            Gdiplus::SolidBrush br_pf(Gdiplus::Color(A((int)lround(212.0f + 40.0f * prog_exp)), 255, 255, 255));
            g.FillPath(&br_pf, &bfl);
        }
    }

    return a;
}
extern "C" void url_player_destroy(void) {
    up_stop_thread_only();
    if (g_up.lock_ready) {
        DeleteCriticalSection(&g_up.lock);
        g_up.lock_ready = 0;
    }
    avformat_network_deinit();
}