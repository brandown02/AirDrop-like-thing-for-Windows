#ifndef MUSIC_UI_HEADER_H
#define MUSIC_UI_HEADER_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define MUSIC_UI_W 540
#define MUSIC_UI_H 980

enum MusicAction {
    MUSIC_ACT_NONE = 0,
    MUSIC_ACT_PREV = 1,
    MUSIC_ACT_PLAYPAUSE = 2,
    MUSIC_ACT_NEXT = 3,
    MUSIC_ACT_LYRICS = 4,
    MUSIC_ACT_QUEUE = 5,
    MUSIC_ACT_SEEK = 6,
    MUSIC_ACT_OFFSET_PILL = 7,
    MUSIC_ACT_VOLUME = 8
};

typedef void (*MusicRedrawNotifyCb)(void);

int   music_ui_init(const char *device_name, MusicRedrawNotifyCb on_redraw);
int   music_ui_set_metadata(const char *title, const char *artist, const char *album);
void  music_ui_set_coverart(const uint8_t *img_bytes, int len);
void  music_ui_set_progress(uint32_t start, uint32_t curr, uint32_t end);
void  music_ui_set_lyrics_offset_ms(int offset_ms);
int   music_ui_get_lyrics_offset_ms(void);
void  music_ui_set_volume_frac(float frac);
void  music_ui_set_local_volume_frac(float frac);
void  music_ui_report_iphone_volume(float frac);
void  music_ui_nudge_iphone_vol_step(int dir);
float music_ui_get_volume_frac(void);
float music_ui_get_iphone_vol_frac(void);
int   music_ui_has_content(int *out_has_meta, int *out_has_art);
void  music_ui_set_playing_state(int is_playing, int force_now);
void  music_ui_toggle_play_optimistic(void);
int   music_ui_recommended_tick_ms(void);
int   music_ui_hit_test(float vx, float vy);
int   music_ui_on_mouse_move(float vx, float vy, int *out_vol_changed);
void  music_ui_on_mouse_leave(void);
int   music_ui_on_mouse_down(float vx, float vy, int *out_vol_changed);
int   music_ui_on_mouse_up(float vx, float vy, int *out_offset_changed, int *out_vol_steps);
int   music_ui_on_scroll(float vx, float vy, int wheel_delta, int *out_offset_changed, int *out_vol_steps);
void  music_ui_toggle_lyrics(void);
void  music_ui_toggle_queue(void);
void  music_ui_nudge_offset_ms(int delta_ms);
void  music_ui_trigger_skip_anim(int dir);
void  music_ui_clear(void);
int   music_ui_render_bgra(uint8_t *dst_bgra, int w, int h);
void  music_ui_destroy(void);

#ifdef __cplusplus
}
#endif

#endif