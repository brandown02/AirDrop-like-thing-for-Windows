#ifndef VIDEO_D3D11_H
#define VIDEO_D3D11_H

#include <stdint.h>
#include "config.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef void (*VideoConfigChangedCb)(const AirPlayConfig *new_cfg);
typedef void (*VideoExitRequestedCb)(void);

int  video_init(const char *window_title, const char *cfg_path, const AirPlayConfig *initial_cfg,
                VideoConfigChangedCb on_cfg_change, VideoExitRequestedCb on_exit_req);
void video_apply_config(const AirPlayConfig *cfg);
int  video_set_codec_mode(int is_hevc);
void video_feed_h264(const uint8_t *data, int len);
void video_feed_bgra_url(const uint8_t *bgra, int w, int h, int stride);
void video_feed_yuv420_url(const uint8_t *y, int y_ls, const uint8_t *u, int u_ls, const uint8_t *v, int v_ls,
                           int w, int h, int full_range, int is_601);
void video_on_url_started(void);
void video_on_url_stopped(void);
void video_flush_decoder(void);
void video_notify_audio_active(void);
int  video_on_music_metadata(const char *title, const char *artist, const char *album);
void video_on_music_coverart(const uint8_t *bytes, int len);
void video_on_music_progress(uint32_t start, uint32_t curr, uint32_t end);
void video_on_music_volume(float frac);
void video_on_music_volume_local(float frac);
void video_on_iphone_volume_report(float frac);
int  video_is_idle(void);
int  video_wants_music_wakeup(void);
void video_on_music_paused(void);
typedef void (*VideoSessionCloseCb)(void);
void video_set_session_close_cb(VideoSessionCloseCb cb);
void video_on_music_resumed(void);
void video_on_connecting(void);
void video_on_disconnect(void);
int  video_consume_power_resume(void);
void video_destroy(void);

#ifdef __cplusplus
}
#endif

#endif