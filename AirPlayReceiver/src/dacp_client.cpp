#define _WIN32_WINNT 0x0600
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

#include "dacp_client.h"
#include "dns_sd.h"

struct DacpState {
    CRITICAL_SECTION lock;
    int lock_ready;
    char active_remote[64];
    char dacp_id[64];
    char cached_ip[64];
    uint16_t cached_port;
    LONG pending_vol_steps;
    int inflight_vol_dir;
    volatile LONG vol_worker_running;
    ULONGLONG vol_busy_until_ms;
    int last_vol_ok;
    DacpVolStepAckCb on_vol_step_ack;
};

static DacpState g_d;

struct DacpCmdArg {
    char cmd[96];
};

static int send_http_cmd_ex(const char *ip, uint16_t port, const char *active_remote,
                            const char *cmd, char *out_status, int st_cap) {
    if (out_status && st_cap > 0) out_status[0] = '\0';
    SOCKET s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (s == INVALID_SOCKET) return 0;

    DWORD timeout_ms = 1500;
    setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, (const char *)&timeout_ms, sizeof(timeout_ms));
    setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, (const char *)&timeout_ms, sizeof(timeout_ms));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons(port);
    if (inet_pton(AF_INET, ip, &addr.sin_addr) != 1) {
        closesocket(s);
        return 0;
    }

    if (connect(s, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        closesocket(s);
        return 0;
    }

    int is_post = (strncmp(cmd, "setproperty?", 12) == 0);
    char req[512];
    int n;
    if (is_post) {
        n = snprintf(req, sizeof(req),
            "POST /ctrl-int/1/%s HTTP/1.1\r\n"
            "Host: %s:%u\r\n"
            "Active-Remote: %s\r\n"
            "Content-Length: 0\r\n"
            "Connection: close\r\n\r\n",
            cmd, ip, (unsigned)port, active_remote
        );
    } else {
        n = snprintf(req, sizeof(req),
            "GET /ctrl-int/1/%s HTTP/1.1\r\n"
            "Host: %s:%u\r\n"
            "Active-Remote: %s\r\n"
            "Connection: close\r\n\r\n",
            cmd, ip, (unsigned)port, active_remote
        );
    }

    int ok = 0;
    if (send(s, req, n, 0) == n) {
        char resp[160];
        int r = recv(s, resp, sizeof(resp) - 1, 0);
        if (r > 0) {
            resp[r] = '\0';
            char *eol = strpbrk(resp, "\r\n");
            if (eol) *eol = '\0';
            if (out_status && st_cap > 0) {
                snprintf(out_status, (size_t)st_cap, "%s", resp);
            }
            if (strncmp(resp, "HTTP/", 5) == 0 &&
                (strstr(resp, " 200") != NULL || strstr(resp, " 204") != NULL)) {
                ok = 1;
            }
        }
    }
    closesocket(s);
    return ok;
}

static int send_http_cmd(const char *ip, uint16_t port, const char *active_remote, const char *cmd) {
    return send_http_cmd_ex(ip, port, active_remote, cmd, NULL, 0);
}

static DWORD WINAPI dacp_worker(LPVOID param) {
    DacpCmdArg *arg = (DacpCmdArg *)param;
    if (!arg) return 0;

    char active_remote[64] = {0};
    char dacp_id[64] = {0};
    char ip[64] = {0};
    uint16_t port = 0;

    if (g_d.lock_ready) {
        EnterCriticalSection(&g_d.lock);
        snprintf(active_remote, sizeof(active_remote), "%s", g_d.active_remote);
        snprintf(dacp_id, sizeof(dacp_id), "%s", g_d.dacp_id);
        snprintf(ip, sizeof(ip), "%s", g_d.cached_ip);
        port = g_d.cached_port;
        LeaveCriticalSection(&g_d.lock);
    }

    if (active_remote[0] == '\0' || dacp_id[0] == '\0') {
        free(arg);
        return 0;
    }

    char status_line[96] = {0};
    int sent = 0;
    if (ip[0] != '\0' && port > 0) {
        sent = send_http_cmd_ex(ip, port, active_remote, arg->cmd, status_line, sizeof(status_line));
    }

    if (!sent) {
        mdns_invalidate_dacp(dacp_id);
        if (mdns_resolve_dacp(dacp_id, ip, sizeof(ip), &port)) {
            if (g_d.lock_ready) {
                EnterCriticalSection(&g_d.lock);
                snprintf(g_d.cached_ip, sizeof(g_d.cached_ip), "%s", ip);
                g_d.cached_port = port;
                LeaveCriticalSection(&g_d.lock);
            }
            sent = send_http_cmd_ex(ip, port, active_remote, arg->cmd, status_line, sizeof(status_line));
        }
    }

    printf("[DACP] Comando '%s' -> %s%s%s\n",
           arg->cmd,
           sent ? "OK" : "Sin respuesta DACP del iPhone",
           status_line[0] ? " | " : "",
           status_line);
    fflush(stdout);
    free(arg);
    return 0;
}

static DWORD WINAPI dacp_preresolve_worker(LPVOID param) {
    char *id = (char *)param;
    if (!id) return 0;

    char ip[64] = {0};
    uint16_t port = 0;
    int ok = 0;
    for (int tries = 0; tries < 5 && !ok; tries++) {
        if (tries > 0) Sleep(500);
        int still_same = 0;
        if (g_d.lock_ready) {
            EnterCriticalSection(&g_d.lock);
            still_same = (strcmp(g_d.dacp_id, id) == 0);
            LeaveCriticalSection(&g_d.lock);
        }
        if (!still_same) break;
        ok = mdns_resolve_dacp(id, ip, sizeof(ip), &port);
    }
    if (ok && g_d.lock_ready) {
        EnterCriticalSection(&g_d.lock);
        if (strcmp(g_d.dacp_id, id) == 0) {
            snprintf(g_d.cached_ip, sizeof(g_d.cached_ip), "%s", ip);
            g_d.cached_port = port;
        }
        LeaveCriticalSection(&g_d.lock);
        printf("[DACP] Servicio resuelto: %s:%u (id=%s)\n", ip, (unsigned)port, id);
        fflush(stdout);
    }
    free(id);
    return 0;
}

extern "C" void dacp_init(void) {
    memset(&g_d, 0, sizeof(g_d));
    InitializeCriticalSection(&g_d.lock);
    g_d.lock_ready = 1;
}

extern "C" void dacp_set_vol_step_ack_cb(DacpVolStepAckCb cb) {
    if (!g_d.lock_ready) return;
    EnterCriticalSection(&g_d.lock);
    g_d.on_vol_step_ack = cb;
    LeaveCriticalSection(&g_d.lock);
}

extern "C" void dacp_set_credentials(const char *active_remote, const char *dacp_id) {
    if (!g_d.lock_ready) return;
    int need_resolve = 0;
    EnterCriticalSection(&g_d.lock);
    if (active_remote && active_remote[0] != '\0') {
        snprintf(g_d.active_remote, sizeof(g_d.active_remote), "%s", active_remote);
    }
    if (dacp_id && dacp_id[0] != '\0') {
        if (strcmp(g_d.dacp_id, dacp_id) != 0 || g_d.cached_port == 0) {
            snprintf(g_d.dacp_id, sizeof(g_d.dacp_id), "%s", dacp_id);
            g_d.cached_ip[0] = '\0';
            g_d.cached_port = 0;
            need_resolve = 1;
        }
    }
    LeaveCriticalSection(&g_d.lock);

    if (need_resolve) {
        char *copy = (char *)calloc(1, 64);
        if (copy) {
            snprintf(copy, 64, "%s", dacp_id);
            HANDLE th = CreateThread(NULL, 0, dacp_preresolve_worker, copy, 0, NULL);
            if (th) CloseHandle(th);
            else free(copy);
        }
    }
}

extern "C" void dacp_clear(void) {
    if (!g_d.lock_ready) return;
    EnterCriticalSection(&g_d.lock);
    g_d.pending_vol_steps = 0;
    g_d.inflight_vol_dir = 0;
    g_d.active_remote[0] = '\0';
    g_d.dacp_id[0] = '\0';
    g_d.cached_ip[0] = '\0';
    g_d.cached_port = 0;
    g_d.vol_busy_until_ms = 0;
    LeaveCriticalSection(&g_d.lock);
}

extern "C" void dacp_cancel_pending_volume(void) {
    if (!g_d.lock_ready) return;
    EnterCriticalSection(&g_d.lock);
    g_d.pending_vol_steps = 0;
    LeaveCriticalSection(&g_d.lock);
}

extern "C" void dacp_send_command_async(const char *cmd) {
    if (!cmd || cmd[0] == '\0' || !g_d.lock_ready) return;
    DacpCmdArg *arg = (DacpCmdArg *)calloc(1, sizeof(DacpCmdArg));
    if (!arg) return;
    snprintf(arg->cmd, sizeof(arg->cmd), "%s", cmd);
    HANDLE th = CreateThread(NULL, 0, dacp_worker, arg, 0, NULL);
    if (th) CloseHandle(th);
    else free(arg);
}

static DWORD WINAPI dacp_vol_worker(LPVOID param) {
    (void)param;
    int sent_count = 0;
    int last_dir = 0;

    for (;;) {
        char active_remote[64] = {0};
        char dacp_id[64] = {0};
        char ip[64] = {0};
        uint16_t port = 0;
        DacpVolStepAckCb ack_cb = NULL;
        int dir = 0;

        EnterCriticalSection(&g_d.lock);
        if (g_d.pending_vol_steps == 0) {
            g_d.inflight_vol_dir = 0;
            g_d.vol_busy_until_ms = GetTickCount64() + 900;
            InterlockedExchange(&g_d.vol_worker_running, 0);
            LeaveCriticalSection(&g_d.lock);
            break;
        }
        dir = (g_d.pending_vol_steps > 0) ? 1 : -1;
        g_d.pending_vol_steps -= dir;
        g_d.inflight_vol_dir = dir;
        g_d.vol_busy_until_ms = GetTickCount64() + 1200;
        snprintf(active_remote, sizeof(active_remote), "%s", g_d.active_remote);
        snprintf(dacp_id, sizeof(dacp_id), "%s", g_d.dacp_id);
        snprintf(ip, sizeof(ip), "%s", g_d.cached_ip);
        port = g_d.cached_port;
        ack_cb = g_d.on_vol_step_ack;
        LeaveCriticalSection(&g_d.lock);

        last_dir = dir;

        if (active_remote[0] == '\0' || dacp_id[0] == '\0') {
            EnterCriticalSection(&g_d.lock);
            g_d.inflight_vol_dir = 0;
            g_d.pending_vol_steps = 0;
            LeaveCriticalSection(&g_d.lock);
            continue;
        }

        const char *cmd = (dir > 0) ? "volumeup" : "volumedown";
        int ok = 0;
        int tried_cached = 0;
        if (ip[0] != '\0' && port > 0) {
            tried_cached = 1;
            ok = send_http_cmd(ip, port, active_remote, cmd);
        }
        for (int retry = 0; retry < 2 && !ok; retry++) {
            if (retry > 0) Sleep(320);
            if (tried_cached || retry > 0) mdns_invalidate_dacp(dacp_id);
            if (mdns_resolve_dacp(dacp_id, ip, sizeof(ip), &port)) {
                EnterCriticalSection(&g_d.lock);
                snprintf(g_d.cached_ip, sizeof(g_d.cached_ip), "%s", ip);
                g_d.cached_port = port;
                g_d.vol_busy_until_ms = GetTickCount64() + 1200;
                LeaveCriticalSection(&g_d.lock);
                ok = send_http_cmd(ip, port, active_remote, cmd);
            }
        }

        EnterCriticalSection(&g_d.lock);
        g_d.inflight_vol_dir = 0;
        g_d.last_vol_ok = ok ? 1 : 0;
        if (!ok) {
            g_d.pending_vol_steps = 0;
        }
        LeaveCriticalSection(&g_d.lock);

        if (!ok) {
            printf("[DACP] Sin respuesta del iPhone al ajustar volumen (ip=%s:%u)\n", ip, (unsigned)port);
            fflush(stdout);
            continue;
        }

        if (ack_cb) ack_cb(dir);
        sent_count++;
        Sleep(sent_count == 1 ? 85 : 65);
    }

    if (sent_count > 0) {
        printf("[DACP] Volumen iPhone: %s (%d paso%s)\n",
               (last_dir > 0) ? "subir" : "bajar", sent_count, sent_count == 1 ? "" : "s");
        fflush(stdout);
    }
    return 0;
}

extern "C" void dacp_send_volume_steps_async(int steps) {
    if (steps == 0 || !g_d.lock_ready) return;
    if (steps > 18) steps = 18;
    if (steps < -18) steps = -18;
    int need_spawn = 0;
    EnterCriticalSection(&g_d.lock);
    g_d.pending_vol_steps += steps;
    if (g_d.pending_vol_steps > 18) g_d.pending_vol_steps = 18;
    if (g_d.pending_vol_steps < -18) g_d.pending_vol_steps = -18;
    g_d.vol_busy_until_ms = GetTickCount64() + 900;
    if (g_d.pending_vol_steps != 0 && InterlockedCompareExchange(&g_d.vol_worker_running, 1, 0) == 0) {
        need_spawn = 1;
    }
    LeaveCriticalSection(&g_d.lock);
    if (need_spawn) {
        HANDLE th = CreateThread(NULL, 0, dacp_vol_worker, NULL, 0, NULL);
        if (th) CloseHandle(th);
        else InterlockedExchange(&g_d.vol_worker_running, 0);
    }
}

extern "C" void dacp_set_pending_volume_steps(int total_delta) {
    if (!g_d.lock_ready) return;
    if (total_delta > 18) total_delta = 18;
    if (total_delta < -18) total_delta = -18;
    int need_spawn = 0;
    EnterCriticalSection(&g_d.lock);
    int rem = total_delta - g_d.inflight_vol_dir;
    g_d.pending_vol_steps = rem;
    if (rem != 0) {
        g_d.vol_busy_until_ms = GetTickCount64() + 900;
        if (InterlockedCompareExchange(&g_d.vol_worker_running, 1, 0) == 0) {
            need_spawn = 1;
        }
    }
    LeaveCriticalSection(&g_d.lock);
    if (need_spawn) {
        HANDLE th = CreateThread(NULL, 0, dacp_vol_worker, NULL, 0, NULL);
        if (th) CloseHandle(th);
        else InterlockedExchange(&g_d.vol_worker_running, 0);
    }
}

extern "C" int dacp_is_ready(void) {
    if (!g_d.lock_ready) return 0;
    EnterCriticalSection(&g_d.lock);
    int r = (g_d.active_remote[0] != '\0' && g_d.dacp_id[0] != '\0') ? 1 : 0;
    LeaveCriticalSection(&g_d.lock);
    return r;
}

extern "C" int dacp_is_resolved(void) {
    if (!g_d.lock_ready) return 0;
    EnterCriticalSection(&g_d.lock);
    int r = (g_d.active_remote[0] != '\0' && g_d.dacp_id[0] != '\0' &&
             g_d.cached_ip[0] != '\0' && g_d.cached_port > 0) ? 1 : 0;
    LeaveCriticalSection(&g_d.lock);
    return r;
}

extern "C" int dacp_last_vol_ok(void) {
    if (!g_d.lock_ready) return 0;
    EnterCriticalSection(&g_d.lock);
    int r = g_d.last_vol_ok;
    LeaveCriticalSection(&g_d.lock);
    return r;
}

extern "C" int dacp_is_volume_busy(void) {
    if (!g_d.lock_ready) return 0;
    if (g_d.vol_worker_running) return 1;
    EnterCriticalSection(&g_d.lock);
    int busy = (g_d.pending_vol_steps != 0 || g_d.inflight_vol_dir != 0 ||
                (g_d.vol_busy_until_ms > 0 && GetTickCount64() < g_d.vol_busy_until_ms)) ? 1 : 0;
    LeaveCriticalSection(&g_d.lock);
    return busy;
}

struct DacpProbeArg {
    int fallback_dir;
    DacpVolQueryCb on_query;
};

static int dacp_query_volume_http(const char *ip, uint16_t port, const char *active_remote, int *out_pct) {
    SOCKET s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (s == INVALID_SOCKET) return 0;

    DWORD timeout_ms = 1200;
    setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, (const char *)&timeout_ms, sizeof(timeout_ms));
    setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, (const char *)&timeout_ms, sizeof(timeout_ms));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons(port);
    if (inet_pton(AF_INET, ip, &addr.sin_addr) != 1 || connect(s, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        closesocket(s);
        return 0;
    }

    char req[512];
    int n = snprintf(req, sizeof(req),
        "GET /ctrl-int/1/getproperty?properties=dmcp.volume HTTP/1.1\r\n"
        "Host: %s:%u\r\n"
        "Active-Remote: %s\r\n"
        "Connection: close\r\n\r\n",
        ip, (unsigned)port, active_remote
    );

    int ok = 0;
    if (send(s, req, n, 0) == n) {
        uint8_t buf[1024];
        int total = 0;
        for (;;) {
            int r = recv(s, (char *)buf + total, (int)sizeof(buf) - 1 - total, 0);
            if (r <= 0) break;
            total += r;
            if (total >= (int)sizeof(buf) - 1) break;
        }
        buf[total] = 0;
        if (total > 16 && memcmp(buf, "HTTP/", 5) == 0 && strstr((const char *)buf, " 200") != NULL) {
            const uint8_t *body = NULL;
            for (int i = 0; i + 3 < total; i++) {
                if (buf[i] == '\r' && buf[i + 1] == '\n' && buf[i + 2] == '\r' && buf[i + 3] == '\n') {
                    body = buf + i + 4;
                    break;
                }
            }
            if (body) {
                int blen = total - (int)(body - buf);
                for (int i = 0; i + 12 <= blen; i++) {
                    if (memcmp(body + i, "cmvo", 4) == 0) {
                        uint32_t vlen = ((uint32_t)body[i + 4] << 24) | ((uint32_t)body[i + 5] << 16) |
                                        ((uint32_t)body[i + 6] << 8)  | (uint32_t)body[i + 7];
                        if (vlen == 4 && i + 12 <= blen) {
                            uint32_t val = ((uint32_t)body[i + 8] << 24) | ((uint32_t)body[i + 9] << 16) |
                                           ((uint32_t)body[i + 10] << 8) | (uint32_t)body[i + 11];
                            if (val <= 100) {
                                if (out_pct) *out_pct = (int)val;
                                ok = 1;
                                break;
                            }
                        }
                    }
                }
            }
        }
    }
    closesocket(s);
    return ok;
}

static DWORD WINAPI dacp_probe_worker(LPVOID param) {
    DacpProbeArg *arg = (DacpProbeArg *)param;
    if (!arg) return 0;

    char active_remote[64] = {0};
    char dacp_id[64] = {0};
    char ip[64] = {0};
    uint16_t port = 0;

    if (g_d.lock_ready) {
        EnterCriticalSection(&g_d.lock);
        snprintf(active_remote, sizeof(active_remote), "%s", g_d.active_remote);
        snprintf(dacp_id, sizeof(dacp_id), "%s", g_d.dacp_id);
        snprintf(ip, sizeof(ip), "%s", g_d.cached_ip);
        port = g_d.cached_port;
        LeaveCriticalSection(&g_d.lock);
    }

    if (active_remote[0] == '\0' || dacp_id[0] == '\0') {
        free(arg);
        return 0;
    }

    if ((ip[0] == '\0' || port == 0) && mdns_resolve_dacp(dacp_id, ip, sizeof(ip), &port)) {
        EnterCriticalSection(&g_d.lock);
        snprintf(g_d.cached_ip, sizeof(g_d.cached_ip), "%s", ip);
        g_d.cached_port = port;
        LeaveCriticalSection(&g_d.lock);
    }

    if (ip[0] != '\0' && port > 0) {
        int pct = -1;
        if (dacp_query_volume_http(ip, port, active_remote, &pct) && pct >= 0) {
            if (arg->on_query) arg->on_query(pct);
        } else if (arg->fallback_dir != 0) {
            /* Si iOS no responde getproperty, 1 paso dispara el reporte RTSP SET_PARAMETER volume */
            const char *cmd = (arg->fallback_dir > 0) ? "volumeup" : "volumedown";
            if (!send_http_cmd(ip, port, active_remote, cmd)) {
                mdns_invalidate_dacp(dacp_id);
                if (mdns_resolve_dacp(dacp_id, ip, sizeof(ip), &port)) {
                    EnterCriticalSection(&g_d.lock);
                    snprintf(g_d.cached_ip, sizeof(g_d.cached_ip), "%s", ip);
                    g_d.cached_port = port;
                    LeaveCriticalSection(&g_d.lock);
                    send_http_cmd(ip, port, active_remote, cmd);
                }
            }
        }
    }

    free(arg);
    return 0;
}

extern "C" void dacp_probe_volume_async(int fallback_dir, DacpVolQueryCb on_query) {
    if (!g_d.lock_ready) return;
    DacpProbeArg *arg = (DacpProbeArg *)calloc(1, sizeof(DacpProbeArg));
    if (!arg) return;
    arg->fallback_dir = fallback_dir;
    arg->on_query = on_query;
    HANDLE th = CreateThread(NULL, 0, dacp_probe_worker, arg, 0, NULL);
    if (th) CloseHandle(th);
    else free(arg);
}

extern "C" void dacp_destroy(void) {
    if (g_d.lock_ready) {
        DeleteCriticalSection(&g_d.lock);
        g_d.lock_ready = 0;
    }
}