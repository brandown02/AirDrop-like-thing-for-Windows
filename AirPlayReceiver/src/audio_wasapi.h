#ifndef AUDIO_WASAPI_H
#define AUDIO_WASAPI_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

int  audio_init(int mirroring_latency_ms);
void audio_set_max_latency_ms(int ms);
void audio_feed_packet(const uint8_t *data, int len, unsigned char ct);
void audio_push_raw_pcm(const uint8_t *pcm, int bytes);
int  audio_get_buffered_ms(void);
void audio_set_volume_db(float volume_db);
void audio_set_volume_linear(float frac);
float audio_get_volume_linear(void);
int  audio_is_playing_recent(void);
void audio_get_diag(unsigned long *rx_pkts, unsigned long *dec_frames,
                    unsigned long *wasapi_pops, int *ring_bytes,
                    int *prebuf, int *last_av_err, unsigned long *last_wasapi_hr,
                    unsigned long *ms_since_pkt);
void audio_flush_buffer(void);
void audio_destroy(void);

#ifdef __cplusplus
}
#endif

#endif