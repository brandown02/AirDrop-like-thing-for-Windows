#ifndef URL_PLAYER_H
#define URL_PLAYER_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define URL_HUD_W 1280
#define URL_HUD_H 720

#define URL_HUD_NONE       0
#define URL_HUD_BAR        1
#define URL_HUD_REW10      2
#define URL_HUD_PLAYPAUSE  3
#define URL_HUD_FWD10      4
#define URL_HUD_FWD30      4
#define URL_HUD_CLOSE      5
#define URL_HUD_TOPMOST    6
#define URL_HUD_FULLSCREEN 7
#define URL_HUD_VOL_BAR    8
#define URL_HUD_MUTE       9

typedef void (*UrlPlayerEosCb)(void);

void  url_player_init(UrlPlayerEosCb on_eos);
void  url_player_play(const char *url, float start_pos_sec);
void  url_player_scrub(float pos_sec);
void  url_player_set_rate(float rate);
void  url_player_toggle_pause(void);
void  url_player_seek_relative(double delta_sec);
void  url_player_stop(void);
void  url_player_finish_clean(void);
float url_player_playlist_remove(void);
int   url_player_is_active(void);
void  url_player_get_playback_info(double *duration, double *position, float *rate, int *ready, int *finished);

int   url_player_is_paused(void);
void  url_player_toggle_subtitles(void);
void  url_player_hud_wake(void);
void  url_player_hud_set_viewport(int w, int h, int is_fullscreen, int is_topmost);
int   url_player_hud_hit_test(float ux, float uy);
int   url_player_hud_needs_tick(void);
float url_player_hud_render_bgra(uint8_t *out_bgra, int w, int h);
int   url_player_hud_on_mouse_move(float ux, float uy);
void  url_player_hud_on_mouse_leave(void);
int   url_player_hud_on_mouse_down(float ux, float uy);
int   url_player_hud_on_mouse_up(float ux, float uy);

void  url_player_destroy(void);

#ifdef __cplusplus
}
#endif

#endif