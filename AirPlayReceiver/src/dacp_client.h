#ifndef DACP_CLIENT_H
#define DACP_CLIENT_H

#ifdef __cplusplus
extern "C" {
#endif

void dacp_init(void);
void dacp_set_credentials(const char *active_remote, const char *dacp_id);
void dacp_clear(void);
void dacp_send_command_async(const char *cmd);
typedef void (*DacpVolStepAckCb)(int dir);
void dacp_set_vol_step_ack_cb(DacpVolStepAckCb cb);
void dacp_send_volume_steps_async(int steps);
void dacp_set_pending_volume_steps(int total_delta);
void dacp_cancel_pending_volume(void);
int  dacp_is_volume_busy(void);
int  dacp_is_ready(void);
int  dacp_is_resolved(void);
int  dacp_last_vol_ok(void);
typedef void (*DacpVolQueryCb)(int vol_pct);
void dacp_probe_volume_async(int fallback_dir, DacpVolQueryCb on_query);
void dacp_destroy(void);

#ifdef __cplusplus
}
#endif

#endif