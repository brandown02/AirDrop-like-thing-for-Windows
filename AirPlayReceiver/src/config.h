#ifndef AIRPLAY_CONFIG_H
#define AIRPLAY_CONFIG_H

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    char preset[32];      /* low, balanced, high, ultra */
    int  width;           /* 0 = usar preset */
    int  height;          /* 0 = usar preset */
    int  fps;             /* 30 o 60 */
    int  vsync;           /* 0 = minima latencia, 1 = sin tearing */
    int  audio_buffer_ms; /* 25..250 ms (para duplicacion de pantalla) */
    int  lock_aspect;     /* 1 = bloquear proporcion al redimensionar */
    int  lyrics_offset_ms;/* adelanto de letra sincronizada en ms (ej: 2200) */
    int  always_on_top;   /* 1 = ventana siempre visible encima de otras */
    int  volume_pct;      /* ultimo volumen usado (0..100) */
    int  win_cx;          /* centro X de la ventana (-99999 = centrado) */
    int  win_cy;          /* centro Y de la ventana (-99999 = centrado) */
    int  mirror_win_long; /* lado largo manual de Mirroring (0 = auto) */
    int  url_win_w;       /* ancho manual de Video URL (0 = auto) */
    int  music_win_h;     /* alto manual de Musica (0 = auto) */
} AirPlayConfig;

void config_defaults(AirPlayConfig *cfg);
void config_init_path(const char *custom_path, char *out_path, int out_cap);
int  config_load_or_create(const char *path, AirPlayConfig *cfg);
int  config_save(const char *path, const AirPlayConfig *cfg);
int  config_check_reload(const char *path, AirPlayConfig *cfg);
void config_resolve_video(const AirPlayConfig *cfg, int *out_w, int *out_h, int *out_fps);

#ifdef __cplusplus
}
#endif

#endif