#ifndef SMTC_BRIDGE_H
#define SMTC_BRIDGE_H

#include <windows.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SMTC_MODE_OFF   0
#define SMTC_MODE_MUSIC 1
#define SMTC_MODE_VIDEO 2

#define SMTC_CMD_PLAY   1
#define SMTC_CMD_PAUSE  2
#define SMTC_CMD_TOGGLE 3
#define SMTC_CMD_NEXT   4
#define SMTC_CMD_PREV   5
#define SMTC_CMD_STOP   6

void smtc_preinit_process_aumid(void);
void smtc_init(HWND hwnd, UINT cmd_msg);
void smtc_destroy(void);
int  smtc_is_ready(void);

void smtc_set_music_metadata(const char *title, const char *artist, const char *album);
void smtc_set_music_coverart(const uint8_t *bytes, int len);
void smtc_sync_ui(int mode, int is_playing);

#ifdef __cplusplus
}
#endif

#endif