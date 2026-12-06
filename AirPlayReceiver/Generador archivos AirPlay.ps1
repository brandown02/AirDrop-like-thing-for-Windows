$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing

$Out = "C:\AirPlayStage2"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

if (Test-Path $Out) { Remove-Item $Out -Recurse -Force }
New-Item -ItemType Directory -Path "$Out\src", "$Out\.github\workflows" -Force | Out-Null

# ----------------------------------------------------------
# Generador de src/airplay.ico (16, 32, 48, 128 px - 32-bit BGRA)
# ----------------------------------------------------------
function Write-AirPlayIcon {
    param([string]$IconPath)

    $sizes = @(16, 32, 48, 128)
    $entries = New-Object System.Collections.ArrayList

    foreach ($sz in $sizes) {
        $bmp = New-Object System.Drawing.Bitmap($sz, $sz, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.Clear([System.Drawing.Color]::Transparent)

        # Fondo squircle oscuro estilo macOS
        $m = [float]($sz * 0.04)
        $bs = [float]($sz - $m * 2.0)
        $br = [float]($sz * 0.22)
        $bd = [float]($br * 2.0)

        $bgPath = New-Object System.Drawing.Drawing2D.GraphicsPath
        $bgPath.AddArc($m, $m, $bd, $bd, [float]180, [float]90)
        $bgPath.AddArc([float]($m + $bs - $bd), $m, $bd, $bd, [float]270, [float]90)
        $bgPath.AddArc([float]($m + $bs - $bd), [float]($m + $bs - $bd), $bd, $bd, [float]0, [float]90)
        $bgPath.AddArc($m, [float]($m + $bs - $bd), $bd, $bd, [float]90, [float]90)
        $bgPath.CloseFigure()

        $pTop = New-Object System.Drawing.PointF([float]0, [float]0)
        $pBot = New-Object System.Drawing.PointF([float]0, [float]$sz)
        $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
            $pTop, $pBot,
            [System.Drawing.Color]::FromArgb(255, 48, 48, 54),
            [System.Drawing.Color]::FromArgb(255, 18, 18, 22)
        )
        $g.FillPath($grad, $bgPath)

        $rimPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(75, 255, 255, 255), [float][Math]::Max(1.0, $sz * 0.025))
        $g.DrawPath($rimPen, $bgPath)

        # Simbolo oficial AirPlay Display (marco de pantalla abierto abajo + triangulo)
        $sx = [float]($sz * 0.19)
        $sy = [float]($sz * 0.21)
        $sw = [float]($sz * 0.62)
        $sh = [float]($sz * 0.41)
        $sr = [float][Math]::Max(1.2, $sz * 0.065)
        $sd = [float]($sr * 2.0)
        $gap = [float]($sw * 0.34)
        $cx = [float]($sz * 0.5)

        $framePath = New-Object System.Drawing.Drawing2D.GraphicsPath
        $framePath.AddLine([float]($cx - $gap * 0.5), [float]($sy + $sh), [float]($sx + $sr), [float]($sy + $sh))
        $framePath.AddArc($sx, [float]($sy + $sh - $sd), $sd, $sd, [float]90, [float]90)
        $framePath.AddArc($sx, $sy, $sd, $sd, [float]180, [float]90)
        $framePath.AddArc([float]($sx + $sw - $sd), $sy, $sd, $sd, [float]270, [float]90)
        $framePath.AddArc([float]($sx + $sw - $sd), [float]($sy + $sh - $sd), $sd, $sd, [float]0, [float]90)
        $framePath.AddLine([float]($sx + $sw - $sr), [float]($sy + $sh), [float]($cx + $gap * 0.5), [float]($sy + $sh))

        $strokeW = [float][Math]::Max(1.5, $sz * 0.075)
        $whitePen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(245, 255, 255, 255), $strokeW)
        $whitePen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
        $whitePen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
        $whitePen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
        $g.DrawPath($whitePen, $framePath)

        # Triangulo solido AirPlay
        $triPts = [System.Drawing.PointF[]]@(
            (New-Object System.Drawing.PointF($cx, [float]($sy + $sh - $sz * 0.06))),
            (New-Object System.Drawing.PointF([float]($cx - $sz * 0.21), [float]($sy + $sh + $sz * 0.19))),
            (New-Object System.Drawing.PointF([float]($cx + $sz * 0.21), [float]($sy + $sh + $sz * 0.19)))
        )
        $whiteBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
        $g.FillPolygon($whiteBrush, $triPts)

        # Empaquetar como DIB 32-bit BGRA + mascara AND
        $andStride = [int]([Math]::Floor(($sz + 31) / 32) * 4)
        $xorSize = $sz * $sz * 4
        $andSize = $andStride * $sz

        $ms = New-Object System.IO.MemoryStream
        $bw = New-Object System.IO.BinaryWriter($ms)

        $bw.Write([uint32]40)
        $bw.Write([int32]$sz)
        $bw.Write([int32]($sz * 2))
        $bw.Write([uint16]1)
        $bw.Write([uint16]32)
        $bw.Write([uint32]0)
        $bw.Write([uint32]($xorSize + $andSize))
        $bw.Write([int32]0)
        $bw.Write([int32]0)
        $bw.Write([uint32]0)
        $bw.Write([uint32]0)

        for ($y = $sz - 1; $y -ge 0; $y--) {
            for ($x = 0; $x -lt $sz; $x++) {
                $c = $bmp.GetPixel($x, $y)
                $bw.Write([byte]$c.B)
                $bw.Write([byte]$c.G)
                $bw.Write([byte]$c.R)
                $bw.Write([byte]$c.A)
            }
        }
        for ($y = $sz - 1; $y -ge 0; $y--) {
            $row = New-Object byte[] $andStride
            for ($x = 0; $x -lt $sz; $x++) {
                $c = $bmp.GetPixel($x, $y)
                if ($c.A -lt 128) {
                    $row[[int][Math]::Floor($x / 8)] = $row[[int][Math]::Floor($x / 8)] -bor (1 -shl (7 - ($x % 8)))
                }
            }
            $bw.Write($row)
        }
        $bw.Flush()
        [void]$entries.Add(@{ Size = $sz; Data = $ms.ToArray() })

        $bw.Dispose(); $ms.Dispose()
        $whiteBrush.Dispose(); $whitePen.Dispose(); $framePath.Dispose()
        $rimPen.Dispose(); $grad.Dispose(); $bgPath.Dispose()
        $g.Dispose(); $bmp.Dispose()
    }

    $fs = [System.IO.File]::Create($IconPath)
    $w = New-Object System.IO.BinaryWriter($fs)
    $w.Write([uint16]0)
    $w.Write([uint16]1)
    $w.Write([uint16]$entries.Count)

    $offset = 6 + ($entries.Count * 16)
    foreach ($e in $entries) {
        $dimByte = if ($e.Size -ge 256) { [byte]0 } else { [byte]$e.Size }
        $w.Write($dimByte)
        $w.Write($dimByte)
        $w.Write([byte]0)
        $w.Write([byte]0)
        $w.Write([uint16]1)
        $w.Write([uint16]32)
        $w.Write([uint32]$e.Data.Length)
        $w.Write([uint32]$offset)
        $offset += $e.Data.Length
    }
    foreach ($e in $entries) {
        $w.Write($e.Data)
    }
    $w.Flush(); $w.Dispose(); $fs.Dispose()
}

Write-AirPlayIcon "$Out\src\airplay.ico"

# ----------------------------------------------------------
# 1) src/resource.h & src/app.rc
# ----------------------------------------------------------
$resourceH = @'
#ifndef AIRPLAY_RESOURCE_H
#define AIRPLAY_RESOURCE_H

#define IDI_APP_ICON 101

#endif
'@

$appRc = @'
#include <winver.h>
#include "resource.h"

IDI_APP_ICON ICON "airplay.ico"

VS_VERSION_INFO VERSIONINFO
FILEVERSION 1,2,0,0
PRODUCTVERSION 1,2,0,0
FILEFLAGSMASK 0x3fL
FILEFLAGS 0x0L
FILEOS 0x40004L
FILETYPE 0x1L
FILESUBTYPE 0x0L
BEGIN
    BLOCK "StringFileInfo"
    BEGIN
        BLOCK "040904B0"
        BEGIN
            VALUE "CompanyName", "brandown02"
            VALUE "FileDescription", "AirPlay Receiver for Windows"
            VALUE "FileVersion", "3.2.0.0"
            VALUE "InternalName", "AirPlayReceiver"
            VALUE "OriginalFilename", "AirPlayReceiver.exe"
            VALUE "ProductName", "AirPlay Receiver"
            VALUE "ProductVersion", "3.2.0.0"
        END
    END
    BLOCK "VarFileInfo"
    BEGIN
        VALUE "Translation", 0x0409, 1200
    END
END
'@

# ----------------------------------------------------------
# 1b) src/win_udp_fix.h - Evita que WSAECONNRESET mate el hilo UDP de audio
# ----------------------------------------------------------
$winUdpFixH = @'
#ifndef AIRPLAY_WIN_UDP_FIX_H
#define AIRPLAY_WIN_UDP_FIX_H

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#include <stdio.h>
#include <string.h>

#ifndef SIO_UDP_CONNRESET
#define SIO_UDP_CONNRESET _WSAIOW(IOC_VENDOR, 12)
#endif

extern void airplay_diag_udp(const char *tag, int err, unsigned long long sock);

static inline SOCKET airplay_win_socket(int af, int type, int proto) {
    SOCKET s = socket(af, type, proto);
    if (s != INVALID_SOCKET && type == SOCK_DGRAM) {
        BOOL new_behavior = FALSE;
        DWORD bytes_ret = 0;
        WSAIoctl(s, SIO_UDP_CONNRESET, &new_behavior, sizeof(new_behavior),
                 NULL, 0, &bytes_ret, NULL, NULL);
        int rcvbuf = 512 * 1024;
        setsockopt(s, SOL_SOCKET, SO_RCVBUF, (const char *)&rcvbuf, sizeof(rcvbuf));
    }
    return s;
}

static inline int airplay_win_recvfrom(SOCKET s, char *buf, int len, int flags,
                                       struct sockaddr *from, int *fromlen) {
    int r = recvfrom(s, buf, len, flags, from, fromlen);
    if (r == SOCKET_ERROR) {
        int err = WSAGetLastError();
        if (err == WSAECONNRESET || err == WSAEMSGSIZE) {
            if (buf && len >= 4) memset(buf, 0, 4);
            airplay_diag_udp("UDP-FIX", err, (unsigned long long)s);
            return 0;
        }
        if (err != WSAEWOULDBLOCK && err != WSAETIMEDOUT && err != WSAEINTR) {
            airplay_diag_udp("UDP-ERR", err, (unsigned long long)s);
        }
    }
    return r;
}

#define socket(af, type, proto) airplay_win_socket((af), (type), (proto))
#define recvfrom(s, b, l, f, fr, fl) airplay_win_recvfrom((s), (char *)(b), (int)(l), (int)(f), (struct sockaddr *)(fr), (int *)(fl))
#endif

#endif
'@

# ----------------------------------------------------------
# 2) src/dns_sd.h
# ----------------------------------------------------------
$dnsSdH = @'
#ifndef DNS_SD_SHIM_H
#define DNS_SD_SHIM_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#ifndef DNSSD_API
#ifdef _WIN32
#define DNSSD_API __stdcall
#else
#define DNSSD_API
#endif
#endif

#ifndef DNSSD_EXPORT
#ifdef _WIN32
#define DNSSD_EXPORT __declspec(dllexport)
#else
#define DNSSD_EXPORT
#endif
#endif

#define kDNSServiceErr_NoError  0
#define kDNSServiceErr_Unknown  (-65537)
#define kDNSServiceErr_NoMemory (-65539)
#define kDNSServiceErr_BadParam (-65540)
#define kDNSServiceMaxDomainName 1009

typedef int32_t DNSServiceErrorType;
typedef uint32_t DNSServiceFlags;
typedef struct _DNSServiceRef_t *DNSServiceRef;

typedef void (DNSSD_API *DNSServiceRegisterReply)(
    DNSServiceRef sdRef,
    DNSServiceFlags flags,
    DNSServiceErrorType errorCode,
    const char *name,
    const char *regtype,
    const char *domain,
    void *context
);

typedef struct _TXTRecordRef_t {
    uint8_t *buf;
    uint16_t len;
    uint16_t cap;
    int owned;
} TXTRecordRef;

DNSSD_EXPORT void DNSSD_API TXTRecordCreate(TXTRecordRef *txtRecord, uint16_t bufferLen, void *buffer);
DNSSD_EXPORT DNSServiceErrorType DNSSD_API TXTRecordSetValue(TXTRecordRef *txtRecord, const char *key, uint8_t valueSize, const void *value);
DNSSD_EXPORT uint16_t DNSSD_API TXTRecordGetLength(const TXTRecordRef *txtRecord);
DNSSD_EXPORT const void * DNSSD_API TXTRecordGetBytesPtr(const TXTRecordRef *txtRecord);
DNSSD_EXPORT void DNSSD_API TXTRecordDeallocate(TXTRecordRef *txtRecord);

DNSSD_EXPORT DNSServiceErrorType DNSSD_API DNSServiceRegister(
    DNSServiceRef *sdRef,
    DNSServiceFlags flags,
    uint32_t interfaceIndex,
    const char *name,
    const char *regtype,
    const char *domain,
    const char *host,
    uint16_t port,
    uint16_t txtLen,
    const void *txtRecord,
    DNSServiceRegisterReply callBack,
    void *context
);

DNSSD_EXPORT void DNSSD_API DNSServiceRefDeallocate(DNSServiceRef sdRef);

/* Resolucion mDNS de servicio DACP del iPhone (para Play/Pausa/Siguiente/Anterior) */
int mdns_resolve_dacp(const char *dacp_id, char *out_ip, int ip_cap, uint16_t *out_port);
void mdns_invalidate_dacp(const char *dacp_id);

#ifdef __cplusplus
}
#endif

#endif
'@

# ----------------------------------------------------------
# 3) src/mdns_shim.c
# ----------------------------------------------------------
$mdnsShimC = @'
#define _WIN32_WINNT 0x0600
#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
#include <windows.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>

#include "dns_sd.h"

#define MAX_SERVICES 8
#define MAX_LOCAL_IPS 16
#define MDNS_PORT 5353
#define MDNS_GROUP "224.0.0.251"

typedef struct {
    int active;
    char name[128];
    char regtype[64];
    uint16_t host_port;
    uint8_t *txt;
    uint16_t txt_len;
} mdns_service_t;

struct _DNSServiceRef_t {
    int slot;
};

static CRITICAL_SECTION g_lock;
static volatile LONG g_lock_init = 0;
static mdns_service_t g_services[MAX_SERVICES];
static HANDLE g_thread = NULL;
static volatile LONG g_running = 0;
static char g_hostname[128] = "airplay-pc";

/* Cache de servicios _dacp vistos por multicast (evita fallos en los primeros cambios de volumen) */
typedef struct {
    char id[64];
    char ip[64];
    uint16_t port;
    ULONGLONG ts_ms;
} dacp_snoop_entry_t;

#define MAX_DACP_SNOOP 4
static dacp_snoop_entry_t g_snoop_dacp[MAX_DACP_SNOOP];

static void snoop_dacp_store_locked(const char *id, const char *ip, uint16_t port) {
    if (!ip || !ip[0] || port == 0) return;
    ULONGLONG now = GetTickCount64();
    int slot = -1;
    int oldest = 0;
    ULONGLONG oldest_ts = (ULONGLONG)-1;
    for (int i = 0; i < MAX_DACP_SNOOP; i++) {
        if (g_snoop_dacp[i].port == 0) {
            if (slot < 0) slot = i;
        } else {
            if (id && id[0] && strcmp(g_snoop_dacp[i].id, id) == 0) {
                slot = i;
                break;
            }
            if (g_snoop_dacp[i].ts_ms < oldest_ts) {
                oldest_ts = g_snoop_dacp[i].ts_ms;
                oldest = i;
            }
        }
    }
    if (slot < 0) slot = oldest;
    snprintf(g_snoop_dacp[slot].id, sizeof(g_snoop_dacp[slot].id), "%s", (id && id[0]) ? id : "");
    snprintf(g_snoop_dacp[slot].ip, sizeof(g_snoop_dacp[slot].ip), "%s", ip);
    g_snoop_dacp[slot].port = port;
    g_snoop_dacp[slot].ts_ms = now;
}

static int snoop_dacp_find_locked(const char *lowered_id, char *out_ip, int ip_cap, uint16_t *out_port) {
    ULONGLONG now = GetTickCount64();
    for (int i = 0; i < MAX_DACP_SNOOP; i++) {
        if (g_snoop_dacp[i].port == 0 || g_snoop_dacp[i].ip[0] == '\0') continue;
        if (now - g_snoop_dacp[i].ts_ms > 120000) continue;
        if (!lowered_id || lowered_id[0] == '\0' ||
            strcmp(g_snoop_dacp[i].id, lowered_id) == 0 ||
            (g_snoop_dacp[i].id[0] != '\0' && strstr(g_snoop_dacp[i].id, lowered_id) != NULL)) {
            if (out_ip && ip_cap > 0) snprintf(out_ip, (size_t)ip_cap, "%s", g_snoop_dacp[i].ip);
            if (out_port) *out_port = g_snoop_dacp[i].port;
            return 1;
        }
    }
    return 0;
}

static void ensure_lock(void) {
    if (InterlockedCompareExchange(&g_lock_init, 1, 0) == 0) {
        InitializeCriticalSection(&g_lock);
        InterlockedExchange(&g_lock_init, 2);
    } else {
        while (g_lock_init < 2) Sleep(1);
    }
}

static void init_hostname(void) {
    char buf[128] = {0};
    if (gethostname(buf, sizeof(buf) - 1) == 0 && buf[0] != '\0') {
        char *dot = strchr(buf, '.');
        if (dot) *dot = '\0';
        size_t i;
        for (i = 0; buf[i] && i < sizeof(g_hostname) - 5; i++) {
            g_hostname[i] = (char)tolower((unsigned char)buf[i]);
        }
        memcpy(g_hostname + i, "-ap", 4);
    }
}

static int get_local_ipv4s(uint32_t *out_ips, int max_ips) {
    ULONG buflen = 16384;
    PIP_ADAPTER_ADDRESSES addrs = (PIP_ADAPTER_ADDRESSES)malloc(buflen);
    if (!addrs) return 0;

    ULONG ret = GetAdaptersAddresses(AF_INET, GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER, NULL, addrs, &buflen);
    if (ret == ERROR_BUFFER_OVERFLOW) {
        free(addrs);
        addrs = (PIP_ADAPTER_ADDRESSES)malloc(buflen);
        if (!addrs) return 0;
        ret = GetAdaptersAddresses(AF_INET, GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER, NULL, addrs, &buflen);
    }

    int count = 0;
    if (ret == NO_ERROR) {
        for (PIP_ADAPTER_ADDRESSES a = addrs; a && count < max_ips; a = a->Next) {
            if (a->OperStatus != IfOperStatusUp) continue;
            if (a->IfType == IF_TYPE_SOFTWARE_LOOPBACK || a->IfType == IF_TYPE_TUNNEL) continue;
            for (PIP_ADAPTER_UNICAST_ADDRESS u = a->FirstUnicastAddress; u && count < max_ips; u = u->Next) {
                if (u->Address.lpSockaddr && u->Address.lpSockaddr->sa_family == AF_INET) {
                    struct sockaddr_in *sin = (struct sockaddr_in *)u->Address.lpSockaddr;
                    uint32_t ip = sin->sin_addr.s_addr;
                    uint8_t b0 = (uint8_t)(ip & 0xFF);
                    uint8_t b1 = (uint8_t)((ip >> 8) & 0xFF);
                    if (b0 == 127 || b0 == 0 || (b0 == 169 && b1 == 254)) continue;
                    out_ips[count++] = ip;
                }
            }
        }
    }
    free(addrs);
    return count;
}

static int put_u16(uint8_t *buf, int *pos, int cap, uint16_t v) {
    if (*pos + 2 > cap) return -1;
    buf[(*pos)++] = (uint8_t)((v >> 8) & 0xFF);
    buf[(*pos)++] = (uint8_t)(v & 0xFF);
    return 0;
}

static int put_u32(uint8_t *buf, int *pos, int cap, uint32_t v) {
    if (*pos + 4 > cap) return -1;
    buf[(*pos)++] = (uint8_t)((v >> 24) & 0xFF);
    buf[(*pos)++] = (uint8_t)((v >> 16) & 0xFF);
    buf[(*pos)++] = (uint8_t)((v >> 8) & 0xFF);
    buf[(*pos)++] = (uint8_t)(v & 0xFF);
    return 0;
}

static int put_label(uint8_t *buf, int *pos, int cap, const char *label, size_t len) {
    if (len == 0 || len > 63 || *pos + 1 + (int)len > cap) return -1;
    buf[(*pos)++] = (uint8_t)len;
    memcpy(buf + *pos, label, len);
    *pos += (int)len;
    return 0;
}

static int put_dotted(uint8_t *buf, int *pos, int cap, const char *str) {
    const char *p = str;
    while (*p) {
        const char *dot = strchr(p, '.');
        size_t len = dot ? (size_t)(dot - p) : strlen(p);
        if (len > 0) {
            if (put_label(buf, pos, cap, p, len) != 0) return -1;
        }
        if (!dot) break;
        p = dot + 1;
    }
    return 0;
}

static int put_service_type(uint8_t *buf, int *pos, int cap, const char *regtype) {
    if (put_dotted(buf, pos, cap, regtype) != 0) return -1;
    if (put_label(buf, pos, cap, "local", 5) != 0) return -1;
    if (*pos + 1 > cap) return -1;
    buf[(*pos)++] = 0x00;
    return 0;
}

static int put_service_instance(uint8_t *buf, int *pos, int cap, const char *instance, const char *regtype) {
    if (put_label(buf, pos, cap, instance, strlen(instance)) != 0) return -1;
    return put_service_type(buf, pos, cap, regtype);
}

static int put_host_fqdn(uint8_t *buf, int *pos, int cap) {
    if (put_label(buf, pos, cap, g_hostname, strlen(g_hostname)) != 0) return -1;
    if (put_label(buf, pos, cap, "local", 5) != 0) return -1;
    if (*pos + 1 > cap) return -1;
    buf[(*pos)++] = 0x00;
    return 0;
}

static int dns_decode_name(const uint8_t *pkt, int len, int pos, char *out, int out_cap) {
    int orig_next = -1;
    int jumps = 0;
    int opos = 0;
    if (out && out_cap > 0) out[0] = '\0';

    while (pos < len && jumps < 16) {
        uint8_t b = pkt[pos];
        if (b == 0) {
            if (orig_next < 0) orig_next = pos + 1;
            break;
        }
        if ((b & 0xC0) == 0xC0) {
            if (pos + 1 >= len) return -1;
            if (orig_next < 0) orig_next = pos + 2;
            int ptr = ((b & 0x3F) << 8) | pkt[pos + 1];
            if (ptr >= len) return -1;
            pos = ptr;
            jumps++;
            continue;
        }
        pos++;
        if (pos + b > len) return -1;
        if (out && opos > 0 && opos < out_cap - 1) out[opos++] = '.';
        for (int i = 0; i < b; i++) {
            if (out && opos < out_cap - 1) out[opos++] = (char)tolower(pkt[pos + i]);
        }
        pos += b;
    }
    if (out && out_cap > 0) out[opos] = '\0';
    return orig_next;
}

static int parse_dacp_response(const uint8_t *pkt, int len, const struct sockaddr_in *from,
                               const char *want_substr, char *out_ip, int ip_cap, uint16_t *out_port,
                               char *out_id, int id_cap) {
    if (out_id && id_cap > 0) out_id[0] = '\0';
    if (len < 12) return 0;
    if ((pkt[2] & 0x80) == 0) return 0; /* Solo respuestas */

    int qd = (pkt[4] << 8) | pkt[5];
    int an = (pkt[6] << 8) | pkt[7];
    int ns = (pkt[8] << 8) | pkt[9];
    int ar = (pkt[10] << 8) | pkt[11];

    int pos = 12;
    char name[256];
    for (int i = 0; i < qd; i++) {
        pos = dns_decode_name(pkt, len, pos, name, sizeof(name));
        if (pos < 0 || pos + 4 > len) return 0;
        pos += 4;
    }

    int rr_start = pos;
    int total_rr = an + ns + ar;
    uint16_t found_port = 0;
    char srv_target[256] = {0};
    char found_id[64] = {0};

    /* Pasada 1: localizar registro SRV de _dacp y su host destino */
    for (int i = 0; i < total_rr; i++) {
        pos = dns_decode_name(pkt, len, pos, name, sizeof(name));
        if (pos < 0 || pos + 10 > len) break;
        uint16_t rtype = (uint16_t)((pkt[pos] << 8) | pkt[pos + 1]);
        uint16_t rdlen = (uint16_t)((pkt[pos + 8] << 8) | pkt[pos + 9]);
        pos += 10;
        if (pos + rdlen > len) break;

        if (rtype == 33 && rdlen >= 6) {
            if (strstr(name, "_dacp") != NULL &&
                (!want_substr || want_substr[0] == '\0' || strstr(name, want_substr) != NULL)) {
                found_port = (uint16_t)((pkt[pos + 4] << 8) | pkt[pos + 5]);
                dns_decode_name(pkt, len, pos + 6, srv_target, sizeof(srv_target));
                const char *p_ctrl = strstr(name, "itunes_ctrl_");
                if (p_ctrl) {
                    p_ctrl += 12;
                    const char *dot = strchr(p_ctrl, '.');
                    size_t idlen = dot ? (size_t)(dot - p_ctrl) : strlen(p_ctrl);
                    if (idlen >= sizeof(found_id)) idlen = sizeof(found_id) - 1;
                    memcpy(found_id, p_ctrl, idlen);
                    found_id[idlen] = '\0';
                } else {
                    const char *dot = strchr(name, '.');
                    size_t idlen = dot ? (size_t)(dot - name) : strlen(name);
                    if (idlen >= sizeof(found_id)) idlen = sizeof(found_id) - 1;
                    memcpy(found_id, name, idlen);
                    found_id[idlen] = '\0';
                }
                break;
            }
        }
        pos += rdlen;
    }

    if (found_port == 0) return 0;

    /* Pasada 2: buscar registro A que coincida con srv_target; si no, usar IP emisora */
    char found_ip[64] = {0};
    pos = rr_start;
    for (int i = 0; i < total_rr; i++) {
        pos = dns_decode_name(pkt, len, pos, name, sizeof(name));
        if (pos < 0 || pos + 10 > len) break;
        uint16_t rtype = (uint16_t)((pkt[pos] << 8) | pkt[pos + 1]);
        uint16_t rdlen = (uint16_t)((pkt[pos + 8] << 8) | pkt[pos + 9]);
        pos += 10;
        if (pos + rdlen > len) break;

        if (rtype == 1 && rdlen == 4 && srv_target[0] != '\0' && strcmp(name, srv_target) == 0) {
            snprintf(found_ip, sizeof(found_ip), "%u.%u.%u.%u",
                     pkt[pos], pkt[pos + 1], pkt[pos + 2], pkt[pos + 3]);
            break;
        }
        pos += rdlen;
    }

    if (found_ip[0] == '\0' && from) {
        inet_ntop(AF_INET, &from->sin_addr, found_ip, sizeof(found_ip));
    }
    if (found_ip[0] == '\0') return 0;

    if (out_ip && ip_cap > 0) snprintf(out_ip, (size_t)ip_cap, "%s", found_ip);
    if (out_port) *out_port = found_port;
    if (out_id && id_cap > 0) snprintf(out_id, (size_t)id_cap, "%s", found_id);
    return 1;
}
static int build_service_response(uint8_t *pkt, int cap, const mdns_service_t *svc, uint32_t ip_net, uint32_t ttl) {
    memset(pkt, 0, 12);
    pkt[2] = 0x84;
    pkt[3] = 0x00;
    uint16_t ancount = 4;
    pkt[6] = (uint8_t)((ancount >> 8) & 0xFF);
    pkt[7] = (uint8_t)(ancount & 0xFF);

    int pos = 12;

    if (put_service_type(pkt, &pos, cap, svc->regtype) != 0) return -1;
    if (put_u16(pkt, &pos, cap, 12) != 0) return -1;
    if (put_u16(pkt, &pos, cap, 0x0001) != 0) return -1;
    if (put_u32(pkt, &pos, cap, ttl) != 0) return -1;
    int rdl_pos = pos;
    if (put_u16(pkt, &pos, cap, 0) != 0) return -1;
    int rdata_start = pos;
    if (put_service_instance(pkt, &pos, cap, svc->name, svc->regtype) != 0) return -1;
    uint16_t rdl = (uint16_t)(pos - rdata_start);
    pkt[rdl_pos] = (uint8_t)(rdl >> 8);
    pkt[rdl_pos + 1] = (uint8_t)(rdl & 0xFF);

    if (put_service_instance(pkt, &pos, cap, svc->name, svc->regtype) != 0) return -1;
    if (put_u16(pkt, &pos, cap, 33) != 0) return -1;
    if (put_u16(pkt, &pos, cap, 0x8001) != 0) return -1;
    if (put_u32(pkt, &pos, cap, ttl) != 0) return -1;
    rdl_pos = pos;
    if (put_u16(pkt, &pos, cap, 0) != 0) return -1;
    rdata_start = pos;
    if (put_u16(pkt, &pos, cap, 0) != 0) return -1;
    if (put_u16(pkt, &pos, cap, 0) != 0) return -1;
    if (put_u16(pkt, &pos, cap, svc->host_port) != 0) return -1;
    if (put_host_fqdn(pkt, &pos, cap) != 0) return -1;
    rdl = (uint16_t)(pos - rdata_start);
    pkt[rdl_pos] = (uint8_t)(rdl >> 8);
    pkt[rdl_pos + 1] = (uint8_t)(rdl & 0xFF);

    if (put_service_instance(pkt, &pos, cap, svc->name, svc->regtype) != 0) return -1;
    if (put_u16(pkt, &pos, cap, 16) != 0) return -1;
    if (put_u16(pkt, &pos, cap, 0x8001) != 0) return -1;
    if (put_u32(pkt, &pos, cap, ttl) != 0) return -1;
    uint16_t tlen = (svc->txt && svc->txt_len > 0) ? svc->txt_len : 1;
    if (put_u16(pkt, &pos, cap, tlen) != 0) return -1;
    if (pos + tlen > cap) return -1;
    if (svc->txt && svc->txt_len > 0) {
        memcpy(pkt + pos, svc->txt, svc->txt_len);
    } else {
        pkt[pos] = 0x00;
    }
    pos += tlen;

    if (put_host_fqdn(pkt, &pos, cap) != 0) return -1;
    if (put_u16(pkt, &pos, cap, 1) != 0) return -1;
    if (put_u16(pkt, &pos, cap, 0x8001) != 0) return -1;
    if (put_u32(pkt, &pos, cap, ttl) != 0) return -1;
    if (put_u16(pkt, &pos, cap, 4) != 0) return -1;
    if (pos + 4 > cap) return -1;
    memcpy(pkt + pos, &ip_net, 4);
    pos += 4;

    return pos;
}

static void send_all_announcements(SOCKET sock, const struct sockaddr_in *unicast_target, uint32_t ttl) {
    uint32_t ips[MAX_LOCAL_IPS];
    int ip_count = get_local_ipv4s(ips, MAX_LOCAL_IPS);
    if (ip_count <= 0) return;

    struct sockaddr_in mcast;
    memset(&mcast, 0, sizeof(mcast));
    mcast.sin_family = AF_INET;
    mcast.sin_port = htons(MDNS_PORT);
    inet_pton(AF_INET, MDNS_GROUP, &mcast.sin_addr);

    uint8_t pkt[1400];

    EnterCriticalSection(&g_lock);
    for (int s = 0; s < MAX_SERVICES; s++) {
        if (!g_services[s].active) continue;
        for (int i = 0; i < ip_count; i++) {
            int len = build_service_response(pkt, sizeof(pkt), &g_services[s], ips[i], ttl);
            if (len <= 0) continue;

            struct in_addr if_addr;
            if_addr.s_addr = ips[i];
            setsockopt(sock, IPPROTO_IP, IP_MULTICAST_IF, (const char *)&if_addr, sizeof(if_addr));
            sendto(sock, (const char *)pkt, len, 0, (const struct sockaddr *)&mcast, sizeof(mcast));

            if (unicast_target) {
                if ((ips[i] & 0x00FFFFFF) == (unicast_target->sin_addr.s_addr & 0x00FFFFFF)) {
                    sendto(sock, (const char *)pkt, len, 0, (const struct sockaddr *)unicast_target, sizeof(*unicast_target));
                }
            }
        }
    }
    LeaveCriticalSection(&g_lock);
}

static int query_matches_us(const uint8_t *pkt, int len) {
    if (len < 12) return 0;
    if ((pkt[2] & 0x80) != 0) return 0;

    char lowered[1500];
    int n = (len < (int)sizeof(lowered) - 1) ? len : (int)sizeof(lowered) - 1;
    for (int i = 0; i < n; i++) {
        uint8_t c = pkt[i];
        lowered[i] = (c >= 32 && c < 127) ? (char)tolower(c) : '.';
    }
    lowered[n] = '\0';

    if (strstr(lowered, "_airplay") != NULL) return 1;
    if (strstr(lowered, "_raop") != NULL) return 1;
    if (strstr(lowered, "_services") != NULL) return 1;
    if (g_hostname[0] != '\0' && strstr(lowered, g_hostname) != NULL) return 1;
    return 0;
}

static DWORD WINAPI mdns_thread_proc(LPVOID arg) {
    (void)arg;
    init_hostname();

    SOCKET sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (sock == INVALID_SOCKET) {
        fprintf(stderr, "[mDNS] Error al crear socket UDP (%d)\n", WSAGetLastError());
        return 1;
    }

    BOOL reuse = TRUE;
    setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, (const char *)&reuse, sizeof(reuse));

    struct sockaddr_in bind_addr;
    memset(&bind_addr, 0, sizeof(bind_addr));
    bind_addr.sin_family = AF_INET;
    bind_addr.sin_port = htons(MDNS_PORT);
    bind_addr.sin_addr.s_addr = htonl(INADDR_ANY);

    if (bind(sock, (const struct sockaddr *)&bind_addr, sizeof(bind_addr)) != 0) {
        fprintf(stderr, "[mDNS] Aviso: bind puerto 5353 fallo (%d), usando puerto efimero\n", WSAGetLastError());
    }

    int ttl_val = 255;
    setsockopt(sock, IPPROTO_IP, IP_MULTICAST_TTL, (const char *)&ttl_val, sizeof(ttl_val));
    BOOL loop = TRUE;
    setsockopt(sock, IPPROTO_IP, IP_MULTICAST_LOOP, (const char *)&loop, sizeof(loop));

    uint32_t ips[MAX_LOCAL_IPS];
    int ip_count = get_local_ipv4s(ips, MAX_LOCAL_IPS);
    for (int i = 0; i < ip_count; i++) {
        struct ip_mreq mreq;
        inet_pton(AF_INET, MDNS_GROUP, &mreq.imr_multiaddr);
        mreq.imr_interface.s_addr = ips[i];
        setsockopt(sock, IPPROTO_IP, IP_ADD_MEMBERSHIP, (const char *)&mreq, sizeof(mreq));
    }

    DWORD rcv_timeout = 250;
    setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, (const char *)&rcv_timeout, sizeof(rcv_timeout));

    for (int b = 0; b < 3 && g_running; b++) {
        send_all_announcements(sock, NULL, 120);
        Sleep(350);
    }

    ULONGLONG last_periodic = GetTickCount64();
    ULONGLONG last_reply = 0;
    uint8_t rbuf[1500];

    while (g_running) {
        struct sockaddr_in from;
        int fromlen = sizeof(from);
        int n = recvfrom(sock, (char *)rbuf, sizeof(rbuf), 0, (struct sockaddr *)&from, &fromlen);
        ULONGLONG now = GetTickCount64();

        if (n > 12) {
            if ((rbuf[2] & 0x80) != 0) {
                char dip[64] = {0};
                char did[64] = {0};
                uint16_t dport = 0;
                if (parse_dacp_response(rbuf, n, &from, NULL, dip, sizeof(dip), &dport, did, sizeof(did))) {
                    EnterCriticalSection(&g_lock);
                    snoop_dacp_store_locked(did, dip, dport);
                    LeaveCriticalSection(&g_lock);
                }            } else if (query_matches_us(rbuf, n)) {
                if (now - last_reply >= 150) {
                    send_all_announcements(sock, &from, 120);
                    last_reply = now;
                }
            }
        }

        if (now - last_periodic >= 4000) {
            send_all_announcements(sock, NULL, 120);
            last_periodic = now;
        }
    }

    send_all_announcements(sock, NULL, 0);
    closesocket(sock);
    return 0;
}

void mdns_invalidate_dacp(const char *dacp_id) {
    ensure_lock();
    char lowered_id[64] = {0};
    if (dacp_id) {
        size_t k = 0;
        for (; dacp_id[k] && k < sizeof(lowered_id) - 1; k++) {
            lowered_id[k] = (char)tolower((unsigned char)dacp_id[k]);
        }
        lowered_id[k] = '\0';
    }
    EnterCriticalSection(&g_lock);
    for (int i = 0; i < MAX_DACP_SNOOP; i++) {
        if (!lowered_id[0] || strcmp(g_snoop_dacp[i].id, lowered_id) == 0) {
            memset(&g_snoop_dacp[i], 0, sizeof(g_snoop_dacp[i]));
        }
    }
    LeaveCriticalSection(&g_lock);
}

int mdns_resolve_dacp(const char *dacp_id, char *out_ip, int ip_cap, uint16_t *out_port) {
    if (!dacp_id || dacp_id[0] == '\0' || !out_ip || !out_port) return 0;

    char lowered_id[64];
    size_t k = 0;
    for (; dacp_id[k] && k < sizeof(lowered_id) - 1; k++) {
        lowered_id[k] = (char)tolower((unsigned char)dacp_id[k]);
    }
    lowered_id[k] = '\0';

    ensure_lock();
    EnterCriticalSection(&g_lock);
    int cached = snoop_dacp_find_locked(lowered_id, out_ip, ip_cap, out_port);
    LeaveCriticalSection(&g_lock);
    if (cached) return 1;

    char inst[96];
    snprintf(inst, sizeof(inst), "iTunes_Ctrl_%s", dacp_id);

    uint8_t qpkt[256];
    memset(qpkt, 0, sizeof(qpkt));
    qpkt[4] = 0x00; qpkt[5] = 0x01;
    int pos = 12;
    if (put_service_instance(qpkt, &pos, sizeof(qpkt), inst, "_dacp._tcp") != 0) return 0;
    if (put_u16(qpkt, &pos, sizeof(qpkt), 33) != 0) return 0;     /* QTYPE = SRV */
    if (put_u16(qpkt, &pos, sizeof(qpkt), 0x8001) != 0) return 0; /* QCLASS = IN + QU */

    uint8_t qpkt_ptr[128];
    memset(qpkt_ptr, 0, sizeof(qpkt_ptr));
    qpkt_ptr[4] = 0x00; qpkt_ptr[5] = 0x01;
    int pos_ptr = 12;
    int has_ptr = (put_service_type(qpkt_ptr, &pos_ptr, sizeof(qpkt_ptr), "_dacp._tcp") == 0 &&
                   put_u16(qpkt_ptr, &pos_ptr, sizeof(qpkt_ptr), 12) == 0 &&
                   put_u16(qpkt_ptr, &pos_ptr, sizeof(qpkt_ptr), 0x8001) == 0);

    SOCKET sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (sock == INVALID_SOCKET) return 0;

    int ttl_val = 255;
    setsockopt(sock, IPPROTO_IP, IP_MULTICAST_TTL, (const char *)&ttl_val, sizeof(ttl_val));
    DWORD tv = 260;
    setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, (const char *)&tv, sizeof(tv));

    struct sockaddr_in mcast;
    memset(&mcast, 0, sizeof(mcast));
    mcast.sin_family = AF_INET;
    mcast.sin_port = htons(MDNS_PORT);
    inet_pton(AF_INET, MDNS_GROUP, &mcast.sin_addr);

    uint32_t ips[MAX_LOCAL_IPS];
    int ip_count = get_local_ipv4s(ips, MAX_LOCAL_IPS);

    uint8_t rbuf[1500];
    int found = 0;

    for (int attempt = 0; attempt < 3 && !found; attempt++) {
        uint8_t qclass_hi = (attempt == 0) ? 0x80 : 0x00; /* QU en intento 0, QM multicast en 1 y 2 */
        qpkt[pos - 2] = qclass_hi;
        if (has_ptr) qpkt_ptr[pos_ptr - 2] = qclass_hi;

        for (int i = 0; i < ip_count; i++) {
            struct in_addr if_addr;
            if_addr.s_addr = ips[i];
            setsockopt(sock, IPPROTO_IP, IP_MULTICAST_IF, (const char *)&if_addr, sizeof(if_addr));
            sendto(sock, (const char *)qpkt, pos, 0, (const struct sockaddr *)&mcast, sizeof(mcast));
            if (has_ptr) {
                sendto(sock, (const char *)qpkt_ptr, pos_ptr, 0, (const struct sockaddr *)&mcast, sizeof(mcast));
            }
        }

        ULONGLONG t0 = GetTickCount64();
        while (GetTickCount64() - t0 < 360) {
            struct sockaddr_in from;
            int fromlen = sizeof(from);
            int n = recvfrom(sock, (char *)rbuf, sizeof(rbuf), 0, (struct sockaddr *)&from, &fromlen);
            if (n > 12) {
                char fid[64] = {0};
                if (parse_dacp_response(rbuf, n, &from, lowered_id, out_ip, ip_cap, out_port, fid, sizeof(fid))) {
                    EnterCriticalSection(&g_lock);
                    snoop_dacp_store_locked(fid[0] ? fid : lowered_id, out_ip, *out_port);
                    LeaveCriticalSection(&g_lock);
                    found = 1;
                    break;
                }
            }
            EnterCriticalSection(&g_lock);
            found = snoop_dacp_find_locked(lowered_id, out_ip, ip_cap, out_port);
            LeaveCriticalSection(&g_lock);
            if (found) break;
        }
    }

    closesocket(sock);
    return found;
}
DNSSD_EXPORT void DNSSD_API TXTRecordCreate(TXTRecordRef *txtRecord, uint16_t bufferLen, void *buffer) {
    if (!txtRecord) return;
    txtRecord->len = 0;
    if (buffer && bufferLen > 0) {
        txtRecord->buf = (uint8_t *)buffer;
        txtRecord->cap = bufferLen;
        txtRecord->owned = 0;
    } else {
        txtRecord->cap = 512;
        txtRecord->buf = (uint8_t *)malloc(txtRecord->cap);
        txtRecord->owned = 1;
    }
}

DNSSD_EXPORT DNSServiceErrorType DNSSD_API TXTRecordSetValue(
    TXTRecordRef *txtRecord,
    const char *key,
    uint8_t valueSize,
    const void *value
) {
    if (!txtRecord || !key) return kDNSServiceErr_BadParam;
    size_t klen = strlen(key);
    size_t entry_len = klen + (value ? (1 + valueSize) : 0);
    if (entry_len > 255) return kDNSServiceErr_BadParam;

    if ((size_t)txtRecord->len + 1 + entry_len > txtRecord->cap) {
        if (!txtRecord->owned) return kDNSServiceErr_NoMemory;
        uint16_t new_cap = (uint16_t)(txtRecord->cap * 2 + entry_len + 16);
        uint8_t *nb = (uint8_t *)realloc(txtRecord->buf, new_cap);
        if (!nb) return kDNSServiceErr_NoMemory;
        txtRecord->buf = nb;
        txtRecord->cap = new_cap;
    }

    uint8_t *dst = txtRecord->buf + txtRecord->len;
    *dst++ = (uint8_t)entry_len;
    memcpy(dst, key, klen);
    dst += klen;
    if (value) {
        *dst++ = '=';
        if (valueSize > 0) memcpy(dst, value, valueSize);
    }
    txtRecord->len = (uint16_t)(txtRecord->len + 1 + entry_len);
    return kDNSServiceErr_NoError;
}

DNSSD_EXPORT uint16_t DNSSD_API TXTRecordGetLength(const TXTRecordRef *txtRecord) {
    return txtRecord ? txtRecord->len : 0;
}

DNSSD_EXPORT const void * DNSSD_API TXTRecordGetBytesPtr(const TXTRecordRef *txtRecord) {
    return txtRecord ? txtRecord->buf : NULL;
}

DNSSD_EXPORT void DNSSD_API TXTRecordDeallocate(TXTRecordRef *txtRecord) {
    if (!txtRecord) return;
    if (txtRecord->owned && txtRecord->buf) {
        free(txtRecord->buf);
    }
    txtRecord->buf = NULL;
    txtRecord->len = 0;
    txtRecord->cap = 0;
    txtRecord->owned = 0;
}

DNSSD_EXPORT DNSServiceErrorType DNSSD_API DNSServiceRegister(
    DNSServiceRef *sdRef,
    DNSServiceFlags flags,
    uint32_t interfaceIndex,
    const char *name,
    const char *regtype,
    const char *domain,
    const char *host,
    uint16_t port,
    uint16_t txtLen,
    const void *txtRecord,
    DNSServiceRegisterReply callBack,
    void *context
) {
    (void)flags; (void)interfaceIndex; (void)domain; (void)host;
    if (!sdRef || !name || !regtype) return kDNSServiceErr_BadParam;

    ensure_lock();
    EnterCriticalSection(&g_lock);

    int slot = -1;
    for (int i = 0; i < MAX_SERVICES; i++) {
        if (!g_services[i].active) { slot = i; break; }
    }
    if (slot < 0) {
        LeaveCriticalSection(&g_lock);
        return kDNSServiceErr_NoMemory;
    }

    mdns_service_t *svc = &g_services[slot];
    memset(svc, 0, sizeof(*svc));
    svc->active = 1;
    snprintf(svc->name, sizeof(svc->name), "%s", name);
    snprintf(svc->regtype, sizeof(svc->regtype), "%s", regtype);
    size_t rlen = strlen(svc->regtype);
    while (rlen > 0 && svc->regtype[rlen - 1] == '.') {
        svc->regtype[--rlen] = '\0';
    }
    svc->host_port = ntohs(port);
    if (txtRecord && txtLen > 0) {
        svc->txt = (uint8_t *)malloc(txtLen);
        if (svc->txt) {
            memcpy(svc->txt, txtRecord, txtLen);
            svc->txt_len = txtLen;
        }
    }

    if (InterlockedCompareExchange(&g_running, 1, 0) == 0) {
        g_thread = CreateThread(NULL, 0, mdns_thread_proc, NULL, 0, NULL);
    }

    LeaveCriticalSection(&g_lock);

    DNSServiceRef ref = (DNSServiceRef)calloc(1, sizeof(struct _DNSServiceRef_t));
    if (!ref) return kDNSServiceErr_NoMemory;
    ref->slot = slot;
    *sdRef = ref;

    printf("[mDNS] Servicio anunciado: %s.%s.local (puerto %u)\n", svc->name, svc->regtype, (unsigned)svc->host_port);
    fflush(stdout);

    if (callBack) {
        callBack(ref, 0, kDNSServiceErr_NoError, svc->name, svc->regtype, "local.", context);
    }
    return kDNSServiceErr_NoError;
}

DNSSD_EXPORT void DNSSD_API DNSServiceRefDeallocate(DNSServiceRef sdRef) {
    if (!sdRef) return;
    ensure_lock();
    EnterCriticalSection(&g_lock);

    int slot = sdRef->slot;
    if (slot >= 0 && slot < MAX_SERVICES && g_services[slot].active) {
        free(g_services[slot].txt);
        memset(&g_services[slot], 0, sizeof(g_services[slot]));
    }

    int any_active = 0;
    for (int i = 0; i < MAX_SERVICES; i++) {
        if (g_services[i].active) { any_active = 1; break; }
    }

    HANDLE th = NULL;
    if (!any_active && InterlockedCompareExchange(&g_running, 0, 1) == 1) {
        th = g_thread;
        g_thread = NULL;
    }
    LeaveCriticalSection(&g_lock);

    if (th) {
        WaitForSingleObject(th, 1500);
        CloseHandle(th);
    }
    free(sdRef);
}
'@

# ----------------------------------------------------------
# 3b) src/smtc_bridge.h & src/smtc_bridge.cpp (SMTC Windows 11 + teclas multimedia)
# ----------------------------------------------------------
$smtcH = @'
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
'@

$smtcCpp = @'
#ifdef _WIN32_WINNT
#undef _WIN32_WINNT
#endif
#define _WIN32_WINNT 0x0A00
#ifndef NTDDI_VERSION
#define NTDDI_VERSION 0x0A000000
#endif

#include <windows.h>
#include <objbase.h>
#include <objidl.h>
#include <shlobj.h>
#include <propsys.h>
#include <gdiplus.h>
#include <roapi.h>
#include <winstring.h>
#include <windows.media.h>
#include <windows.storage.streams.h>
#include <systemmediatransportcontrolsinterop.h>

#include <string>
#include <vector>
#include <string.h>
#include <stdio.h>

#include "resource.h"
#include "smtc_bridge.h"

using namespace ABI::Windows::Media;
using namespace ABI::Windows::Storage::Streams;

using SmtcBtnHandlerIface = __FITypedEventHandler_2_Windows__CMedia__CSystemMediaTransportControls_Windows__CMedia__CSystemMediaTransportControlsButtonPressedEventArgs;

template <typename T> struct SmtcInvokeTraits;
template <typename C, typename S, typename A>
struct SmtcInvokeTraits<HRESULT (STDMETHODCALLTYPE C::*)(S, A)> {
    using SenderT = S;
    using ArgsT = A;
};

static const GUID kIID_IAgileObject = { 0x94ea2b94, 0xe9cc, 0x49e0, { 0xc0, 0xff, 0xee, 0x64, 0xca, 0x8f, 0x5b, 0x90 } };
static const GUID kIID_IPropertyStore = { 0x886d8eeb, 0x8cf2, 0x4446, { 0x8d, 0x02, 0xcd, 0xba, 0x1d, 0xbd, 0xcf, 0x99 } };
static const GUID kCLSID_ShellLink = { 0x00021401, 0x0000, 0x0000, { 0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
static const GUID kIID_IShellLinkW = { 0x000214f9, 0x0000, 0x0000, { 0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
static const GUID kIID_IPersistFile = { 0x0000010b, 0x0000, 0x0000, { 0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };
static const PROPERTYKEY kPKEY_AppUserModel_RelaunchCommand = { { 0x9F4C2855, 0x9F79, 0x4B39, { 0xA8, 0xD0, 0xE1, 0xD4, 0x2D, 0xE1, 0xD5, 0xF3 } }, 2 };
static const PROPERTYKEY kPKEY_AppUserModel_RelaunchIcon    = { { 0x9F4C2855, 0x9F79, 0x4B39, { 0xA8, 0xD0, 0xE1, 0xD4, 0x2D, 0xE1, 0xD5, 0xF3 } }, 3 };
static const PROPERTYKEY kPKEY_AppUserModel_RelaunchName    = { { 0x9F4C2855, 0x9F79, 0x4B39, { 0xA8, 0xD0, 0xE1, 0xD4, 0x2D, 0xE1, 0xD5, 0xF3 } }, 4 };
static const PROPERTYKEY kPKEY_AppUserModel_ID              = { { 0x9F4C2855, 0x9F79, 0x4B39, { 0xA8, 0xD0, 0xE1, 0xD4, 0x2D, 0xE1, 0xD5, 0xF3 } }, 5 };
static const wchar_t *kAirPlayAumid = L"brandown02.AirPlayReceiver";
static const wchar_t *kAirPlayDisplayName = L"AirPlay Receiver";

typedef HRESULT (WINAPI *PFN_SetCurrentProcessExplicitAppUserModelID)(PCWSTR);
typedef HRESULT (WINAPI *PFN_SHGetPropertyStoreForWindow)(HWND, REFIID, void **);

typedef HRESULT (WINAPI *PFN_RoInitialize)(RO_INIT_TYPE);
typedef void    (WINAPI *PFN_RoUninitialize)(void);
typedef HRESULT (WINAPI *PFN_RoGetActivationFactory)(HSTRING, REFIID, void **);
typedef HRESULT (WINAPI *PFN_WindowsCreateString)(const WCHAR *, UINT32, HSTRING *);
typedef HRESULT (WINAPI *PFN_WindowsDeleteString)(HSTRING);
typedef HRESULT (WINAPI *PFN_CreateRandomAccessStreamOverStream)(IStream *, int, REFIID, void **);

class SmtcButtonHandler : public SmtcBtnHandlerIface {
    volatile LONG m_ref;
    HWND m_hwnd;
    UINT m_msg;
public:
    SmtcButtonHandler(HWND hwnd, UINT msg) : m_ref(1), m_hwnd(hwnd), m_msg(msg) {}
    virtual ~SmtcButtonHandler() {}

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void **ppv) override {
        if (!ppv) return E_POINTER;
        *ppv = NULL;
        if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, __uuidof(SmtcBtnHandlerIface))) {
            *ppv = static_cast<SmtcBtnHandlerIface *>(this);
            AddRef();
            return S_OK;
        }
        if (IsEqualIID(riid, kIID_IAgileObject)) {
            *ppv = static_cast<IUnknown *>(this);
            AddRef();
            return S_OK;
        }
        return E_NOINTERFACE;
    }

    ULONG STDMETHODCALLTYPE AddRef() override {
        return (ULONG)InterlockedIncrement(&m_ref);
    }

    ULONG STDMETHODCALLTYPE Release() override {
        ULONG r = (ULONG)InterlockedDecrement(&m_ref);
        if (r == 0) delete this;
        return r;
    }

    HRESULT STDMETHODCALLTYPE Invoke(
        typename SmtcInvokeTraits<decltype(&SmtcBtnHandlerIface::Invoke)>::SenderT sender,
        typename SmtcInvokeTraits<decltype(&SmtcBtnHandlerIface::Invoke)>::ArgsT args
    ) override {
        (void)sender;
        if (args && m_hwnd) {
            SystemMediaTransportControlsButton btn;
            if (SUCCEEDED(args->get_Button(&btn))) {
                int cmd = 0;
                switch ((int)btn) {
                    case 0: cmd = SMTC_CMD_PLAY;  break; /* Play */
                    case 1: cmd = SMTC_CMD_PAUSE; break; /* Pause */
                    case 2: cmd = SMTC_CMD_STOP;  break; /* Stop */
                    case 6: cmd = SMTC_CMD_NEXT;  break; /* Next */
                    case 7: cmd = SMTC_CMD_PREV;  break; /* Previous */
                    default: break;
                }
                if (cmd != 0) {
                    PostMessageW(m_hwnd, m_msg, (WPARAM)cmd, 0);
                }
            }
        }
        return S_OK;
    }
};

struct SmtcState {
    CRITICAL_SECTION lock;
    int lock_ready;

    HMODULE h_combase;
    HMODULE h_shcore;
    PFN_RoInitialize pRoInit;
    PFN_RoUninitialize pRoUninit;
    PFN_RoGetActivationFactory pRoGetFactory;
    PFN_WindowsCreateString pWinCreateStr;
    PFN_WindowsDeleteString pWinDeleteStr;
    PFN_CreateRandomAccessStreamOverStream pCreateRasOverStream;

    int ro_inited;
    int ready;
    HWND hwnd;
    UINT cmd_msg;

    ISystemMediaTransportControls *smtc;
    ISystemMediaTransportControlsDisplayUpdater *updater;
    IRandomAccessStreamReferenceStatics *ras_ref_statics;
    SmtcButtonHandler *handler;
    EventRegistrationToken btn_token;
    int has_token;

    std::string title;
    std::string artist;
    std::string album;
    std::vector<uint8_t> cover_bytes;
    int meta_dirty;
    int art_dirty;

    int last_mode;
    int last_playing;
};

static SmtcState g_s = {};

static void smtc_ensure_lock(void) {
    static volatile LONG init_once = 0;
    if (g_s.lock_ready) return;
    if (InterlockedCompareExchange(&init_once, 1, 0) == 0) {
        InitializeCriticalSection(&g_s.lock);
        g_s.lock_ready = 1;
    } else {
        while (!g_s.lock_ready) Sleep(1);
    }
}

static HSTRING make_hstr_utf8(const char *s) {
    if (!g_s.pWinCreateStr) return NULL;
    if (!s || !s[0]) {
        HSTRING hs = NULL;
        g_s.pWinCreateStr(L"", 0, &hs);
        return hs;
    }
    int wlen = MultiByteToWideChar(CP_UTF8, 0, s, -1, NULL, 0);
    if (wlen <= 1) {
        HSTRING hs = NULL;
        g_s.pWinCreateStr(L"", 0, &hs);
        return hs;
    }
    std::vector<wchar_t> wb((size_t)wlen);
    MultiByteToWideChar(CP_UTF8, 0, s, -1, wb.data(), wlen);
    HSTRING hs = NULL;
    g_s.pWinCreateStr(wb.data(), (UINT32)(wlen - 1), &hs);
    return hs;
}

static HSTRING make_hstr_wide(const wchar_t *ws) {
    if (!g_s.pWinCreateStr || !ws) return NULL;
    HSTRING hs = NULL;
    g_s.pWinCreateStr(ws, (UINT32)wcslen(ws), &hs);
    return hs;
}

static void free_hstr(HSTRING hs) {
    if (hs && g_s.pWinDeleteStr) g_s.pWinDeleteStr(hs);
}

static IRandomAccessStreamReference *make_thumb_from_bytes(const std::vector<uint8_t> &bytes) {
    if (bytes.empty() || !g_s.pCreateRasOverStream || !g_s.ras_ref_statics) return NULL;
    HGLOBAL hMem = GlobalAlloc(GMEM_MOVEABLE, bytes.size());
    if (!hMem) return NULL;
    void *ptr = GlobalLock(hMem);
    if (!ptr) {
        GlobalFree(hMem);
        return NULL;
    }
    memcpy(ptr, bytes.data(), bytes.size());
    GlobalUnlock(hMem);

    IStream *istm = NULL;
    if (FAILED(CreateStreamOnHGlobal(hMem, TRUE, &istm)) || !istm) {
        GlobalFree(hMem);
        return NULL;
    }

    IRandomAccessStream *ras = NULL;
    HRESULT hr = g_s.pCreateRasOverStream(istm, 0 /* BSOS_DEFAULT */, __uuidof(IRandomAccessStream), (void **)&ras);
    istm->Release();
    if (FAILED(hr) || !ras) return NULL;

    IRandomAccessStreamReference *ref = NULL;
    hr = g_s.ras_ref_statics->CreateFromStream(ras, &ref);
    ras->Release();
    return SUCCEEDED(hr) ? ref : NULL;
}

static int smtc_get_png_encoder(CLSID *out_clsid) {
    UINT num = 0, size = 0;
    if (Gdiplus::GetImageEncodersSize(&num, &size) != Gdiplus::Ok || size == 0) return 0;
    std::vector<uint8_t> buf(size);
    Gdiplus::ImageCodecInfo *ici = (Gdiplus::ImageCodecInfo *)buf.data();
    if (Gdiplus::GetImageEncoders(num, size, ici) != Gdiplus::Ok) return 0;
    for (UINT i = 0; i < num; i++) {
        if (ici[i].MimeType && wcscmp(ici[i].MimeType, L"image/png") == 0) {
            *out_clsid = ici[i].Clsid;
            return 1;
        }
    }
    return 0;
}

static int smtc_export_icon_png(wchar_t *out_path, size_t cap) {
    wchar_t exe_dir[MAX_PATH] = {};
    DWORD n = GetModuleFileNameW(NULL, exe_dir, MAX_PATH);
    if (n == 0 || n >= MAX_PATH - 24) return 0;
    wchar_t *slash = wcsrchr(exe_dir, L'\\');
    if (!slash) slash = wcsrchr(exe_dir, L'/');
    if (!slash) return 0;
    *slash = L'\0';

    _snwprintf(out_path, cap - 1, L"%ls\\app_icon.png", exe_dir);
    out_path[cap - 1] = L'\0';

    CLSID png_clsid;
    if (!smtc_get_png_encoder(&png_clsid)) return 0;

    HICON hico = (HICON)LoadImageW(GetModuleHandleW(NULL), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON, 64, 64, LR_DEFAULTCOLOR);
    if (!hico) return 0;

    BITMAPINFO bmi;
    memset(&bmi, 0, sizeof(bmi));
    bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bmi.bmiHeader.biWidth = 64;
    bmi.bmiHeader.biHeight = -64;
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;
    bmi.bmiHeader.biCompression = BI_RGB;

    void *bits = NULL;
    HDC screen_dc = GetDC(NULL);
    HDC mem_dc = CreateCompatibleDC(screen_dc);
    HBITMAP hbmp = CreateDIBSection(mem_dc, &bmi, DIB_RGB_COLORS, &bits, NULL, 0);
    int ok = 0;
    if (hbmp && bits) {
        memset(bits, 0, 64 * 64 * 4);
        HGDIOBJ old_obj = SelectObject(mem_dc, hbmp);
        DrawIconEx(mem_dc, 0, 0, hico, 64, 64, 0, NULL, DI_NORMAL);
        SelectObject(mem_dc, old_obj);

        uint8_t *px = (uint8_t *)bits;
        int has_alpha = 0;
        for (int i = 0; i < 64 * 64; i++) {
            if (px[i * 4 + 3] != 0) { has_alpha = 1; break; }
        }
        if (!has_alpha) {
            for (int i = 0; i < 64 * 64; i++) {
                if (px[i * 4] || px[i * 4 + 1] || px[i * 4 + 2]) px[i * 4 + 3] = 255;
            }
        }
        Gdiplus::Bitmap bmp(64, 64, 64 * 4, PixelFormat32bppPARGB, px);
        if (bmp.Save(out_path, &png_clsid, NULL) == Gdiplus::Ok) ok = 1;
    }
    if (hbmp) DeleteObject(hbmp);
    if (mem_dc) DeleteDC(mem_dc);
    if (screen_dc) ReleaseDC(NULL, screen_dc);
    DestroyIcon(hico);
    return ok;
}

static void smtc_register_aumid_hkcu(void) {
    wchar_t subkey[256] = {};
    _snwprintf(subkey, 255, L"Software\\Classes\\AppUserModelId\\%ls", kAirPlayAumid);
    HKEY hk = NULL;
    if (RegCreateKeyExW(HKEY_CURRENT_USER, subkey, 0, NULL, 0, KEY_SET_VALUE, NULL, &hk, NULL) != ERROR_SUCCESS || !hk) {
        return;
    }
    RegSetValueExW(hk, L"DisplayName", 0, REG_SZ,
                   (const BYTE *)kAirPlayDisplayName,
                   (DWORD)((wcslen(kAirPlayDisplayName) + 1) * sizeof(wchar_t)));

    wchar_t icon_png[MAX_PATH] = {};
    if (smtc_export_icon_png(icon_png, MAX_PATH)) {
        RegSetValueExW(hk, L"IconUri", 0, REG_SZ,
                       (const BYTE *)icon_png,
                       (DWORD)((wcslen(icon_png) + 1) * sizeof(wchar_t)));
    }
    const wchar_t *bg = L"0";
    RegSetValueExW(hk, L"IconBackgroundColor", 0, REG_SZ,
                   (const BYTE *)bg, (DWORD)((wcslen(bg) + 1) * sizeof(wchar_t)));
    RegCloseKey(hk);
}

static void smtc_ensure_start_menu_shortcut(void) {
    wchar_t exe_path[MAX_PATH] = {};
    DWORD n = GetModuleFileNameW(NULL, exe_path, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return;

    wchar_t exe_dir[MAX_PATH] = {};
    wcsncpy(exe_dir, exe_path, MAX_PATH - 1);
    wchar_t *slash = wcsrchr(exe_dir, L'\\');
    if (!slash) slash = wcsrchr(exe_dir, L'/');
    if (slash) *slash = L'\0';

    wchar_t prog_dir[MAX_PATH] = {};
    if (FAILED(SHGetFolderPathW(NULL, CSIDL_PROGRAMS, NULL, 0, prog_dir)) || !prog_dir[0]) {
        wchar_t appdata[MAX_PATH] = {};
        DWORD an = GetEnvironmentVariableW(L"APPDATA", appdata, MAX_PATH);
        if (an == 0 || an >= MAX_PATH - 64) return;
        _snwprintf(prog_dir, MAX_PATH - 1, L"%ls\\Microsoft\\Windows\\Start Menu\\Programs", appdata);
    }

    wchar_t lnk_path[MAX_PATH] = {};
    _snwprintf(lnk_path, MAX_PATH - 1, L"%ls\\AirPlay Receiver.lnk", prog_dir);
    lnk_path[MAX_PATH - 1] = L'\0';

    IShellLinkW *sl = NULL;
    if (FAILED(CoCreateInstance(kCLSID_ShellLink, NULL, CLSCTX_INPROC_SERVER, kIID_IShellLinkW, (void **)&sl)) || !sl) {
        return;
    }

    sl->SetPath(exe_path);
    if (exe_dir[0]) sl->SetWorkingDirectory(exe_dir);
    sl->SetDescription(kAirPlayDisplayName);
    sl->SetIconLocation(exe_path, 0);

    IPropertyStore *ps = NULL;
    if (SUCCEEDED(sl->QueryInterface(kIID_IPropertyStore, (void **)&ps)) && ps) {
        PROPVARIANT pv;
        memset(&pv, 0, sizeof(pv));
        pv.vt = VT_LPWSTR;
        pv.pwszVal = const_cast<LPWSTR>(kAirPlayAumid);
        ps->SetValue(kPKEY_AppUserModel_ID, pv);
        ps->Commit();
        ps->Release();
    }

    IPersistFile *pf = NULL;
    if (SUCCEEDED(sl->QueryInterface(kIID_IPersistFile, (void **)&pf)) && pf) {
        pf->Save(lnk_path, TRUE);
        pf->Release();
    }

    sl->Release();
}

static void smtc_apply_window_props(HWND hwnd) {
    if (!hwnd) return;
    HMODULE hShell = LoadLibraryW(L"shell32.dll");
    if (!hShell) return;
    PFN_SHGetPropertyStoreForWindow pGetProps = (PFN_SHGetPropertyStoreForWindow)GetProcAddress(hShell, "SHGetPropertyStoreForWindow");
    if (pGetProps) {
        IPropertyStore *ps = NULL;
        if (SUCCEEDED(pGetProps(hwnd, kIID_IPropertyStore, (void **)&ps)) && ps) {
            auto set_str = [&](const PROPERTYKEY &key, const wchar_t *val) {
                PROPVARIANT pv;
                memset(&pv, 0, sizeof(pv));
                pv.vt = VT_LPWSTR;
                pv.pwszVal = const_cast<LPWSTR>(val);
                ps->SetValue(key, pv);
            };
            wchar_t exe_path[MAX_PATH] = {};
            wchar_t icon_res[MAX_PATH + 16] = {};
            GetModuleFileNameW(NULL, exe_path, MAX_PATH);
            _snwprintf(icon_res, MAX_PATH + 15, L"%ls,0", exe_path);
            set_str(kPKEY_AppUserModel_ID, kAirPlayAumid);
            set_str(kPKEY_AppUserModel_RelaunchName, kAirPlayDisplayName);
            if (exe_path[0]) {
                set_str(kPKEY_AppUserModel_RelaunchCommand, exe_path);
                set_str(kPKEY_AppUserModel_RelaunchIcon, icon_res);
            }
            ps->Commit();
            ps->Release();
        }
    }
    FreeLibrary(hShell);
}

extern "C" void smtc_preinit_process_aumid(void) {
    static volatile LONG done = 0;
    if (InterlockedCompareExchange(&done, 1, 0) != 0) return;
    HMODULE hShell = LoadLibraryW(L"shell32.dll");
    if (hShell) {
        PFN_SetCurrentProcessExplicitAppUserModelID pSetAumid =
            (PFN_SetCurrentProcessExplicitAppUserModelID)GetProcAddress(hShell, "SetCurrentProcessExplicitAppUserModelID");
        if (pSetAumid) pSetAumid(kAirPlayAumid);
        FreeLibrary(hShell);
    }
}

extern "C" void smtc_init(HWND hwnd, UINT cmd_msg) {
    smtc_ensure_lock();
    if (!hwnd || g_s.ready) return;
    g_s.hwnd = hwnd;
    g_s.cmd_msg = cmd_msg;
    g_s.last_mode = -1;
    g_s.last_playing = -1;

    smtc_preinit_process_aumid();
    smtc_register_aumid_hkcu();
    smtc_apply_window_props(hwnd);

    g_s.h_combase = LoadLibraryW(L"combase.dll");
    if (!g_s.h_combase) return;
    g_s.pRoInit       = (PFN_RoInitialize)GetProcAddress(g_s.h_combase, "RoInitialize");
    g_s.pRoUninit     = (PFN_RoUninitialize)GetProcAddress(g_s.h_combase, "RoUninitialize");
    g_s.pRoGetFactory = (PFN_RoGetActivationFactory)GetProcAddress(g_s.h_combase, "RoGetActivationFactory");
    g_s.pWinCreateStr = (PFN_WindowsCreateString)GetProcAddress(g_s.h_combase, "WindowsCreateString");
    g_s.pWinDeleteStr = (PFN_WindowsDeleteString)GetProcAddress(g_s.h_combase, "WindowsDeleteString");
    if (!g_s.pRoInit || !g_s.pRoGetFactory || !g_s.pWinCreateStr || !g_s.pWinDeleteStr) return;

    g_s.h_shcore = LoadLibraryW(L"shcore.dll");
    if (g_s.h_shcore) {
        g_s.pCreateRasOverStream = (PFN_CreateRandomAccessStreamOverStream)GetProcAddress(
            g_s.h_shcore, "CreateRandomAccessStreamOverStream");
    }

    HRESULT hr = g_s.pRoInit(RO_INIT_SINGLETHREADED);
    if (SUCCEEDED(hr)) {
        g_s.ro_inited = 1;
    } else if (hr != RPC_E_CHANGED_MODE) {
        return;
    }

    smtc_ensure_start_menu_shortcut();

    HSTRING hs_smtc = make_hstr_wide(L"Windows.Media.SystemMediaTransportControls");
    ISystemMediaTransportControlsInterop *interop = NULL;
    hr = g_s.pRoGetFactory(hs_smtc, __uuidof(ISystemMediaTransportControlsInterop), (void **)&interop);
    free_hstr(hs_smtc);
    if (FAILED(hr) || !interop) return;

    hr = interop->GetForWindow(hwnd, __uuidof(ISystemMediaTransportControls), (void **)&g_s.smtc);
    interop->Release();
    if (FAILED(hr) || !g_s.smtc) return;

    g_s.smtc->get_DisplayUpdater(&g_s.updater);

    HSTRING hs_ras = make_hstr_wide(L"Windows.Storage.Streams.RandomAccessStreamReference");
    if (hs_ras) {
        g_s.pRoGetFactory(hs_ras, __uuidof(IRandomAccessStreamReferenceStatics), (void **)&g_s.ras_ref_statics);
        free_hstr(hs_ras);
    }

    g_s.handler = new SmtcButtonHandler(hwnd, cmd_msg);
    if (SUCCEEDED(g_s.smtc->add_ButtonPressed(g_s.handler, &g_s.btn_token))) {
        g_s.has_token = 1;
    }

    g_s.smtc->put_IsEnabled(FALSE);
    g_s.smtc->put_PlaybackStatus((MediaPlaybackStatus)0 /* Closed */);
    g_s.ready = 1;
    g_s.last_mode = SMTC_MODE_OFF;
    g_s.last_playing = 0;
}

extern "C" int smtc_is_ready(void) {
    return g_s.ready ? 1 : 0;
}

extern "C" void smtc_set_music_metadata(const char *title, const char *artist, const char *album) {
    smtc_ensure_lock();
    EnterCriticalSection(&g_s.lock);
    std::string nt = title  ? title  : "";
    std::string na = artist ? artist : "";
    std::string nb = album  ? album  : "";
    if (nt != g_s.title || na != g_s.artist || nb != g_s.album) {
        g_s.title = nt;
        g_s.artist = na;
        g_s.album = nb;
        g_s.meta_dirty = 1;
    }
    LeaveCriticalSection(&g_s.lock);
}

extern "C" void smtc_set_music_coverart(const uint8_t *bytes, int len) {
    smtc_ensure_lock();
    EnterCriticalSection(&g_s.lock);
    if (bytes && len > 0 && len <= 12 * 1024 * 1024) {
        if (g_s.cover_bytes.size() != (size_t)len || memcmp(g_s.cover_bytes.data(), bytes, (size_t)len) != 0) {
            g_s.cover_bytes.assign(bytes, bytes + len);
            g_s.art_dirty = 1;
        }
    } else if (!g_s.cover_bytes.empty()) {
        g_s.cover_bytes.clear();
        g_s.art_dirty = 1;
    }
    LeaveCriticalSection(&g_s.lock);
}

extern "C" void smtc_sync_ui(int mode, int is_playing) {
    if (!g_s.ready || !g_s.smtc) return;
    int playing = is_playing ? 1 : 0;

    int mode_changed = (mode != g_s.last_mode);
    int play_changed = (playing != g_s.last_playing);

    std::string title, artist, album;
    std::vector<uint8_t> cover;
    int need_meta = 0;
    int need_art = 0;

    if (mode == SMTC_MODE_MUSIC) {
        EnterCriticalSection(&g_s.lock);
        if (mode_changed || g_s.meta_dirty) {
            title = g_s.title;
            artist = g_s.artist;
            album = g_s.album;
            g_s.meta_dirty = 0;
            need_meta = 1;
        }
        if (mode_changed || g_s.art_dirty) {
            cover = g_s.cover_bytes;
            g_s.art_dirty = 0;
            need_art = 1;
        }
        LeaveCriticalSection(&g_s.lock);
    }

    if (!mode_changed && !play_changed && !need_meta && !need_art) return;

    if (mode == SMTC_MODE_OFF) {
        g_s.smtc->put_IsPlayEnabled(FALSE);
        g_s.smtc->put_IsPauseEnabled(FALSE);
        g_s.smtc->put_IsNextEnabled(FALSE);
        g_s.smtc->put_IsPreviousEnabled(FALSE);
        g_s.smtc->put_IsStopEnabled(FALSE);
        g_s.smtc->put_PlaybackStatus((MediaPlaybackStatus)0 /* Closed */);
        g_s.smtc->put_IsEnabled(FALSE);
        if (g_s.updater) {
            g_s.updater->ClearAll();
            g_s.updater->Update();
        }
        g_s.last_mode = SMTC_MODE_OFF;
        g_s.last_playing = 0;
        return;
    }

    if (mode_changed) {
        g_s.smtc->put_IsEnabled(TRUE);
        g_s.smtc->put_IsPlayEnabled(TRUE);
        g_s.smtc->put_IsPauseEnabled(TRUE);
        g_s.smtc->put_IsNextEnabled(TRUE);
        g_s.smtc->put_IsPreviousEnabled(TRUE);
        g_s.smtc->put_IsStopEnabled(TRUE);
    }

    if (mode_changed || play_changed) {
        g_s.smtc->put_PlaybackStatus((MediaPlaybackStatus)(playing ? 3 /* Playing */ : 4 /* Paused */));
    }

    if (g_s.updater) {
        if (mode == SMTC_MODE_MUSIC && (mode_changed || need_meta || need_art)) {
            if (mode_changed) {
                g_s.updater->ClearAll();
                g_s.updater->put_Type((MediaPlaybackType)1 /* Music */);
            }
            if (mode_changed || need_meta) {
                IMusicDisplayProperties *mp = NULL;
                if (SUCCEEDED(g_s.updater->get_MusicProperties(&mp)) && mp) {
                    HSTRING ht = make_hstr_utf8(title.empty() ? "AirPlay" : title.c_str());
                    HSTRING ha = make_hstr_utf8(artist.c_str());
                    if (ht) { mp->put_Title(ht); free_hstr(ht); }
                    if (ha) { mp->put_Artist(ha); free_hstr(ha); }
                    (void)album;
                    mp->Release();
                }
            }
            if (mode_changed || need_art) {
                IRandomAccessStreamReference *thumb = make_thumb_from_bytes(cover);
                g_s.updater->put_Thumbnail(thumb);
                if (thumb) thumb->Release();
            }
            g_s.updater->Update();
        } else if (mode == SMTC_MODE_VIDEO && mode_changed) {
            g_s.updater->ClearAll();
            g_s.updater->put_Type((MediaPlaybackType)2 /* Video */);
            IVideoDisplayProperties *vp = NULL;
            if (SUCCEEDED(g_s.updater->get_VideoProperties(&vp)) && vp) {
                HSTRING ht = make_hstr_wide(L"AirPlay Video");
                HSTRING hs = make_hstr_wide(L"Reproducci\x00F3n activa");
                if (ht) { vp->put_Title(ht); free_hstr(ht); }
                if (hs) { vp->put_Subtitle(hs); free_hstr(hs); }
                vp->Release();
            }
            g_s.updater->Update();
        }
    }

    g_s.last_mode = mode;
    g_s.last_playing = playing;
}

extern "C" void smtc_destroy(void) {
    if (g_s.smtc) {
        if (g_s.has_token) {
            g_s.smtc->remove_ButtonPressed(g_s.btn_token);
            g_s.has_token = 0;
        }
        g_s.smtc->put_IsEnabled(FALSE);
        g_s.smtc->put_PlaybackStatus((MediaPlaybackStatus)0 /* Closed */);
    }
    if (g_s.updater) { g_s.updater->Release(); g_s.updater = NULL; }
    if (g_s.ras_ref_statics) { g_s.ras_ref_statics->Release(); g_s.ras_ref_statics = NULL; }
    if (g_s.smtc) { g_s.smtc->Release(); g_s.smtc = NULL; }
    if (g_s.handler) { g_s.handler->Release(); g_s.handler = NULL; }
    if (g_s.ro_inited && g_s.pRoUninit) {
        g_s.pRoUninit();
        g_s.ro_inited = 0;
    }
    if (g_s.h_shcore) { FreeLibrary(g_s.h_shcore); g_s.h_shcore = NULL; }
    if (g_s.h_combase) { FreeLibrary(g_s.h_combase); g_s.h_combase = NULL; }
    g_s.ready = 0;
    g_s.last_mode = -1;
    g_s.last_playing = -1;
}
'@

# ----------------------------------------------------------
# 4) src/dacp_client.h & src/dacp_client.cpp (Control remoto al iPhone)
# ----------------------------------------------------------
$dacpH = @'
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
'@

$dacpCpp = @'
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
'@

# ----------------------------------------------------------
# 4b) src/url_player.h & src/url_player.cpp (AirPlay Video URL + HUD)
# ----------------------------------------------------------
$urlPlayerH = @'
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
'@

$urlPlayerCpp = @'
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
'@

# ----------------------------------------------------------
# 5) src/lyrics_client.h & src/lyrics_client.cpp (LRCLIB via WinHTTP)
# ----------------------------------------------------------
$lyricsH = @'
#ifndef LYRICS_CLIENT_H
#define LYRICS_CLIENT_H

#ifdef __cplusplus
extern "C" {
#endif

typedef void (*LyricsReadyCb)(int generation, int is_synced, const char *raw_text);

void lyrics_fetch_async(int generation, const char *title, const char *artist, const char *album, LyricsReadyCb cb);

#ifdef __cplusplus
}
#endif

#endif
'@

$lyricsCpp = @'
#define _WIN32_WINNT 0x0600
#include <windows.h>
#include <winhttp.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <string>

#include "lyrics_client.h"

struct LyricsJob {
    int generation;
    char title[256];
    char artist[256];
    char album[256];
    LyricsReadyCb cb;
};

static std::string url_encode_utf8(const char *s) {
    static const char *hex = "0123456789ABCDEF";
    std::string out;
    if (!s) return out;
    for (const unsigned char *p = (const unsigned char *)s; *p; p++) {
        unsigned char c = *p;
        if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
            (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.' || c == '~') {
            out.push_back((char)c);
        } else if (c == ' ') {
            out.append("%20");
        } else {
            out.push_back('%');
            out.push_back(hex[(c >> 4) & 0xF]);
            out.push_back(hex[c & 0xF]);
        }
    }
    return out;
}

static void append_utf8_codepoint(std::string &out, unsigned int cp) {
    if (cp <= 0x7F) {
        out.push_back((char)cp);
    } else if (cp <= 0x7FF) {
        out.push_back((char)(0xC0 | ((cp >> 6) & 0x1F)));
        out.push_back((char)(0x80 | (cp & 0x3F)));
    } else if (cp <= 0xFFFF) {
        out.push_back((char)(0xE0 | ((cp >> 12) & 0x0F)));
        out.push_back((char)(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back((char)(0x80 | (cp & 0x3F)));
    } else {
        out.push_back((char)(0xF0 | ((cp >> 18) & 0x07)));
        out.push_back((char)(0x80 | ((cp >> 12) & 0x3F)));
        out.push_back((char)(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back((char)(0x80 | (cp & 0x3F)));
    }
}

static int hex_val(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return 10 + (c - 'a');
    if (c >= 'A' && c <= 'F') return 10 + (c - 'A');
    return -1;
}

static int extract_json_string(const std::string &json, const char *key, std::string &out) {
    std::string needle = std::string("\"") + key + "\"";
    size_t pos = json.find(needle);
    if (pos == std::string::npos) return 0;
    pos += needle.size();
    while (pos < json.size() && (json[pos] == ' ' || json[pos] == '\t' || json[pos] == ':')) pos++;
    if (pos >= json.size() || json[pos] != '"') return 0;
    pos++;

    out.clear();
    while (pos < json.size()) {
        char c = json[pos++];
        if (c == '"') return 1;
        if (c == '\\' && pos < json.size()) {
            char e = json[pos++];
            if (e == 'n') out.push_back('\n');
            else if (e == 'r') { /* ignore */ }
            else if (e == 't') out.push_back('\t');
            else if (e == '"' || e == '\\' || e == '/') out.push_back(e);
            else if (e == 'u' && pos + 4 <= json.size()) {
                int h0 = hex_val(json[pos]), h1 = hex_val(json[pos + 1]),
                    h2 = hex_val(json[pos + 2]), h3 = hex_val(json[pos + 3]);
                if (h0 >= 0 && h1 >= 0 && h2 >= 0 && h3 >= 0) {
                    unsigned int cp = (unsigned int)((h0 << 12) | (h1 << 8) | (h2 << 4) | h3);
                    pos += 4;
                    if (cp >= 0xD800 && cp <= 0xDBFF && pos + 6 <= json.size() &&
                        json[pos] == '\\' && json[pos + 1] == 'u') {
                        int l0 = hex_val(json[pos + 2]), l1 = hex_val(json[pos + 3]),
                            l2 = hex_val(json[pos + 4]), l3 = hex_val(json[pos + 5]);
                        if (l0 >= 0 && l1 >= 0 && l2 >= 0 && l3 >= 0) {
                            unsigned int low = (unsigned int)((l0 << 12) | (l1 << 8) | (l2 << 4) | l3);
                            if (low >= 0xDC00 && low <= 0xDFFF) {
                                cp = 0x10000 + (((cp - 0xD800) << 10) | (low - 0xDC00));
                                pos += 6;
                            }
                        }
                    }
                    append_utf8_codepoint(out, cp);
                }
            }
        } else {
            out.push_back(c);
        }
    }
    return 0;
}

static int http_get_lrclib(const std::string &path_utf8, std::string &body) {
    body.clear();
    int wlen = MultiByteToWideChar(CP_UTF8, 0, path_utf8.c_str(), -1, NULL, 0);
    if (wlen <= 0) return 0;
    std::wstring wpath((size_t)wlen, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, path_utf8.c_str(), -1, &wpath[0], wlen);
    if (!wpath.empty() && wpath.back() == L'\0') wpath.pop_back();

    HINTERNET hSession = WinHttpOpen(L"AirPlayWindows/1.2", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, NULL, NULL, 0);
    if (!hSession) return 0;
    WinHttpSetTimeouts(hSession, 4000, 4000, 4000, 4000);

    HINTERNET hConnect = WinHttpConnect(hSession, L"lrclib.net", INTERNET_DEFAULT_HTTPS_PORT, 0);
    HINTERNET hRequest = NULL;
    int ok = 0;

    if (hConnect) {
        hRequest = WinHttpOpenRequest(hConnect, L"GET", wpath.c_str(), NULL, WINHTTP_NO_REFERER,
                                      WINHTTP_DEFAULT_ACCEPT_TYPES, WINHTTP_FLAG_SECURE);
    }
    if (hRequest && WinHttpSendRequest(hRequest, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
        WinHttpReceiveResponse(hRequest, NULL)) {
        DWORD status = 0;
        DWORD st_sz = sizeof(status);
        WinHttpQueryHeaders(hRequest, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                            WINHTTP_HEADER_NAME_BY_INDEX, &status, &st_sz, WINHTTP_NO_HEADER_INDEX);
        if (status == 200) {
            DWORD avail = 0;
            while (WinHttpQueryDataAvailable(hRequest, &avail) && avail > 0) {
                std::string chunk(avail, '\0');
                DWORD read = 0;
                if (WinHttpReadData(hRequest, &chunk[0], avail, &read) && read > 0) {
                    body.append(chunk.data(), read);
                    if (body.size() > 256 * 1024) break;
                } else {
                    break;
                }
            }
            ok = !body.empty();
        }
    }

    if (hRequest) WinHttpCloseHandle(hRequest);
    if (hConnect) WinHttpCloseHandle(hConnect);
    WinHttpCloseHandle(hSession);
    return ok;
}

static DWORD WINAPI lyrics_worker(LPVOID param) {
    LyricsJob *job = (LyricsJob *)param;
    if (!job) return 0;

    std::string body;
    std::string path = "/api/get?artist_name=" + url_encode_utf8(job->artist) +
                       "&track_name=" + url_encode_utf8(job->title);
    if (job->album[0] != '\0') {
        path += "&album_name=" + url_encode_utf8(job->album);
    }

    int got = http_get_lrclib(path, body);
    if (!got) {
        std::string q = std::string(job->artist) + " " + std::string(job->title);
        got = http_get_lrclib("/api/search?q=" + url_encode_utf8(q.c_str()), body);
    }

    std::string text;
    int is_synced = 0;
    if (got) {
        if (extract_json_string(body, "syncedLyrics", text) && !text.empty()) {
            is_synced = 1;
        } else if (extract_json_string(body, "plainLyrics", text) && !text.empty()) {
            is_synced = 0;
        } else {
            text.clear();
        }
    }

    if (job->cb) {
        job->cb(job->generation, is_synced, text.empty() ? NULL : text.c_str());
    }
    free(job);
    return 0;
}

extern "C" void lyrics_fetch_async(int generation, const char *title, const char *artist, const char *album, LyricsReadyCb cb) {
    if (!title || title[0] == '\0' || !cb) return;
    LyricsJob *job = (LyricsJob *)calloc(1, sizeof(LyricsJob));
    if (!job) return;
    job->generation = generation;
    snprintf(job->title, sizeof(job->title), "%s", title);
    snprintf(job->artist, sizeof(job->artist), "%s", artist ? artist : "");
    snprintf(job->album, sizeof(job->album), "%s", album ? album : "");
    job->cb = cb;

    HANDLE th = CreateThread(NULL, 0, lyrics_worker, job, 0, NULL);
    if (th) CloseHandle(th);
    else free(job);
}
'@

# ----------------------------------------------------------
# 6) src/config.h & src/config.cpp
# ----------------------------------------------------------
$configH = @'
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
'@

$configCpp = @'
#define _WIN32_WINNT 0x0600
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>

#include "config.h"

static FILETIME g_last_mtime = {0, 0};

static int get_file_mtime(const char *path, FILETIME *out) {
    WIN32_FILE_ATTRIBUTE_DATA fad;
    if (!GetFileAttributesExA(path, GetFileExInfoStandard, &fad)) return 0;
    *out = fad.ftLastWriteTime;
    return 1;
}

static char *trim_inplace(char *s) {
    while (*s && isspace((unsigned char)*s)) s++;
    size_t len = strlen(s);
    while (len > 0 && isspace((unsigned char)s[len - 1])) s[--len] = '\0';
    return s;
}

static void str_tolower(char *s) {
    for (; *s; s++) *s = (char)tolower((unsigned char)*s);
}

extern "C" void config_defaults(AirPlayConfig *cfg) {
    memset(cfg, 0, sizeof(*cfg));
    snprintf(cfg->preset, sizeof(cfg->preset), "high");
    cfg->width = 0;
    cfg->height = 0;
    cfg->fps = 60;
    cfg->vsync = 0;
    cfg->audio_buffer_ms = 100;
    cfg->lock_aspect = 1;
    cfg->lyrics_offset_ms = 2200;
    cfg->always_on_top = 1;
    cfg->volume_pct = 80;
    cfg->win_cx = -99999;
    cfg->win_cy = -99999;
    cfg->mirror_win_long = 0;
    cfg->url_win_w = 0;
    cfg->music_win_h = 0;
}

extern "C" void config_init_path(const char *custom_path, char *out_path, int out_cap) {
    if (custom_path && custom_path[0] != '\0') {
        snprintf(out_path, (size_t)out_cap, "%s", custom_path);
        return;
    }
    char exe[MAX_PATH] = {0};
    DWORD n = GetModuleFileNameA(NULL, exe, MAX_PATH);
    if (n > 0 && n < MAX_PATH) {
        char *slash = strrchr(exe, '\\');
        if (slash) *(slash + 1) = '\0';
        snprintf(out_path, (size_t)out_cap, "%sairplay.cfg", exe);
    } else {
        snprintf(out_path, (size_t)out_cap, "airplay.cfg");
    }
}
static void clamp_config(AirPlayConfig *cfg) {
    str_tolower(cfg->preset);
    if (strcmp(cfg->preset, "low") != 0 &&
        strcmp(cfg->preset, "balanced") != 0 &&
        strcmp(cfg->preset, "high") != 0 &&
        strcmp(cfg->preset, "ultra") != 0) {
        snprintf(cfg->preset, sizeof(cfg->preset), "high");
    }
    if (cfg->width < 0 || cfg->width > 7680) cfg->width = 0;
    if (cfg->height < 0 || cfg->height > 4320) cfg->height = 0;
    if (cfg->fps < 24) cfg->fps = 30;
    if (cfg->fps > 60) cfg->fps = 60;
    cfg->vsync = cfg->vsync ? 1 : 0;
    if (cfg->audio_buffer_ms < 25) cfg->audio_buffer_ms = 25;
    if (cfg->audio_buffer_ms > 250) cfg->audio_buffer_ms = 250;
    cfg->lock_aspect = cfg->lock_aspect ? 1 : 0;
    if (cfg->lyrics_offset_ms < -2000) cfg->lyrics_offset_ms = -2000;
    if (cfg->lyrics_offset_ms > 6000) cfg->lyrics_offset_ms = 6000;
    cfg->always_on_top = cfg->always_on_top ? 1 : 0;
    if (cfg->volume_pct < 0) cfg->volume_pct = 0;
    if (cfg->volume_pct > 100) cfg->volume_pct = 100;
    if (cfg->win_cx != -99999 && (cfg->win_cx < -32000 || cfg->win_cx > 32000)) cfg->win_cx = -99999;
    if (cfg->win_cy != -99999 && (cfg->win_cy < -32000 || cfg->win_cy > 32000)) cfg->win_cy = -99999;
    if (cfg->mirror_win_long < 320 || cfg->mirror_win_long > 4000) cfg->mirror_win_long = 0;
    if (cfg->url_win_w < 320 || cfg->url_win_w > 4000) cfg->url_win_w = 0;
    if (cfg->music_win_h < 360 || cfg->music_win_h > 3000) cfg->music_win_h = 0;
}

static int parse_config_file(const char *path, AirPlayConfig *cfg) {
    FILE *f = fopen(path, "rb");
    if (!f) return 0;

    config_defaults(cfg);
    char line[256];
    while (fgets(line, sizeof(line), f)) {
        char *p = trim_inplace(line);
        if (p[0] == '\0' || p[0] == '#' || p[0] == ';') continue;
        char *eq = strchr(p, '=');
        if (!eq) continue;
        *eq = '\0';
        char *key = trim_inplace(p);
        char *val = trim_inplace(eq + 1);
        str_tolower(key);

        if (strcmp(key, "preset") == 0) {
            snprintf(cfg->preset, sizeof(cfg->preset), "%s", val);
        } else if (strcmp(key, "width") == 0) {
            cfg->width = atoi(val);
        } else if (strcmp(key, "height") == 0) {
            cfg->height = atoi(val);
        } else if (strcmp(key, "fps") == 0) {
            cfg->fps = atoi(val);
        } else if (strcmp(key, "vsync") == 0) {
            cfg->vsync = atoi(val);
        } else if (strcmp(key, "audio_buffer_ms") == 0) {
            cfg->audio_buffer_ms = atoi(val);
        } else if (strcmp(key, "lock_aspect") == 0) {
            cfg->lock_aspect = atoi(val);
        } else if (strcmp(key, "lyrics_offset_ms") == 0) {
            cfg->lyrics_offset_ms = atoi(val);
        } else if (strcmp(key, "always_on_top") == 0) {
            cfg->always_on_top = atoi(val);
        } else if (strcmp(key, "volume_pct") == 0) {
            cfg->volume_pct = atoi(val);
        } else if (strcmp(key, "win_cx") == 0) {
            cfg->win_cx = atoi(val);
        } else if (strcmp(key, "win_cy") == 0) {
            cfg->win_cy = atoi(val);
        } else if (strcmp(key, "mirror_win_long") == 0) {
            cfg->mirror_win_long = atoi(val);
        } else if (strcmp(key, "url_win_w") == 0) {
            cfg->url_win_w = atoi(val);
        } else if (strcmp(key, "music_win_h") == 0) {
            cfg->music_win_h = atoi(val);
        }
    }
    fclose(f);
    clamp_config(cfg);
    return 1;
}

extern "C" int config_save(const char *path, const AirPlayConfig *cfg) {
    AirPlayConfig c = *cfg;
    clamp_config(&c);

    FILE *f = fopen(path, "wb");
    if (!f) return 0;
    fprintf(f,
        "# Configuracion de AirPlay (se recarga automaticamente sin reiniciar)\r\n"
        "# preset: low (720p), balanced (1080p), high (1440p), ultra (4K)\r\n"
        "# width/height: deja en 0 para usar el preset, o pone valores manuales\r\n"
        "# Cambios de preset/width/height/fps se aplican al reconectar Duplicar pantalla\r\n"
        "preset=%s\r\n"
        "width=%d\r\n"
        "height=%d\r\n"
        "fps=%d\r\n"
        "vsync=%d\r\n"
        "audio_buffer_ms=%d\r\n"
        "lock_aspect=%d\r\n"
        "lyrics_offset_ms=%d\r\n"
        "always_on_top=%d\r\n"
        "volume_pct=%d\r\n"
        "win_cx=%d\r\n"
        "win_cy=%d\r\n"
        "mirror_win_long=%d\r\n"
        "url_win_w=%d\r\n"
        "music_win_h=%d\r\n",
        c.preset, c.width, c.height, c.fps, c.vsync, c.audio_buffer_ms, c.lock_aspect, c.lyrics_offset_ms, c.always_on_top, c.volume_pct, c.win_cx, c.win_cy, c.mirror_win_long, c.url_win_w, c.music_win_h
    );
    fclose(f);
    get_file_mtime(path, &g_last_mtime);
    return 1;
}

extern "C" int config_load_or_create(const char *path, AirPlayConfig *cfg) {
    config_defaults(cfg);
    if (parse_config_file(path, cfg)) {
        get_file_mtime(path, &g_last_mtime);
        return 1;
    }
    config_save(path, cfg);
    return 1;
}

extern "C" int config_check_reload(const char *path, AirPlayConfig *cfg) {
    FILETIME ft;
    if (!get_file_mtime(path, &ft)) return 0;
    if (ft.dwLowDateTime == g_last_mtime.dwLowDateTime &&
        ft.dwHighDateTime == g_last_mtime.dwHighDateTime) {
        return 0;
    }
    AirPlayConfig tmp;
    if (!parse_config_file(path, &tmp)) return 0;
    g_last_mtime = ft;
    *cfg = tmp;
    return 1;
}

extern "C" void config_resolve_video(const AirPlayConfig *cfg, int *out_w, int *out_h, int *out_fps) {
    int w = 2560, h = 1440;
    if (cfg->width > 0 && cfg->height > 0) {
        w = cfg->width;
        h = cfg->height;
    } else if (strcmp(cfg->preset, "low") == 0) {
        w = 1280; h = 720;
    } else if (strcmp(cfg->preset, "balanced") == 0) {
        w = 1920; h = 1080;
    } else if (strcmp(cfg->preset, "ultra") == 0) {
        w = 3840; h = 2160;
    } else {
        w = 2560; h = 1440;
    }
    if (out_w) *out_w = w;
    if (out_h) *out_h = h;
    if (out_fps) *out_fps = cfg->fps;
}
'@

# ----------------------------------------------------------
# 7) src/music_ui.h & src/music_ui.cpp (Apple Music UI interactiva)
# ----------------------------------------------------------
$musicH = @'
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
'@

$musicCpp = @'
#define _WIN32_WINNT 0x0600
#include <algorithm>
using std::min;
using std::max;
#include <windows.h>
#include <objidl.h>
#include <gdiplus.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <math.h>
#include <vector>
#include <string>

#include "music_ui.h"
#include "url_player.h"
#include "lyrics_client.h"

#define PILL_BASE_MS (2200.0f)
#define PILL_SPAN_MS (3000.0f)
#define PILL_MIN_MS  (PILL_BASE_MS - PILL_SPAN_MS)
#define PILL_MAX_MS  (PILL_BASE_MS + PILL_SPAN_MS)

enum MusicView {
    VIEW_PLAYER = 0,
    VIEW_LYRICS = 1,
    VIEW_QUEUE  = 2
};

struct LyricLine {
    double time_sec;
    std::wstring text;
    float height;
    float cur_y;
    float focus;
};

struct HistoryTrack {
    std::wstring title;
    std::wstring artist;
};

struct MusicState {
    CRITICAL_SECTION lock;
    int lock_ready;
    ULONG_PTR gdiplus_token;
    MusicRedrawNotifyCb on_redraw;

    char device_name[128];
    char title[256];
    char artist[256];
    char album[256];

    Gdiplus::Bitmap *cover_raw_bmp;
    Gdiplus::Bitmap *shadow_bmp;
    Gdiplus::Bitmap *blur_bg_bmp;
    uint8_t *bg_cache_bgra;
    int bg_cache_dirty;

    int has_progress;
    double duration_sec;
    double current_elapsed_sec;
    double last_elapsed_time;
    ULONGLONG track_changed_ms;
    ULONGLONG last_progress_ms;
    uint32_t last_prog_start;
    uint32_t last_prog_end;
    uint32_t prev_prog_start;
    uint32_t prev_prog_end;
    int had_prev_track_progress;
    ULONGLONG optimistic_until_ms;
    ULONGLONG vol_lock_until_ms;
    ULONGLONG pause_pending_since_ms;
    ULONGLONG skip_grace_until_ms;
    int is_playing;

    int view_mode;
    int hover_btn;
    int pressed_btn;

    /* Fisica de resorte para transiciones y escala de portada al pausar/resumir */
    float panel_t;
    float panel_v;
    float cover_play_scale;
    float cover_play_vel;
    float lyrics_alpha;
    float queue_alpha;

    /* Animacion Apple Music para botones Anterior / Siguiente */
    float prev_anim_t;
    int   prev_anim_on;
    float prev_flash;
    float next_anim_t;
    int   next_anim_on;
    float next_flash;

    /* Barra de volumen interactiva sincronizada por pasos de 1/16 con iOS */
    float volume_frac;
    float volume_vis_frac;
    float iphone_vol_frac;
    int dragging_vol;
    float vol_expand;

    /* Pildora vertical estilo volumen iOS para retraso de letra */
    int dragging_pill;
    int pill_hovered;
    float pill_expand;
    ULONGLONG pill_active_until_ms;

    int lyrics_gen;
    int lyrics_loading;
    int lyrics_synced;
    int lyrics_offset_ms;
    std::vector<LyricLine> lyrics;
    int lyrics_measured;
    float lyrics_scroll_offset;
    int scroll_initialized;
    double last_anim_time;
    int is_animating;

    std::vector<HistoryTrack> history;
    float queue_scroll_offset;
};

static MusicState g_m;

static double qpc_sec(void) {
    static LARGE_INTEGER freq = {0};
    if (freq.QuadPart == 0) QueryPerformanceFrequency(&freq);
    LARGE_INTEGER now;
    QueryPerformanceCounter(&now);
    return (double)now.QuadPart / (double)freq.QuadPart;
}

static inline float clamp_f(float v, float lo, float hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

static inline float lerp_f(float a, float b, float t) {
    return a + (b - a) * t;
}

static std::wstring utf8_to_wstr(const char *src) {
    if (!src || src[0] == '\0') return std::wstring();
    int need = MultiByteToWideChar(CP_UTF8, 0, src, -1, NULL, 0);
    if (need <= 1) return std::wstring();
    std::wstring out((size_t)need - 1, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, src, -1, &out[0], need);
    return out;
}

static void add_round_rect(Gdiplus::GraphicsPath &path, float x, float y, float w, float h, float r) {
    if (w <= 0.0f || h <= 0.0f) return;
    if (r * 2.0f > w) r = w * 0.5f;
    if (r * 2.0f > h) r = h * 0.5f;
    float d = r * 2.0f;
    path.AddArc(x, y, d, d, 180.0f, 90.0f);
    path.AddArc(x + w - d, y, d, d, 270.0f, 90.0f);
    path.AddArc(x + w - d, y + h - d, d, d, 0.0f, 90.0f);
    path.AddArc(x, y + h - d, d, d, 90.0f, 90.0f);
    path.CloseFigure();
}

static Gdiplus::Bitmap *bake_square_cover(Gdiplus::Bitmap *src, int dst_sz) {
    if (!src || dst_sz <= 0) return NULL;
    int w = (int)src->GetWidth();
    int h = (int)src->GetHeight();
    if (w <= 0 || h <= 0) return NULL;

    Gdiplus::Bitmap *out = new Gdiplus::Bitmap(dst_sz, dst_sz, PixelFormat32bppARGB);
    if (out->GetLastStatus() != Gdiplus::Ok) {
        delete out;
        return NULL;
    }

    Gdiplus::Graphics g(out);
    g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
    g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHalf);

    int side = (w < h) ? w : h;
    int sx = (w - side) / 2;
    int sy = (h - side) / 2;
    g.DrawImage(src, Gdiplus::Rect(0, 0, dst_sz, dst_sz), sx, sy, side, side, Gdiplus::UnitPixel);
    return out;
}

static Gdiplus::Bitmap *build_soft_shadow_bmp(void) {
    const int S = 128;
    Gdiplus::Bitmap *bmp = new Gdiplus::Bitmap(S, S, PixelFormat32bppARGB);
    if (bmp->GetLastStatus() != Gdiplus::Ok) {
        delete bmp;
        return NULL;
    }
    {
        Gdiplus::Graphics g(bmp);
        g.Clear(Gdiplus::Color(0, 0, 0, 0));
        g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
        Gdiplus::GraphicsPath p;
        add_round_rect(p, 22.0f, 22.0f, 84.0f, 84.0f, 6.0f);
        Gdiplus::SolidBrush br(Gdiplus::Color(185, 0, 0, 0));
        g.FillPath(&br, &p);
    }

    Gdiplus::Rect rect(0, 0, S, S);
    Gdiplus::BitmapData bd;
    if (bmp->LockBits(&rect, Gdiplus::ImageLockModeRead | Gdiplus::ImageLockModeWrite, PixelFormat32bppARGB, &bd) == Gdiplus::Ok) {
        uint8_t a_buf[S * S];
        uint8_t tmp[S * S];
        uint8_t *px = (uint8_t *)bd.Scan0;
        for (int y = 0; y < S; y++) {
            for (int x = 0; x < S; x++) {
                a_buf[y * S + x] = px[y * bd.Stride + x * 4 + 3];
            }
        }
        /* 4 pasadas de blur separable (radio 5) = sombra gaussiana real sin bordes duros */
        const int R = 5;
        for (int pass = 0; pass < 4; pass++) {
            for (int y = 0; y < S; y++) {
                for (int x = 0; x < S; x++) {
                    int sum = 0;
                    for (int dx = -R; dx <= R; dx++) {
                        int xx = x + dx;
                        if (xx < 0) xx = 0;
                        if (xx >= S) xx = S - 1;
                        sum += a_buf[y * S + xx];
                    }
                    tmp[y * S + x] = (uint8_t)(sum / (2 * R + 1));
                }
            }
            for (int y = 0; y < S; y++) {
                for (int x = 0; x < S; x++) {
                    int sum = 0;
                    for (int dy = -R; dy <= R; dy++) {
                        int yy = y + dy;
                        if (yy < 0) yy = 0;
                        if (yy >= S) yy = S - 1;
                        sum += tmp[yy * S + x];
                    }
                    a_buf[y * S + x] = (uint8_t)(sum / (2 * R + 1));
                }
            }
        }
        for (int y = 0; y < S; y++) {
            for (int x = 0; x < S; x++) {
                uint8_t *d = px + y * bd.Stride + x * 4;
                d[0] = 0; d[1] = 0; d[2] = 0;
                d[3] = a_buf[y * S + x];
            }
        }
        bmp->UnlockBits(&bd);
    }
    return bmp;
}

static Gdiplus::Bitmap *build_blurred_backdrop(Gdiplus::Bitmap *src) {
    if (!src) return NULL;
    const int BW = 36;
    const int BH = 36;
    Gdiplus::Bitmap *small_bmp = new Gdiplus::Bitmap(BW, BH, PixelFormat32bppARGB);
    if (small_bmp->GetLastStatus() != Gdiplus::Ok) {
        delete small_bmp;
        return NULL;
    }
    {
        Gdiplus::Graphics g(small_bmp);
        g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBilinear);
        g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHalf);
        int w = (int)src->GetWidth(), h = (int)src->GetHeight();
        int side = (w < h) ? w : h;
        g.DrawImage(src, Gdiplus::Rect(0, 0, BW, BH), (w - side) / 2, (h - side) / 2, side, side, Gdiplus::UnitPixel);
    }

    Gdiplus::Rect rect(0, 0, BW, BH);
    Gdiplus::BitmapData bd;
    if (small_bmp->LockBits(&rect, Gdiplus::ImageLockModeRead | Gdiplus::ImageLockModeWrite, PixelFormat32bppARGB, &bd) == Gdiplus::Ok) {
        uint8_t tmp[BW * BH * 4];
        uint8_t *px = (uint8_t *)bd.Scan0;
        int stride = bd.Stride;
        for (int pass = 0; pass < 4; pass++) {
            for (int y = 0; y < BH; y++) {
                for (int x = 0; x < BW; x++) {
                    int b = 0, g = 0, r = 0, cnt = 0;
                    for (int dy = -2; dy <= 2; dy++) {
                        int yy = y + dy;
                        if (yy < 0) yy = 0;
                        if (yy >= BH) yy = BH - 1;
                        for (int dx = -2; dx <= 2; dx++) {
                            int xx = x + dx;
                            if (xx < 0) xx = 0;
                            if (xx >= BW) xx = BW - 1;
                            uint8_t *p = px + yy * stride + xx * 4;
                            b += p[0]; g += p[1]; r += p[2]; cnt++;
                        }
                    }
                    uint8_t *d = tmp + (y * BW + x) * 4;
                    d[0] = (uint8_t)(b / cnt);
                    d[1] = (uint8_t)(g / cnt);
                    d[2] = (uint8_t)(r / cnt);
                    d[3] = 255;
                }
            }
            for (int y = 0; y < BH; y++) {
                memcpy(px + y * stride, tmp + y * BW * 4, BW * 4);
            }
        }
        small_bmp->UnlockBits(&bd);
    }
    return small_bmp;
}

static void rebuild_bg_cache_locked(int w, int h) {
    if (!g_m.bg_cache_bgra) {
        g_m.bg_cache_bgra = (uint8_t *)malloc((size_t)w * (size_t)h * 4);
        if (!g_m.bg_cache_bgra) return;
    }

    Gdiplus::Bitmap bg_bmp(w, h, w * 4, PixelFormat32bppARGB, g_m.bg_cache_bgra);
    Gdiplus::Graphics g(&bg_bmp);
    g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
    g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHalf);

    if (g_m.blur_bg_bmp) {
        Gdiplus::ImageAttributes ia;
        ia.SetWrapMode(Gdiplus::WrapModeTileFlipXY);
        int bw = (int)g_m.blur_bg_bmp->GetWidth();
        int bh = (int)g_m.blur_bg_bmp->GetHeight();
        g.DrawImage(g_m.blur_bg_bmp,
                    Gdiplus::Rect(0, 0, w, h),
                    2, 2, bw - 4, bh - 4,
                    Gdiplus::UnitPixel, &ia);

        Gdiplus::LinearGradientBrush tint(
            Gdiplus::Point(0, 0), Gdiplus::Point(0, h),
            Gdiplus::Color(145, 16, 17, 20),
            Gdiplus::Color(222, 11, 12, 15)
        );
        g.FillRectangle(&tint, 0, 0, w, h);
    } else {
        Gdiplus::LinearGradientBrush bg(
            Gdiplus::Point(0, 0), Gdiplus::Point(0, h),
            Gdiplus::Color(255, 38, 36, 46),
            Gdiplus::Color(255, 16, 16, 20)
        );
        g.FillRectangle(&bg, 0, 0, w, h);
    }
    g_m.bg_cache_dirty = 0;
}

static void format_mmss(double sec, int neg, wchar_t *out, int cap) {
    if (sec < 0.0) sec = 0.0;
    int total = (int)floor(sec + 0.5);
    int mins = total / 60;
    int secs = total % 60;
    if (neg) swprintf(out, (size_t)cap, L"-%d:%02d", mins, secs);
    else     swprintf(out, (size_t)cap, L"%d:%02d", mins, secs);
}

static void parse_lyrics_lines(int is_synced, const char *raw, std::vector<LyricLine> &out) {
    out.clear();
    if (!raw || raw[0] == '\0') return;

    const char *p = raw;
    while (*p) {
        const char *nl = strchr(p, '\n');
        size_t len = nl ? (size_t)(nl - p) : strlen(p);
        std::string line(p, len);
        if (!line.empty() && line.back() == '\r') line.pop_back();

        if (is_synced) {
            int mins = 0;
            double secs = 0.0;
            const char *br = strchr(line.c_str(), ']');
            if (line.size() > 6 && line[0] == '[' && br != NULL &&
                sscanf(line.c_str() + 1, "%d:%lf", &mins, &secs) == 2) {
                const char *txt = br + 1;
                while (*txt == ' ') txt++;
                if (*txt != '\0') {
                    LyricLine ll;
                    ll.time_sec = mins * 60.0 + secs;
                    ll.text = utf8_to_wstr(txt);
                    ll.height = 44.0f;
                    ll.cur_y = 0.0f;
                    ll.focus = 0.0f;
                    if (!ll.text.empty()) out.push_back(ll);
                }
            }
        } else {
            LyricLine ll;
            ll.time_sec = -1.0;
            ll.text = utf8_to_wstr(line.c_str());
            ll.height = 30.0f;
            ll.cur_y = 0.0f;
            ll.focus = 0.0f;
            out.push_back(ll);
        }

        if (!nl) break;
        p = nl + 1;
    }
}

static void on_lyrics_loaded(int generation, int is_synced, const char *raw_text) {
    if (!g_m.lock_ready) return;
    int notify = 0;
    EnterCriticalSection(&g_m.lock);
    if (generation == g_m.lyrics_gen) {
        g_m.lyrics_loading = 0;
        g_m.lyrics_synced = is_synced;
        g_m.lyrics_measured = 0;
        g_m.lyrics_scroll_offset = 0.0f;
        g_m.scroll_initialized = 0;
        g_m.is_animating = 1;
        parse_lyrics_lines(is_synced, raw_text, g_m.lyrics);
        notify = (g_m.view_mode == VIEW_LYRICS);
    }
    LeaveCriticalSection(&g_m.lock);
    if (notify && g_m.on_redraw) {
        g_m.on_redraw();
    }
}

static double get_elapsed_locked(void) {
    double now = qpc_sec();
    if (g_m.has_progress && g_m.is_playing && g_m.last_elapsed_time > 0.0) {
        double dt = now - g_m.last_elapsed_time;
        if (dt > 0.0 && dt < 5.0) {
            g_m.current_elapsed_sec += dt;
            if (g_m.current_elapsed_sec > g_m.duration_sec) {
                g_m.current_elapsed_sec = g_m.duration_sec;
            }
        }
    }
    g_m.last_elapsed_time = now;
    return g_m.current_elapsed_sec;
}

static void get_chrome_y_locked(float *bar_y, float *trans_y, float *vol_y, float *bot_y) {
    float p = g_m.panel_t;
    if (bar_y)   *bar_y   = lerp_f(624.0f, 672.0f, p);
    if (trans_y) *trans_y = lerp_f(724.0f, 748.0f, p);
    if (vol_y)   *vol_y   = lerp_f(812.0f, 822.0f, p);
    if (bot_y)   *bot_y   = 898.0f;
}

static int pill_offset_from_y(float vy) {
    float top = 263.0f;
    float bot = 493.0f;
    float frac = 1.0f - clamp_f((vy - top) / (bot - top), 0.0f, 1.0f);
    float raw_ms = PILL_MIN_MS + frac * (PILL_MAX_MS - PILL_MIN_MS);
    /* Imantacion suave al centro exacto 0.0s (2200 ms) */
    if (fabsf(raw_ms - PILL_BASE_MS) < 70.0f) return (int)PILL_BASE_MS;
    int ms = (int)lround(raw_ms / 50.0f) * 50;
    if (ms < (int)PILL_MIN_MS) ms = (int)PILL_MIN_MS;
    if (ms > (int)PILL_MAX_MS) ms = (int)PILL_MAX_MS;
    return ms;
}

static int hit_test_control_locked(float vx, float vy) {
    float bar_y = 0.0f, ty = 0.0f, vol_y = 0.0f, by = 0.0f;
    get_chrome_y_locked(&bar_y, &ty, &vol_y, &by);

    /* Pildora vertical de retraso en el borde derecho (solo en Letras) */
    if (g_m.view_mode == VIEW_LYRICS && g_m.lyrics_alpha > 0.25f) {
        float hit_left = lerp_f((float)MUSIC_UI_W - 34.0f, (float)MUSIC_UI_W - 58.0f, g_m.pill_expand);
        if (vx >= hit_left && vx <= (float)MUSIC_UI_W && vy >= 245.0f && vy <= 515.0f) {
            return MUSIC_ACT_OFFSET_PILL;
        }
    }

    /* Botones de transporte (<<  ||  >>) */
    float dy_t = vy - ty;
    float dx_prev = vx - 134.0f;
    if (dx_prev * dx_prev + dy_t * dy_t <= 38.0f * 38.0f) return MUSIC_ACT_PREV;

    float dx_play = vx - 270.0f;
    if (dx_play * dx_play + dy_t * dy_t <= 44.0f * 44.0f) return MUSIC_ACT_PLAYPAUSE;

    float dx_next = vx - 406.0f;
    if (dx_next * dx_next + dy_t * dy_t <= 38.0f * 38.0f) return MUSIC_ACT_NEXT;

    /* Barra de volumen interactiva (con altavoces izq/der) */
    if (vx >= 32.0f && vx <= 508.0f && fabsf(vy - vol_y) <= 22.0f) {
        return MUSIC_ACT_VOLUME;
    }

    /* Barra inferior: Letra (izq) y Cola/Historial (der) */
    if (fabsf(vy - by) <= 28.0f) {
        if (fabsf(vx - 104.0f) <= 44.0f) return MUSIC_ACT_LYRICS;
        if (fabsf(vx - 436.0f) <= 44.0f) return MUSIC_ACT_QUEUE;
    }
    return MUSIC_ACT_NONE;
}

static void draw_skip_tri(Gdiplus::Graphics &g, float x, float y, int dir, float sc, float alpha_mul, Gdiplus::Color base_col) {
    if (sc <= 0.02f || alpha_mul <= 0.02f) return;
    int a = (int)lround((float)base_col.GetA() * clamp_f(alpha_mul, 0.0f, 1.0f));
    if (a <= 0) return;
    if (a > 255) a = 255;
    Gdiplus::Color c((BYTE)a, base_col.GetR(), base_col.GetG(), base_col.GetB());
    float d = (dir >= 0) ? 1.0f : -1.0f;
    Gdiplus::PointF pts[3] = {
        Gdiplus::PointF(x - 9.4f * d * sc, y - 12.2f * sc),
        Gdiplus::PointF(x + 9.4f * d * sc, y),
        Gdiplus::PointF(x - 9.4f * d * sc, y + 12.2f * sc)
    };
    Gdiplus::SolidBrush br(c);
    g.FillPolygon(&br, pts, 3);
    float pw = 3.2f * sc;
    if (pw >= 0.45f) {
        Gdiplus::Pen pen(c, pw);
        pen.SetLineJoin(Gdiplus::LineJoinRound);
        g.DrawPolygon(&pen, pts, 3);
    }
}

static void draw_prev_icon(Gdiplus::Graphics &g, float cx, float cy, float anim_t, int anim_on, Gdiplus::Color col) {
    float slot_l = cx - 13.0f;
    float slot_r = cx + 9.0f;
    if (!anim_on || anim_t >= 0.999f) {
        draw_skip_tri(g, slot_l, cy, -1, 1.0f, 1.0f, col);
        draw_skip_tri(g, slot_r, cy, -1, 1.0f, 1.0f, col);
        return;
    }
    float t = clamp_f(anim_t, 0.0f, 1.0f);
    float p = 1.0f - powf(1.0f - t, 3.0f);
    /* Triangulo que sale por la izquierda encogiendose y desvaneciendose */
    draw_skip_tri(g, slot_l - 15.0f * p, cy, -1, powf(1.0f - p, 1.15f), clamp_f(1.0f - p * 1.30f, 0.0f, 1.0f), col);
    /* Triangulo central deslizandose de derecha a izquierda */
    draw_skip_tri(g, slot_r - 22.0f * p, cy, -1, 1.0f, 1.0f, col);
    /* Triangulo nuevo apareciendo y creciendo desde la derecha */
    draw_skip_tri(g, (slot_r + 15.0f) - 15.0f * p, cy, -1, powf(p, 0.72f), clamp_f(p * 1.40f, 0.0f, 1.0f), col);
}

static void draw_next_icon(Gdiplus::Graphics &g, float cx, float cy, float anim_t, int anim_on, Gdiplus::Color col) {
    float slot0 = cx - 9.0f;
    float slot1 = cx + 13.0f;
    if (!anim_on || anim_t >= 0.999f) {
        draw_skip_tri(g, slot0, cy, 1, 1.0f, 1.0f, col);
        draw_skip_tri(g, slot1, cy, 1, 1.0f, 1.0f, col);
        return;
    }
    float t = clamp_f(anim_t, 0.0f, 1.0f);
    float p = 1.0f - powf(1.0f - t, 3.0f);
    /* Triangulo nuevo apareciendo y creciendo desde la izquierda */
    draw_skip_tri(g, (slot0 - 15.0f) + 15.0f * p, cy, 1, powf(p, 0.72f), clamp_f(p * 1.40f, 0.0f, 1.0f), col);
    /* Triangulo central deslizandose de izquierda a derecha */
    draw_skip_tri(g, slot0 + 22.0f * p, cy, 1, 1.0f, 1.0f, col);
    /* Triangulo que sale por la derecha encogiendose y desvaneciendose */
    draw_skip_tri(g, slot1 + 15.0f * p, cy, 1, powf(1.0f - p, 1.15f), clamp_f(1.0f - p * 1.30f, 0.0f, 1.0f), col);
}

static float  g_mpp_val = 0.0f;
static float  g_mpp_vel = 0.0f;
static float  g_mpp_flash = 0.0f;
static int    g_mpp_inited = 0;
static int    g_mpp_prev_playing = 0;
static double g_mpp_last_sec = 0.0;

static double mpp_qpc_sec(void) {
    static LARGE_INTEGER freq = {};
    if (freq.QuadPart == 0) QueryPerformanceFrequency(&freq);
    LARGE_INTEGER now;
    QueryPerformanceCounter(&now);
    return (freq.QuadPart > 0) ? ((double)now.QuadPart / (double)freq.QuadPart) : ((double)GetTickCount64() / 1000.0);
}

extern "C" int music_ui_play_anim_active(void) {
    if (!g_mpp_inited) return 0;
    float tgt = g_mpp_prev_playing ? 1.0f : 0.0f;
    return (fabsf(tgt - g_mpp_val) > 0.003f || fabsf(g_mpp_vel) > 0.01f || g_mpp_flash > 0.008f) ? 1 : 0;
}

static void draw_play_pause_icon(Gdiplus::Graphics &g, float cx, float cy, int is_playing, Gdiplus::Color col) {
    double now_s = mpp_qpc_sec();
    float dt = (g_mpp_last_sec > 0.0) ? (float)(now_s - g_mpp_last_sec) : 0.016f;
    if (dt < 0.001f) dt = 0.001f;
    if (dt > 0.08f) dt = 0.08f;
    g_mpp_last_sec = now_s;

    float tgt = is_playing ? 1.0f : 0.0f;
    if (!g_mpp_inited) {
        g_mpp_val = tgt;
        g_mpp_vel = 0.0f;
        g_mpp_flash = 0.0f;
        g_mpp_prev_playing = is_playing ? 1 : 0;
        g_mpp_inited = 1;
    } else {
        if ((is_playing ? 1 : 0) != g_mpp_prev_playing) {
            g_mpp_prev_playing = is_playing ? 1 : 0;
            g_mpp_flash = 1.0f;
        }
        float rem = dt;
        while (rem > 0.0f) {
            float hstep = (rem > 0.004f) ? 0.004f : rem;
            float acc = 170.0f * (tgt - g_mpp_val) - 15.0f * g_mpp_vel;
            g_mpp_vel += acc * hstep;
            g_mpp_val += g_mpp_vel * hstep;
            rem -= hstep;
        }
        if (fabsf(tgt - g_mpp_val) < 0.002f && fabsf(g_mpp_vel) < 0.008f) {
            g_mpp_val = tgt;
            g_mpp_vel = 0.0f;
        }
        if (g_mpp_flash > 0.0f) {
            g_mpp_flash -= dt / 0.24f;
            if (g_mpp_flash < 0.0f) g_mpp_flash = 0.0f;
        }
    }

    int base_a = (int)col.GetA();
    if (g_mpp_flash > 0.01f) {
        float fl_e = g_mpp_flash * g_mpp_flash;
        float fr = 36.0f + 5.0f * (1.0f - g_mpp_flash);
        BYTE fa = (BYTE)lround((float)base_a * 0.42f * fl_e);
        Gdiplus::SolidBrush bfl(Gdiplus::Color(fa, 255, 255, 255));
        g.FillEllipse(&bfl, cx - fr, cy - fr, fr * 2.0f, fr * 2.0f);
    }

    float sc_play = 1.0f - g_mpp_val;
    float op_play = (sc_play < 0.0f) ? 0.0f : (sc_play > 1.0f ? 1.0f : sc_play);
    if (sc_play > 0.02f && op_play > 0.02f) {
        Gdiplus::GraphicsState gs = g.Save();
        g.TranslateTransform(cx, cy);
        g.ScaleTransform(sc_play, sc_play);
        BYTE pa = (BYTE)lround((float)base_a * op_play);
        Gdiplus::SolidBrush br(Gdiplus::Color(pa, col.GetR(), col.GetG(), col.GetB()));
        Gdiplus::PointF tri[3] = {
            Gdiplus::PointF(-13.0f, -21.0f),
            Gdiplus::PointF( 21.0f,   0.0f),
            Gdiplus::PointF(-13.0f,  21.0f)
        };
        g.FillPolygon(&br, tri, 3);
        g.Restore(gs);
    }

    float sc_pause = g_mpp_val;
    float op_pause = (sc_pause < 0.0f) ? 0.0f : (sc_pause > 1.0f ? 1.0f : sc_pause);
    if (sc_pause > 0.02f && op_pause > 0.02f) {
        Gdiplus::GraphicsState gs = g.Save();
        g.TranslateTransform(cx, cy);
        g.ScaleTransform(sc_pause, sc_pause);
        BYTE pa = (BYTE)lround((float)base_a * op_pause);
        Gdiplus::SolidBrush br(Gdiplus::Color(pa, col.GetR(), col.GetG(), col.GetB()));
        Gdiplus::GraphicsPath p1, p2;
        add_round_rect(p1, -17.5f, -21.0f, 12.0f, 42.0f, 3.5f);
        add_round_rect(p2,   5.5f, -21.0f, 12.0f, 42.0f, 3.5f);
        g.FillPath(&br, &p1);
        g.FillPath(&br, &p2);
        g.Restore(gs);
    }
}

static void draw_speaker_icon(Gdiplus::Graphics &g, float cx, float cy, int waves, Gdiplus::Color col) {
    Gdiplus::SolidBrush br(col);
    float sx = waves ? (cx - 5.5f) : cx;
    Gdiplus::PointF body[6] = {
        Gdiplus::PointF(sx - 6.5f, cy - 3.2f),
        Gdiplus::PointF(sx - 2.2f, cy - 3.2f),
        Gdiplus::PointF(sx + 2.8f, cy - 7.8f),
        Gdiplus::PointF(sx + 2.8f, cy + 7.8f),
        Gdiplus::PointF(sx - 2.2f, cy + 3.2f),
        Gdiplus::PointF(sx - 6.5f, cy + 3.2f)
    };
    g.FillPolygon(&br, body, 6);

    if (waves > 0) {
        Gdiplus::Pen pen(col, 1.8f);
        pen.SetStartCap(Gdiplus::LineCapRound);
        pen.SetEndCap(Gdiplus::LineCapRound);
        for (int i = 0; i < waves; i++) {
            float r = 4.6f + (float)i * 3.4f;
            g.DrawArc(&pen, sx + 2.2f - r, cy - r, r * 2.0f, r * 2.0f, -42.0f, 84.0f);
        }
    }
}

static void draw_lyrics_icon(Gdiplus::Graphics &g, float cx, float cy, int active, int hovered) {
    if (active || hovered) {
        Gdiplus::GraphicsPath pill;
        add_round_rect(pill, cx - 28.0f, cy - 20.0f, 56.0f, 40.0f, 12.0f);
        Gdiplus::SolidBrush pbr(active ? Gdiplus::Color(238, 255, 255, 255) : Gdiplus::Color(40, 255, 255, 255));
        g.FillPath(&pbr, &pill);
    }

    Gdiplus::Color fg = active ? Gdiplus::Color(255, 22, 22, 26) : Gdiplus::Color(210, 255, 255, 255);
    Gdiplus::Pen pen(fg, 2.3f);
    pen.SetLineJoin(Gdiplus::LineJoinRound);
    pen.SetStartCap(Gdiplus::LineCapRound);
    pen.SetEndCap(Gdiplus::LineCapRound);

    float x = cx - 14.5f, y = cy - 12.0f, w = 29.0f, h = 20.5f, r = 5.0f, d = r * 2.0f;
    Gdiplus::GraphicsPath bubble;
    bubble.AddArc(x + w - d, y + h - d, d, d, 0.0f, 90.0f);
    bubble.AddLine(x + w - r, y + h, x + 11.0f, y + h);
    bubble.AddLine(x + 11.0f, y + h, x + 4.5f, y + h + 5.5f);
    bubble.AddLine(x + 4.5f, y + h + 5.5f, x + 5.5f, y + h);
    bubble.AddArc(x, y + h - d, d, d, 90.0f, 90.0f);
    bubble.AddArc(x, y, d, d, 180.0f, 90.0f);
    bubble.AddArc(x + w - d, y, d, d, 270.0f, 90.0f);
    bubble.CloseFigure();
    g.DrawPath(&pen, &bubble);

    Gdiplus::SolidBrush qbr(fg);
    Gdiplus::Pen qpen(fg, 2.0f);
    qpen.SetStartCap(Gdiplus::LineCapRound);
    qpen.SetEndCap(Gdiplus::LineCapRound);
    float qxs[2] = { cx - 4.2f, cx + 4.0f };
    float qy = cy - 3.6f;
    for (int i = 0; i < 2; i++) {
        float qx = qxs[i];
        g.FillEllipse(&qbr, qx - 2.4f, qy - 2.4f, 4.8f, 4.8f);
        g.DrawArc(&qpen, qx - 4.2f, qy - 2.2f, 6.2f, 8.2f, -15.0f, 115.0f);
    }
}

static void draw_queue_icon(Gdiplus::Graphics &g, float cx, float cy, int active, int hovered) {
    if (active || hovered) {
        Gdiplus::GraphicsPath pill;
        add_round_rect(pill, cx - 28.0f, cy - 20.0f, 56.0f, 40.0f, 12.0f);
        Gdiplus::SolidBrush pbr(active ? Gdiplus::Color(238, 255, 255, 255) : Gdiplus::Color(40, 255, 255, 255));
        g.FillPath(&pbr, &pill);
    }
    Gdiplus::Color fg = active ? Gdiplus::Color(255, 22, 22, 26) : Gdiplus::Color(210, 255, 255, 255);
    Gdiplus::SolidBrush br(fg);
    Gdiplus::Pen pen(fg, 2.5f);
    pen.SetStartCap(Gdiplus::LineCapRound);
    pen.SetEndCap(Gdiplus::LineCapRound);

    float ys[3] = { cy - 8.5f, cy, cy + 8.5f };
    for (int i = 0; i < 3; i++) {
        g.FillEllipse(&br, cx - 14.0f, ys[i] - 2.2f, 4.4f, 4.4f);
        g.DrawLine(&pen, cx - 5.5f, ys[i], cx + 14.0f, ys[i]);
    }
}

static void draw_airplay_mini_icon(Gdiplus::Graphics &g, float cx, float cy, Gdiplus::Color col) {
    Gdiplus::Pen pen(col, 2.0f);
    pen.SetStartCap(Gdiplus::LineCapRound);
    pen.SetEndCap(Gdiplus::LineCapRound);
    float x = cx - 11.0f, y = cy - 9.0f, w = 22.0f, h = 14.5f;
    Gdiplus::GraphicsPath fp;
    fp.AddLine(cx - 4.2f, y + h, x + 2.5f, y + h);
    fp.AddArc(x, y + h - 5.0f, 5.0f, 5.0f, 90.0f, 90.0f);
    fp.AddArc(x, y, 5.0f, 5.0f, 180.0f, 90.0f);
    fp.AddArc(x + w - 5.0f, y, 5.0f, 5.0f, 270.0f, 90.0f);
    fp.AddArc(x + w - 5.0f, y + h - 5.0f, 5.0f, 5.0f, 0.0f, 90.0f);
    fp.AddLine(x + w - 2.5f, y + h, cx + 4.2f, y + h);
    g.DrawPath(&pen, &fp);

    Gdiplus::SolidBrush br(col);
    Gdiplus::PointF tri[3] = {
        Gdiplus::PointF(cx, y + h - 2.0f),
        Gdiplus::PointF(cx - 6.2f, y + h + 6.2f),
        Gdiplus::PointF(cx + 6.2f, y + h + 6.2f)
    };
    g.FillPolygon(&br, tri, 3);
}

static void draw_cover_art_fast(Gdiplus::Graphics &g, float x, float y, float sz, float p, float play_sc) {
    float sh_a = clamp_f(1.0f - p * 1.8f, 0.0f, 1.0f);
    if (sh_a > 0.02f && g_m.shadow_bmp) {
        float lift = clamp_f((play_sc - 0.78f) / 0.22f, 0.0f, 1.0f);
        float pad_s = sz * (22.0f / 84.0f);
        Gdiplus::ColorMatrix cm = {{
            {1.0f, 0.0f, 0.0f, 0.0f, 0.0f},
            {0.0f, 1.0f, 0.0f, 0.0f, 0.0f},
            {0.0f, 0.0f, 1.0f, 0.0f, 0.0f},
            {0.0f, 0.0f, 0.0f, sh_a * lerp_f(0.30f, 0.64f, lift), 0.0f},
            {0.0f, 0.0f, 0.0f, 0.0f, 1.0f}
        }};
        Gdiplus::ImageAttributes ia;
        ia.SetColorMatrix(&cm, Gdiplus::ColorMatrixFlagsDefault, Gdiplus::ColorAdjustTypeBitmap);
        g.SetInterpolationMode(Gdiplus::InterpolationModeBilinear);
        g.DrawImage(
            g_m.shadow_bmp,
            Gdiplus::RectF(x - pad_s, y - pad_s + lerp_f(6.0f, 15.0f, lift) * sh_a, sz + pad_s * 2.0f, sz + pad_s * 2.0f),
            0.0f, 0.0f, 128.0f, 128.0f,
            Gdiplus::UnitPixel, &ia
        );
    }

    float rad = lerp_f(20.0f, 10.0f, p) * clamp_f(play_sc, 0.80f, 1.0f);
    Gdiplus::GraphicsPath clip_path;
    add_round_rect(clip_path, x, y, sz, sz, rad);

    if (g_m.cover_raw_bmp) {
        int in_motion = (p > 0.004f && p < 0.996f) ||
                        (fabsf(play_sc - 1.0f) > 0.002f && fabsf(play_sc - 0.80f) > 0.002f);
        g.SetInterpolationMode(in_motion ? Gdiplus::InterpolationModeBilinear : Gdiplus::InterpolationModeHighQualityBilinear);
        Gdiplus::TextureBrush tb(g_m.cover_raw_bmp, Gdiplus::WrapModeClamp);
        float sc = sz / (float)g_m.cover_raw_bmp->GetWidth();
        Gdiplus::Matrix mtx(sc, 0.0f, 0.0f, sc, x, y);
        tb.SetTransform(&mtx);
        g.FillPath(&tb, &clip_path);

        Gdiplus::Pen rim(Gdiplus::Color(42, 255, 255, 255), 1.2f);
        g.DrawPath(&rim, &clip_path);
        return;
    }

    Gdiplus::GraphicsState saved = g.Save();
    g.SetClip(&clip_path);
    Gdiplus::LinearGradientBrush card_bg(
        Gdiplus::PointF(x, y), Gdiplus::PointF(x + sz, y + sz),
        Gdiplus::Color(255, 250, 65, 95), Gdiplus::Color(255, 224, 38, 86)
    );
    g.FillRectangle(&card_bg, x, y, sz, sz);

    Gdiplus::SolidBrush note_br(Gdiplus::Color(235, 255, 255, 255));
    float cx = x + sz * 0.5f, cy = y + sz * 0.5f;
    float sc = sz / 560.0f;
    g.FillEllipse(&note_br, cx - 80.0f * sc, cy + 44.0f * sc, 58.0f * sc, 42.0f * sc);
    g.FillEllipse(&note_br, cx + 26.0f * sc, cy + 24.0f * sc, 58.0f * sc, 42.0f * sc);
    g.FillRectangle(&note_br, cx - 34.0f * sc, cy - 86.0f * sc, 14.0f * sc, 146.0f * sc);
    g.FillRectangle(&note_br, cx + 72.0f * sc, cy - 106.0f * sc, 14.0f * sc, 146.0f * sc);
    Gdiplus::PointF beam[4] = {
        Gdiplus::PointF(cx - 34.0f * sc, cy - 86.0f * sc),
        Gdiplus::PointF(cx + 86.0f * sc, cy - 106.0f * sc),
        Gdiplus::PointF(cx + 86.0f * sc, cy - 72.0f * sc),
        Gdiplus::PointF(cx - 34.0f * sc, cy - 52.0f * sc)
    };
    g.FillPolygon(&note_br, beam, 4);
    g.Restore(saved);
}

static void draw_offset_pill(Gdiplus::Graphics &g, int w, float alpha_mul, const Gdiplus::FontFamily *uff) {
    if (alpha_mul <= 0.02f) return;
    float e = g_m.pill_expand;
    float pw = lerp_f(6.5f, 28.0f, e);
    float ph = lerp_f(96.0f, 230.0f, e);
    float cy = 378.0f;
    float px = (float)w - lerp_f(11.0f, 42.0f, e);
    float py = cy - ph * 0.5f;
    float rad = pw * 0.5f;

    Gdiplus::GraphicsPath track;
    add_round_rect(track, px, py, pw, ph, rad);

    BYTE bg_a = (BYTE)(lerp_f(72.0f, 68.0f, e) * alpha_mul);
    Gdiplus::SolidBrush tr_br(Gdiplus::Color(bg_a, 255, 255, 255));
    g.FillPath(&tr_br, &track);

    float frac = clamp_f(((float)g_m.lyrics_offset_ms - PILL_MIN_MS) / (PILL_MAX_MS - PILL_MIN_MS), 0.0f, 1.0f);
    float fill_h = ph * frac;
    if (fill_h > 1.0f) {
        Gdiplus::GraphicsState saved = g.Save();
        g.SetClip(&track);
        BYTE fg_a = (BYTE)(lerp_f(120.0f, 238.0f, e) * alpha_mul);
        Gdiplus::SolidBrush fl_br(Gdiplus::Color(fg_a, 255, 255, 255));
        g.FillRectangle(&fl_br, px, py + ph - fill_h, pw, fill_h + 1.0f);
        g.Restore(saved);
    }

    if (e > 0.12f) {
        /* Marca sutil en el centro exacto indicando 0.0s (referencia 2.2s) */
        float mid_y = py + ph * 0.5f;
        Gdiplus::Pen mid_pen(Gdiplus::Color((BYTE)(125.0f * e * alpha_mul), 20, 20, 24), 1.6f);
        g.DrawLine(&mid_pen, px + 5.0f, mid_y, px + pw - 5.0f, mid_y);

        Gdiplus::Pen rim(Gdiplus::Color((BYTE)(55.0f * e * alpha_mul), 255, 255, 255), 1.0f);
        g.DrawPath(&rim, &track);

        wchar_t lbl[32];
        int rel_ms = g_m.lyrics_offset_ms - (int)PILL_BASE_MS;
        float rel_sec = (float)rel_ms / 1000.0f;
        if (abs(rel_ms) < 25) swprintf(lbl, 32, L"0.0s");
        else swprintf(lbl, 32, (rel_ms > 0) ? L"+%.1fs" : L"%.1fs", rel_sec);

        float bw = 60.0f, bh = 26.0f;
        float bx = px - bw - 10.0f;
        float by = clamp_f(py + ph - fill_h - bh * 0.5f, py, py + ph - bh);

        Gdiplus::GraphicsPath bp;
        add_round_rect(bp, bx, by, bw, bh, 8.0f);
        Gdiplus::SolidBrush bbg(Gdiplus::Color((BYTE)(185.0f * e * alpha_mul), 16, 16, 20));
        g.FillPath(&bbg, &bp);
        Gdiplus::Pen bpen(Gdiplus::Color((BYTE)(50.0f * e * alpha_mul), 255, 255, 255), 1.0f);
        g.DrawPath(&bpen, &bp);

        Gdiplus::Font f_lbl(uff, 13.5f, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
        Gdiplus::SolidBrush btxt(Gdiplus::Color((BYTE)(245.0f * e * alpha_mul), 255, 255, 255));
        Gdiplus::StringFormat sf;
        sf.SetAlignment(Gdiplus::StringAlignmentCenter);
        sf.SetLineAlignment(Gdiplus::StringAlignmentCenter);
        g.DrawString(lbl, -1, &f_lbl, Gdiplus::RectF(bx, by, bw, bh), &sf, &btxt);
    }
}

static int compute_vol_steps_locked(void) {
    int cur_step = (int)lround(g_m.iphone_vol_frac * 16.0f);
    int tgt_step = (int)lround(g_m.volume_frac * 16.0f);
    int delta = tgt_step - cur_step;
    if (tgt_step == 0 && cur_step > 0) delta -= 1;
    if (tgt_step == 16 && cur_step < 16) delta += 1;
    return delta;
}

extern "C" int music_ui_init(const char *device_name, MusicRedrawNotifyCb on_redraw) {
    g_m.lock_ready = 0;
    InitializeCriticalSection(&g_m.lock);
    g_m.lock_ready = 1;
    g_m.on_redraw = on_redraw;
    g_m.is_playing = 1;
    g_m.optimistic_until_ms = 0;
    g_m.vol_lock_until_ms = 0;
    g_m.pause_pending_since_ms = 0;
    g_m.skip_grace_until_ms = 0;
    g_m.track_changed_ms = 0;
    g_m.pause_pending_since_ms = 0;
    g_m.skip_grace_until_ms = 0;
    g_m.view_mode = VIEW_PLAYER;
    g_m.hover_btn = MUSIC_ACT_NONE;
    g_m.pressed_btn = MUSIC_ACT_NONE;
    g_m.panel_t = 0.0f;
    g_m.panel_v = 0.0f;
    g_m.cover_play_scale = 1.0f;
    g_m.cover_play_vel = 0.0f;
    g_m.lyrics_alpha = 0.0f;
    g_m.queue_alpha = 0.0f;
    g_m.prev_anim_t = 1.0f;
    g_m.prev_anim_on = 0;
    g_m.prev_flash = 0.0f;
    g_m.next_anim_t = 1.0f;
    g_m.next_anim_on = 0;
    g_m.next_flash = 0.0f;
    g_m.volume_frac = 1.0f;
    g_m.volume_vis_frac = 1.0f;
    g_m.iphone_vol_frac = 1.0f;
    g_m.dragging_vol = 0;
    g_m.vol_expand = 0.0f;
    g_m.dragging_pill = 0;
    g_m.pill_hovered = 0;
    g_m.pill_expand = 0.0f;
    g_m.prev_anim_t = 1.0f;
    g_m.prev_anim_on = 0;
    g_m.prev_flash = 0.0f;
    g_m.next_anim_t = 1.0f;
    g_m.next_anim_on = 0;
    g_m.next_flash = 0.0f;
    g_m.pill_active_until_ms = 0;
    g_m.cover_raw_bmp = NULL;
    g_m.shadow_bmp = NULL;
    g_m.blur_bg_bmp = NULL;
    g_m.bg_cache_bgra = NULL;
    g_m.bg_cache_dirty = 1;
    g_m.has_progress = 0;
    g_m.last_elapsed_time = 0.0;
    g_m.lyrics_gen = 0;
    g_m.lyrics_loading = 0;
    g_m.lyrics_synced = 0;
    g_m.lyrics_measured = 0;
    g_m.lyrics_offset_ms = 2200;
    g_m.lyrics_scroll_offset = 0.0f;
    g_m.scroll_initialized = 0;
    g_m.last_anim_time = 0.0;
    g_m.is_animating = 0;
    g_m.queue_scroll_offset = 0.0f;
    snprintf(g_m.device_name, sizeof(g_m.device_name), "%s", device_name ? device_name : "AirPlay");

    Gdiplus::GdiplusStartupInput si;
    if (Gdiplus::GdiplusStartup(&g_m.gdiplus_token, &si, NULL) != Gdiplus::Ok) {
        g_m.gdiplus_token = 0;
        return -1;
    }
    g_m.shadow_bmp = build_soft_shadow_bmp();
    return 0;
}

extern "C" int music_ui_set_metadata(const char *title, const char *artist, const char *album) {
    if (!g_m.lock_ready) return 0;
    const char *nt = title ? title : "";
    const char *na = artist ? artist : "";
    const char *nal = album ? album : "";

    int changed = 0;
    int gen_to_fetch = 0;

    EnterCriticalSection(&g_m.lock);
    if (strcmp(g_m.title, nt) != 0 || strcmp(g_m.artist, na) != 0 || strcmp(g_m.album, nal) != 0) {
        int was_empty = (g_m.title[0] == '\0');
        changed = 1;
        snprintf(g_m.title, sizeof(g_m.title), "%s", nt);
        snprintf(g_m.artist, sizeof(g_m.artist), "%s", na);
        snprintf(g_m.album, sizeof(g_m.album), "%s", nal);

        ULONGLONG now_ms = GetTickCount64();
        int keep_initial_prog = (was_empty && g_m.has_progress && g_m.last_progress_ms != 0 &&
                                 (now_ms - g_m.last_progress_ms) < 4000);
        if (!keep_initial_prog) {
            if (g_m.has_progress) {
                g_m.prev_prog_start = g_m.last_prog_start;
                g_m.prev_prog_end = g_m.last_prog_end;
                g_m.had_prev_track_progress = 1;
            }
            g_m.has_progress = 0;
            g_m.current_elapsed_sec = 0.0;
            g_m.last_elapsed_time = qpc_sec();
        }
        g_m.track_changed_ms = now_ms;
        g_m.skip_grace_until_ms = now_ms + 1100;
        if (g_m.pause_pending_since_ms != 0) g_m.pause_pending_since_ms = now_ms;

        g_m.lyrics_gen++;
        gen_to_fetch = g_m.lyrics_gen;
        g_m.lyrics.clear();
        g_m.lyrics_synced = 0;
        g_m.lyrics_measured = 0;
        g_m.lyrics_scroll_offset = 0.0f;
        g_m.scroll_initialized = 0;
        g_m.is_animating = 1;
        g_m.lyrics_loading = (nt[0] != '\0') ? 1 : 0;

        if (nt[0] != '\0') {
            std::wstring wt = utf8_to_wstr(nt);
            std::wstring wa = utf8_to_wstr(na);
            if (g_m.history.empty() || g_m.history[0].title != wt || g_m.history[0].artist != wa) {
                HistoryTrack ht;
                ht.title = wt;
                ht.artist = wa;
                g_m.history.insert(g_m.history.begin(), ht);
                if (g_m.history.size() > 30) g_m.history.pop_back();
            }
        }
    }
    LeaveCriticalSection(&g_m.lock);

    if (changed && gen_to_fetch > 0 && nt[0] != '\0') {
        lyrics_fetch_async(gen_to_fetch, nt, na, nal, on_lyrics_loaded);
    }
    return changed;
}

extern "C" void music_ui_set_coverart(const uint8_t *img_bytes, int len) {
    if (!g_m.lock_ready || !g_m.gdiplus_token) return;

    Gdiplus::Bitmap *owned_raw = NULL;
    Gdiplus::Bitmap *owned_blur = NULL;

    if (img_bytes && len > 0) {
        HGLOBAL hmem = GlobalAlloc(GMEM_MOVEABLE, (SIZE_T)len);
        if (hmem) {
            void *ptr = GlobalLock(hmem);
            if (ptr) {
                memcpy(ptr, img_bytes, (size_t)len);
                GlobalUnlock(hmem);
            }
            IStream *stream = NULL;
            if (SUCCEEDED(CreateStreamOnHGlobal(hmem, TRUE, &stream)) && stream) {
                Gdiplus::Bitmap *tmp = Gdiplus::Bitmap::FromStream(stream, FALSE);
                if (tmp && tmp->GetLastStatus() == Gdiplus::Ok) {
                    owned_raw  = bake_square_cover(tmp, 468);
                    owned_blur = build_blurred_backdrop(tmp);
                }
                delete tmp;
                stream->Release();
            } else {
                GlobalFree(hmem);
            }
        }
    }

    EnterCriticalSection(&g_m.lock);
    delete g_m.cover_raw_bmp;
    delete g_m.blur_bg_bmp;
    g_m.cover_raw_bmp = owned_raw;
    g_m.blur_bg_bmp = owned_blur;
    g_m.bg_cache_dirty = 1;
    LeaveCriticalSection(&g_m.lock);
}

extern "C" void music_ui_set_progress(uint32_t start, uint32_t curr, uint32_t end) {
    if (!g_m.lock_ready) return;
    EnterCriticalSection(&g_m.lock);
    ULONGLONG now_ms = GetTickCount64();
    uint32_t span = end - start;
    if (span > 0 && span < (44100u * 3600u * 12u)) {
        double dur = (double)span / 44100.0;
        uint32_t rel = curr - start;
        double el = (rel <= span + 44100u * 5u) ? ((double)rel / 44100.0) : 0.0;
        if (el > dur) el = dur;

        if (!g_m.has_progress && g_m.had_prev_track_progress &&
            (now_ms - g_m.track_changed_ms) < 1200) {
            int64_t ds = (int64_t)start - (int64_t)g_m.prev_prog_start;
            int64_t de = (int64_t)end - (int64_t)g_m.prev_prog_end;
            if (ds < 0) ds = -ds;
            if (de < 0) de = -de;
            if (ds < 22050 && de < 22050) {
                LeaveCriticalSection(&g_m.lock);
                return;
            }
        }

        g_m.duration_sec = dur;
        g_m.current_elapsed_sec = el;
        g_m.last_elapsed_time = qpc_sec();
        g_m.last_progress_ms = now_ms;
        g_m.last_prog_start = start;
        g_m.last_prog_end = end;
        g_m.has_progress = 1;
        g_m.is_animating = 1;
    } else {
        g_m.has_progress = 0;
    }
    LeaveCriticalSection(&g_m.lock);
}

extern "C" void music_ui_set_lyrics_offset_ms(int offset_ms) {
    if (!g_m.lock_ready) return;
    EnterCriticalSection(&g_m.lock);
    g_m.lyrics_offset_ms = offset_ms;
    g_m.is_animating = 1;
    LeaveCriticalSection(&g_m.lock);
}

extern "C" int music_ui_get_lyrics_offset_ms(void) {
    if (!g_m.lock_ready) return 2200;
    EnterCriticalSection(&g_m.lock);
    int v = g_m.lyrics_offset_ms;
    LeaveCriticalSection(&g_m.lock);
    return v;
}

extern "C" void music_ui_set_volume_frac(float frac) {
    if (!g_m.lock_ready) return;
    EnterCriticalSection(&g_m.lock);
    float c = clamp_f(frac, 0.0f, 1.0f);
    g_m.iphone_vol_frac = c;
    if (!g_m.dragging_vol && GetTickCount64() >= g_m.vol_lock_until_ms) {
        if (fabsf(g_m.volume_frac - c) > 0.002f) {
            g_m.is_animating = 1;
        }
        g_m.volume_frac = c;
    }
    LeaveCriticalSection(&g_m.lock);
}

extern "C" void music_ui_set_local_volume_frac(float frac) {
    if (!g_m.lock_ready) return;
    EnterCriticalSection(&g_m.lock);
    float c = clamp_f(frac, 0.0f, 1.0f);
    if (!g_m.dragging_vol) {
        if (fabsf(g_m.volume_frac - c) > 0.002f) {
            g_m.is_animating = 1;
        }
        g_m.volume_frac = c;
    }
    LeaveCriticalSection(&g_m.lock);
}

extern "C" void music_ui_report_iphone_volume(float frac) {
    if (!g_m.lock_ready) return;
    EnterCriticalSection(&g_m.lock);
    g_m.iphone_vol_frac = clamp_f(frac, 0.0f, 1.0f);
    LeaveCriticalSection(&g_m.lock);
}

extern "C" void music_ui_nudge_iphone_vol_step(int dir) {
    if (!g_m.lock_ready || dir == 0) return;
    EnterCriticalSection(&g_m.lock);
    float step = (dir > 0) ? (1.0f / 16.0f) : -(1.0f / 16.0f);
    g_m.iphone_vol_frac = clamp_f(g_m.iphone_vol_frac + step, 0.0f, 1.0f);
    LeaveCriticalSection(&g_m.lock);
}

extern "C" float music_ui_get_volume_frac(void) {
    if (!g_m.lock_ready) return 1.0f;
    EnterCriticalSection(&g_m.lock);
    float v = g_m.volume_frac;
    LeaveCriticalSection(&g_m.lock);
    return v;
}

extern "C" float music_ui_get_iphone_vol_frac(void) {
    if (!g_m.lock_ready) return 1.0f;
    EnterCriticalSection(&g_m.lock);
    float v = g_m.iphone_vol_frac;
    LeaveCriticalSection(&g_m.lock);
    return v;
}

extern "C" int music_ui_has_content(int *out_has_meta, int *out_has_art) {
    int hm = 0, ha = 0;
    if (g_m.lock_ready) {
        EnterCriticalSection(&g_m.lock);
        hm = (g_m.title[0] != '\0' || g_m.artist[0] != '\0') ? 1 : 0;
        ha = (g_m.cover_raw_bmp != NULL) ? 1 : 0;
        LeaveCriticalSection(&g_m.lock);
    }
    if (out_has_meta) *out_has_meta = hm;
    if (out_has_art) *out_has_art = ha;
    return (hm || ha) ? 1 : 0;
}

extern "C" void music_ui_set_playing_state(int is_playing, int force_now) {
    if (!g_m.lock_ready) return;
    EnterCriticalSection(&g_m.lock);
    ULONGLONG now_ms = GetTickCount64();
    if (!force_now && now_ms < g_m.optimistic_until_ms) {
        LeaveCriticalSection(&g_m.lock);
        return;
    }
    int next_p = is_playing ? 1 : 0;
    if (next_p) {
        g_m.pause_pending_since_ms = 0;
    } else if (!force_now && g_m.is_playing) {
        ULONGLONG grace = ((now_ms < g_m.skip_grace_until_ms) ||
                           (g_m.track_changed_ms != 0 && (now_ms - g_m.track_changed_ms) < 1200))
                          ? 1050ULL : 450ULL;
        if (g_m.pause_pending_since_ms == 0) {
            g_m.pause_pending_since_ms = now_ms;
            LeaveCriticalSection(&g_m.lock);
            return;
        }
        if ((now_ms - g_m.pause_pending_since_ms) < grace) {
            LeaveCriticalSection(&g_m.lock);
            return;
        }
        g_m.pause_pending_since_ms = 0;
    } else {
        g_m.pause_pending_since_ms = 0;
    }
    get_elapsed_locked();
    if (g_m.is_playing != next_p) {
        g_m.is_playing = next_p;
        g_m.is_animating = 1;
        g_m.last_anim_time = qpc_sec();
    }
    g_m.last_elapsed_time = qpc_sec();
    if (force_now) g_m.optimistic_until_ms = 0;
    LeaveCriticalSection(&g_m.lock);
}

extern "C" void music_ui_toggle_play_optimistic(void) {
    if (!g_m.lock_ready) return;
    EnterCriticalSection(&g_m.lock);
    get_elapsed_locked();
    g_m.is_playing = !g_m.is_playing;
    g_m.pause_pending_since_ms = 0;
    g_m.skip_grace_until_ms = 0;
    g_m.is_animating = 1;
    g_m.last_anim_time = qpc_sec();
    g_m.last_elapsed_time = qpc_sec();
    g_m.optimistic_until_ms = GetTickCount64() + 750;
    LeaveCriticalSection(&g_m.lock);
}

extern "C" int music_ui_recommended_tick_ms(void) {
    if (!g_m.lock_ready) return 150;
    int ms = 150;
    EnterCriticalSection(&g_m.lock);
    ULONGLONG now_ms = GetTickCount64();
    int pill_pending_hide = (g_m.pill_expand > 0.01f && !g_m.dragging_pill && !g_m.pill_hovered && now_ms >= g_m.pill_active_until_ms);
    int pill_waiting_hide = (g_m.pill_expand > 0.01f && !g_m.dragging_pill && !g_m.pill_hovered && now_ms < g_m.pill_active_until_ms);
    if (g_m.is_animating || g_m.dragging_vol || g_m.dragging_pill || pill_pending_hide ||
        g_m.prev_anim_on || g_m.prev_flash > 0.005f || g_m.next_anim_on || g_m.next_flash > 0.005f) {
        ms = 12;
    } else if (pill_waiting_hide || (g_m.pause_pending_since_ms != 0 && g_m.is_playing) || (g_m.view_mode == VIEW_LYRICS && g_m.lyrics_synced)) {
        ms = 30;
    }
    LeaveCriticalSection(&g_m.lock);
    return ms;
}

extern "C" int music_ui_hit_test(float vx, float vy) {
    if (!g_m.lock_ready) return MUSIC_ACT_NONE;
    EnterCriticalSection(&g_m.lock);
    int hit = hit_test_control_locked(vx, vy);
    LeaveCriticalSection(&g_m.lock);
    return hit;
}

extern "C" int music_ui_on_mouse_move(float vx, float vy, int *out_vol_changed) {
    if (out_vol_changed) *out_vol_changed = 0;
    if (!g_m.lock_ready) return 0;
    int need_redraw = 0;
    int hand = 0;
    EnterCriticalSection(&g_m.lock);
    ULONGLONG now_ms = GetTickCount64();

    if (g_m.dragging_vol) {
        g_m.volume_frac = clamp_f((vx - 74.0f) / 392.0f, 0.0f, 1.0f);
        g_m.is_animating = 1;
        need_redraw = 1;
        hand = 1;
        if (out_vol_changed) *out_vol_changed = 1;
    } else if (g_m.dragging_pill) {
        g_m.lyrics_offset_ms = pill_offset_from_y(vy);
        g_m.pill_active_until_ms = now_ms + 500;
        g_m.is_animating = 1;
        need_redraw = 1;
        hand = 1;
    } else {
        int hit = hit_test_control_locked(vx, vy);
        if (g_m.hover_btn != hit) {
            g_m.hover_btn = hit;
            g_m.is_animating = 1;
            need_redraw = 1;
        }
        int ph = (hit == MUSIC_ACT_OFFSET_PILL) ? 1 : 0;
        if (g_m.pill_hovered != ph) {
            g_m.pill_hovered = ph;
            if (!ph) g_m.pill_active_until_ms = now_ms + 500;
            g_m.is_animating = 1;
            need_redraw = 1;
        }
        hand = (hit != MUSIC_ACT_NONE) ? 1 : 0;
    }
    LeaveCriticalSection(&g_m.lock);
    if (need_redraw) return hand ? 2 : 1;
    return hand ? 3 : 0;
}

extern "C" void music_ui_on_mouse_leave(void) {
    if (!g_m.lock_ready) return;
    EnterCriticalSection(&g_m.lock);
    g_m.hover_btn = MUSIC_ACT_NONE;
    if (g_m.pill_hovered) {
        g_m.pill_hovered = 0;
        g_m.pill_active_until_ms = GetTickCount64() + 500;
    }
    g_m.is_animating = 1;
    LeaveCriticalSection(&g_m.lock);
}

extern "C" int music_ui_on_mouse_down(float vx, float vy, int *out_vol_changed) {
    if (out_vol_changed) *out_vol_changed = 0;
    if (!g_m.lock_ready) return MUSIC_ACT_NONE;
    EnterCriticalSection(&g_m.lock);
    int hit = hit_test_control_locked(vx, vy);
    g_m.pressed_btn = hit;
    if (hit == MUSIC_ACT_VOLUME) {
        g_m.dragging_vol = 1;
        g_m.volume_frac = clamp_f((vx - 74.0f) / 392.0f, 0.0f, 1.0f);
        g_m.is_animating = 1;
        if (out_vol_changed) *out_vol_changed = 1;
    } else if (hit == MUSIC_ACT_OFFSET_PILL) {
        g_m.dragging_pill = 1;
        g_m.pill_hovered = 1;
        g_m.pill_active_until_ms = GetTickCount64() + 500;
        g_m.lyrics_offset_ms = pill_offset_from_y(vy);
        g_m.is_animating = 1;
    }
    LeaveCriticalSection(&g_m.lock);
    return hit;
}

extern "C" int music_ui_on_mouse_up(float vx, float vy, int *out_offset_changed, int *out_vol_steps) {
    if (out_offset_changed) *out_offset_changed = 0;
    if (out_vol_steps) *out_vol_steps = 0;
    if (!g_m.lock_ready) return MUSIC_ACT_NONE;

    int result = MUSIC_ACT_NONE;
    EnterCriticalSection(&g_m.lock);
    ULONGLONG now_ms = GetTickCount64();

    if (g_m.dragging_vol) {
        g_m.dragging_vol = 0;
        g_m.vol_lock_until_ms = now_ms + 1100;
        g_m.is_animating = 1;
        int steps = compute_vol_steps_locked();
        if (out_vol_steps) *out_vol_steps = steps;
        result = MUSIC_ACT_VOLUME;
    } else if (g_m.dragging_pill) {
        g_m.dragging_pill = 0;
        int cur_hit = hit_test_control_locked(vx, vy);
        g_m.pill_hovered = (cur_hit == MUSIC_ACT_OFFSET_PILL) ? 1 : 0;
        g_m.pill_active_until_ms = now_ms + 500;
        g_m.is_animating = 1;
        if (out_offset_changed) *out_offset_changed = 1;
        result = MUSIC_ACT_OFFSET_PILL;
    } else {
        int hit = hit_test_control_locked(vx, vy);
        int act = (hit == g_m.pressed_btn) ? hit : MUSIC_ACT_NONE;
        if (act == MUSIC_ACT_PREV) {
            g_m.prev_anim_t = 0.0f;
            g_m.prev_anim_on = 1;
            g_m.prev_flash = 1.0f;
            g_m.skip_grace_until_ms = now_ms + 1200;
            g_m.is_animating = 1;
            g_m.last_anim_time = qpc_sec();
        } else if (act == MUSIC_ACT_NEXT) {
            g_m.next_anim_t = 0.0f;
            g_m.next_anim_on = 1;
            g_m.next_flash = 1.0f;
            g_m.skip_grace_until_ms = now_ms + 1200;
            g_m.is_animating = 1;
            g_m.last_anim_time = qpc_sec();
        } else if (act == MUSIC_ACT_LYRICS) {
            g_m.view_mode = (g_m.view_mode == VIEW_LYRICS) ? VIEW_PLAYER : VIEW_LYRICS;
            g_m.lyrics_scroll_offset = 0.0f;
            g_m.scroll_initialized = 0;
            g_m.is_animating = 1;
            g_m.last_anim_time = qpc_sec();
        } else if (act == MUSIC_ACT_QUEUE) {
            g_m.view_mode = (g_m.view_mode == VIEW_QUEUE) ? VIEW_PLAYER : VIEW_QUEUE;
            g_m.queue_scroll_offset = 0.0f;
            g_m.is_animating = 1;
            g_m.last_anim_time = qpc_sec();
        }
        result = act;
    }
    g_m.pressed_btn = MUSIC_ACT_NONE;
    LeaveCriticalSection(&g_m.lock);
    return result;
}

extern "C" void music_ui_toggle_lyrics(void) {
    if (!g_m.lock_ready) return;
    EnterCriticalSection(&g_m.lock);
    g_m.view_mode = (g_m.view_mode == VIEW_LYRICS) ? VIEW_PLAYER : VIEW_LYRICS;
    g_m.lyrics_scroll_offset = 0.0f;
    g_m.scroll_initialized = 0;
    g_m.skip_grace_until_ms = GetTickCount64() + 1200;
    g_m.is_animating = 1;
    g_m.last_anim_time = qpc_sec();
    LeaveCriticalSection(&g_m.lock);
}

extern "C" void music_ui_toggle_queue(void) {
    if (!g_m.lock_ready) return;
    EnterCriticalSection(&g_m.lock);
    g_m.view_mode = (g_m.view_mode == VIEW_QUEUE) ? VIEW_PLAYER : VIEW_QUEUE;
    g_m.queue_scroll_offset = 0.0f;
    g_m.is_animating = 1;
    g_m.last_anim_time = qpc_sec();
    LeaveCriticalSection(&g_m.lock);
}

extern "C" void music_ui_nudge_offset_ms(int delta_ms) {
    if (!g_m.lock_ready) return;
    EnterCriticalSection(&g_m.lock);
    int v = g_m.lyrics_offset_ms + delta_ms;
    if (v < (int)PILL_MIN_MS) v = (int)PILL_MIN_MS;
    if (v > (int)PILL_MAX_MS) v = (int)PILL_MAX_MS;
    g_m.lyrics_offset_ms = v;
    g_m.pill_active_until_ms = GetTickCount64() + 900;
    g_m.is_animating = 1;
    LeaveCriticalSection(&g_m.lock);
}

extern "C" void music_ui_trigger_skip_anim(int dir) {
    if (!g_m.lock_ready || dir == 0) return;
    EnterCriticalSection(&g_m.lock);
    if (dir < 0) {
        g_m.prev_anim_t = 0.0f;
        g_m.prev_anim_on = 1;
        g_m.prev_flash = 1.0f;
    } else {
        g_m.next_anim_t = 0.0f;
        g_m.next_anim_on = 1;
        g_m.next_flash = 1.0f;
    }
    g_m.is_animating = 1;
    g_m.last_anim_time = qpc_sec();
    LeaveCriticalSection(&g_m.lock);
}

extern "C" int music_ui_on_scroll(float vx, float vy, int wheel_delta, int *out_offset_changed, int *out_vol_steps) {
    if (out_offset_changed) *out_offset_changed = 0;
    if (out_vol_steps) *out_vol_steps = 0;
    if (!g_m.lock_ready) return 0;
    EnterCriticalSection(&g_m.lock);
    int hit = hit_test_control_locked(vx, vy);
    if (hit == MUSIC_ACT_VOLUME) {
        float step_v = (wheel_delta > 0) ? (1.0f / 16.0f) : -(1.0f / 16.0f);
        g_m.volume_frac = clamp_f(g_m.volume_frac + step_v, 0.0f, 1.0f);
        g_m.vol_lock_until_ms = GetTickCount64() + 900;
        g_m.is_animating = 1;
        int steps = compute_vol_steps_locked();
        if (out_vol_steps) *out_vol_steps = steps;
        LeaveCriticalSection(&g_m.lock);
        return 1;
    }
    if (hit == MUSIC_ACT_OFFSET_PILL) {
        int delta = (wheel_delta > 0) ? 100 : -100;
        int v = g_m.lyrics_offset_ms + delta;
        if (v < (int)PILL_MIN_MS) v = (int)PILL_MIN_MS;
        if (v > (int)PILL_MAX_MS) v = (int)PILL_MAX_MS;
        g_m.lyrics_offset_ms = v;
        g_m.pill_active_until_ms = GetTickCount64() + 500;
        g_m.is_animating = 1;
        if (out_offset_changed) *out_offset_changed = 1;
        LeaveCriticalSection(&g_m.lock);
        return 1;
    }
    float step = (wheel_delta > 0) ? -48.0f : 48.0f;
    if (g_m.view_mode == VIEW_LYRICS) {
        g_m.lyrics_scroll_offset += step;
        if (!g_m.lyrics_synced && g_m.lyrics_scroll_offset < 0.0f) g_m.lyrics_scroll_offset = 0.0f;
        g_m.is_animating = 1;
    } else if (g_m.view_mode == VIEW_QUEUE) {
        g_m.queue_scroll_offset += step;
        if (g_m.queue_scroll_offset < 0.0f) g_m.queue_scroll_offset = 0.0f;
        g_m.is_animating = 1;
    }
    LeaveCriticalSection(&g_m.lock);
    return 1;
}

extern "C" void music_ui_clear(void) {
    if (!g_m.lock_ready) return;
    EnterCriticalSection(&g_m.lock);
    g_m.title[0] = '\0';
    g_m.artist[0] = '\0';
    g_m.album[0] = '\0';
    g_m.has_progress = 0;
    g_m.current_elapsed_sec = 0.0;
    g_m.last_progress_ms = 0;
    g_m.had_prev_track_progress = 0;
    g_m.is_playing = 1;
    g_m.optimistic_until_ms = 0;
    g_m.vol_lock_until_ms = 0;
    g_m.view_mode = VIEW_PLAYER;
    g_m.panel_t = 0.0f;
    g_m.panel_v = 0.0f;
    g_m.cover_play_scale = 1.0f;
    g_m.cover_play_vel = 0.0f;
    g_m.lyrics_alpha = 0.0f;
    g_m.queue_alpha = 0.0f;
    g_m.hover_btn = MUSIC_ACT_NONE;
    g_m.pressed_btn = MUSIC_ACT_NONE;
    g_m.dragging_vol = 0;
    g_m.volume_vis_frac = g_m.volume_frac;
    g_m.dragging_pill = 0;
    g_m.pill_hovered = 0;
    g_m.pill_expand = 0.0f;
    g_m.lyrics_gen++;
    g_m.lyrics_loading = 0;
    g_m.lyrics_measured = 0;
    g_m.lyrics.clear();
    g_m.lyrics_scroll_offset = 0.0f;
    g_m.scroll_initialized = 0;
    g_m.is_animating = 0;
    g_m.queue_scroll_offset = 0.0f;
    delete g_m.cover_raw_bmp; g_m.cover_raw_bmp = NULL;
    delete g_m.blur_bg_bmp;   g_m.blur_bg_bmp = NULL;
    g_m.bg_cache_dirty = 1;
    LeaveCriticalSection(&g_m.lock);
}

extern "C" int music_ui_render_bgra(uint8_t *dst_bgra, int w, int h) {
    if (!dst_bgra || w <= 0 || h <= 0 || !g_m.lock_ready || !g_m.gdiplus_token) return -1;

    EnterCriticalSection(&g_m.lock);

    if (g_m.bg_cache_dirty || !g_m.bg_cache_bgra) {
        rebuild_bg_cache_locked(w, h);
    }
    if (g_m.bg_cache_bgra) {
        memcpy(dst_bgra, g_m.bg_cache_bgra, (size_t)w * (size_t)h * 4);
    } else {
        memset(dst_bgra, 0, (size_t)w * (size_t)h * 4);
    }

    Gdiplus::Bitmap canvas(w, h, w * 4, PixelFormat32bppARGB, dst_bgra);
    Gdiplus::Graphics g(&canvas);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAlias);
    g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHalf);

    double now_s = qpc_sec();
    float dt = (g_m.last_anim_time > 0.0) ? (float)(now_s - g_m.last_anim_time) : 0.016f;
    if (dt < 0.001f) dt = 0.001f;
    if (dt > 0.05f) dt = 0.05f;
    g_m.last_anim_time = now_s;

    ULONGLONG now_ms = GetTickCount64();
    double elapsed = get_elapsed_locked();
    int still_anim = 0;

    /* 1. Resorte criticamente amortiguado para panel_t (aceleracion y frenado organicos tipo iOS) */
    float target_panel = (g_m.view_mode == VIEW_PLAYER) ? 0.0f : 1.0f;
    {
        float omega = 13.5f;
        float diff = target_panel - g_m.panel_t;
        if (fabsf(diff) < 0.0015f && fabsf(g_m.panel_v) < 0.01f) {
            g_m.panel_t = target_panel;
            g_m.panel_v = 0.0f;
        } else {
            float acc = omega * omega * diff - 2.0f * omega * g_m.panel_v;
            g_m.panel_v += acc * dt;
            g_m.panel_t += g_m.panel_v * dt;
            g_m.panel_t = clamp_f(g_m.panel_t, 0.0f, 1.0f);
            still_anim = 1;
        }
    }

    /* Resorte de escala de portada al pausar (0.80 suave) y resumir (1.00 con leve rebote iOS) */
    float target_cov_s = g_m.is_playing ? 1.0f : 0.80f;
    {
        float diff = target_cov_s - g_m.cover_play_scale;
        if (fabsf(diff) < 0.0008f && fabsf(g_m.cover_play_vel) < 0.005f) {
            g_m.cover_play_scale = target_cov_s;
            g_m.cover_play_vel = 0.0f;
        } else {
            float omega = g_m.is_playing ? 17.0f : 13.5f;
            float zeta  = g_m.is_playing ? 0.58f : 0.90f;
            float acc = omega * omega * diff - 2.0f * zeta * omega * g_m.cover_play_vel;
            g_m.cover_play_vel += acc * dt;
            g_m.cover_play_scale += g_m.cover_play_vel * dt;
            g_m.cover_play_scale = clamp_f(g_m.cover_play_scale, 0.72f, 1.06f);
            still_anim = 1;
        }
    }

    float k_ui = 1.0f - expf(-15.0f * dt);
    float target_lyr  = (g_m.view_mode == VIEW_LYRICS) ? 1.0f : 0.0f;
    float target_que  = (g_m.view_mode == VIEW_QUEUE)  ? 1.0f : 0.0f;
    float target_vol  = (g_m.dragging_vol  || g_m.hover_btn == MUSIC_ACT_VOLUME) ? 1.0f : 0.0f;
    float target_pill = (g_m.view_mode == VIEW_LYRICS &&
                         (g_m.dragging_pill || g_m.pill_hovered || now_ms < g_m.pill_active_until_ms)) ? 1.0f : 0.0f;

    auto step_val = [&](float &cur, float tgt, float k) {
        if (fabsf(tgt - cur) < 0.003f) cur = tgt;
        else { cur += (tgt - cur) * k; still_anim = 1; }
    };
    step_val(g_m.lyrics_alpha, target_lyr, k_ui);
    step_val(g_m.queue_alpha, target_que, k_ui);
    step_val(g_m.vol_expand,  target_vol,  1.0f - expf(-16.0f * dt));
    step_val(g_m.pill_expand, target_pill, 1.0f - expf(-15.0f * dt));

    if (g_m.prev_anim_on) {
        g_m.prev_anim_t += dt / 0.22f;
        if (g_m.prev_anim_t >= 1.0f) { g_m.prev_anim_t = 1.0f; g_m.prev_anim_on = 0; }
        else still_anim = 1;
    }
    if (g_m.prev_flash > 0.0f) {
        g_m.prev_flash -= dt / 0.36f;
        if (g_m.prev_flash <= 0.005f) g_m.prev_flash = 0.0f;
        else still_anim = 1;
    }
    if (g_m.next_anim_on) {
        g_m.next_anim_t += dt / 0.22f;
        if (g_m.next_anim_t >= 1.0f) { g_m.next_anim_t = 1.0f; g_m.next_anim_on = 0; }
        else still_anim = 1;
    }
    if (g_m.next_flash > 0.0f) {
        g_m.next_flash -= dt / 0.36f;
        if (g_m.next_flash <= 0.005f) g_m.next_flash = 0.0f;
        else still_anim = 1;
    }

    /* Recorrido suave de la barra de volumen estilo iOS */
    float k_vol_vis = g_m.dragging_vol ? (1.0f - expf(-22.0f * dt)) : (1.0f - expf(-13.5f * dt));
    if (fabsf(g_m.volume_frac - g_m.volume_vis_frac) < 0.0015f) {
        g_m.volume_vis_frac = g_m.volume_frac;
    } else {
        g_m.volume_vis_frac += (g_m.volume_frac - g_m.volume_vis_frac) * k_vol_vis;
        still_anim = 1;
    }

    Gdiplus::FontFamily ff(L"Segoe UI");
    const Gdiplus::FontFamily *uff = (ff.GetLastStatus() == Gdiplus::Ok)
        ? &ff : Gdiplus::FontFamily::GenericSansSerif();

    float pad = 36.0f;
    float content_w = (float)w - pad * 2.0f;
    float p = g_m.panel_t;

    std::wstring w_title = g_m.title[0] ? utf8_to_wstr(g_m.title) : std::wstring(L"En reproducci\u00F3n");
    std::wstring w_artist;
    if (g_m.artist[0]) w_artist = utf8_to_wstr(g_m.artist);
    else if (g_m.album[0]) w_artist = utf8_to_wstr(g_m.album);
    else w_artist = L"Audio AirPlay";

    Gdiplus::StringFormat sf_left;
    sf_left.SetAlignment(Gdiplus::StringAlignmentNear);
    sf_left.SetTrimming(Gdiplus::StringTrimmingEllipsisCharacter);
    sf_left.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);

    Gdiplus::StringFormat sf_right;
    sf_right.SetAlignment(Gdiplus::StringAlignmentFar);
    sf_right.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);

    Gdiplus::StringFormat sf_center;
    sf_center.SetAlignment(Gdiplus::StringAlignmentCenter);
    sf_center.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);

    Gdiplus::StringFormat sf_wrap;
    sf_wrap.SetAlignment(Gdiplus::StringAlignmentNear);

    Gdiplus::SolidBrush br_white(Gdiplus::Color(250, 255, 255, 255));
    Gdiplus::SolidBrush br_sub(Gdiplus::Color(175, 255, 255, 255));
    Gdiplus::SolidBrush br_muted(Gdiplus::Color(135, 255, 255, 255));

    /* 2. Portada y Titulo/Artista animados sin recrear fuentes ni clips */
    float play_sc = lerp_f(g_m.cover_play_scale, 1.0f, p);
    float base_sz = lerp_f(content_w, 60.0f, p);
    float base_x  = pad;
    float base_y  = lerp_f(26.0f, 22.0f, p);
    float cov_sz  = base_sz * play_sc;
    float cov_x   = base_x + (base_sz - cov_sz) * 0.5f;
    float cov_y   = base_y + (base_sz - cov_sz) * 0.5f;
    draw_cover_art_fast(g, cov_x, cov_y, cov_sz, p, play_sc);

    float tx   = lerp_f(pad, pad + 74.0f, p);
    float ty_t = lerp_f(522.0f, 25.0f, p);
    float ty_a = lerp_f(558.0f, 52.0f, p);
    float tw   = (float)w - pad - tx;
    float sc_t = lerp_f(1.0f, 0.74f, p);
    float sc_a = lerp_f(1.0f, 0.78f, p);

    Gdiplus::Font font_t(uff, 27.0f, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
    Gdiplus::Font font_a(uff, 21.0f, Gdiplus::FontStyleRegular, Gdiplus::UnitPixel);
    {
        Gdiplus::GraphicsState st = g.Save();
        g.TranslateTransform(tx, ty_t);
        g.ScaleTransform(sc_t, sc_t);
        g.DrawString(w_title.c_str(), -1, &font_t, Gdiplus::RectF(0.0f, 0.0f, tw / sc_t, 38.0f), &sf_left, &br_white);
        g.Restore(st);
    }
    {
        Gdiplus::GraphicsState st = g.Save();
        g.TranslateTransform(tx, ty_a);
        g.ScaleTransform(sc_a, sc_a);
        g.DrawString(w_artist.c_str(), -1, &font_a, Gdiplus::RectF(0.0f, 0.0f, tw / sc_a, 32.0f), &sf_left, &br_sub);
        g.Restore(st);
    }

    if (p > 0.02f) {
        Gdiplus::Pen div_pen(Gdiplus::Color((BYTE)(36.0f * p), 255, 255, 255), 1.0f);
        g.DrawLine(&div_pen, pad, 95.0f, pad + content_w, 95.0f);
    }

    Gdiplus::Font font_time(uff, 15.0f, Gdiplus::FontStyleRegular, Gdiplus::UnitPixel);
    Gdiplus::Font font_badge(uff, 14.5f, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
    Gdiplus::Font font_lyric(uff, 25.5f, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
    Gdiplus::Font font_lyric_plain(uff, 20.5f, Gdiplus::FontStyleRegular, Gdiplus::UnitPixel);
    Gdiplus::Font font_row_t(uff, 19.5f, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
    Gdiplus::Font font_row_s(uff, 16.0f, Gdiplus::FontStyleRegular, Gdiplus::UnitPixel);

    /* 3. Panel animado de Letras (cascada suave tipo Apple Music) */
    if (g_m.lyrics_alpha > 0.01f) {
        float la = g_m.lyrics_alpha;
        float slide_in = (1.0f - la) * 24.0f;
        float text_w = content_w - 22.0f;
        Gdiplus::RectF body_rc(pad, 104.0f, content_w, 548.0f);
        Gdiplus::GraphicsState saved = g.Save();
        g.SetClip(body_rc);

        if (g_m.lyrics_loading) {
            Gdiplus::SolidBrush bl(Gdiplus::Color((BYTE)(180.0f * la), 255, 255, 255));
            g.DrawString(L"Buscando letra...", -1, &font_row_t,
                         Gdiplus::RectF(pad, 355.0f + slide_in, content_w, 34.0f), &sf_center, &bl);
        } else if (g_m.lyrics.empty()) {
            Gdiplus::SolidBrush bl(Gdiplus::Color((BYTE)(165.0f * la), 255, 255, 255));
            g.DrawString(L"Letra no disponible para esta canci\u00F3n", -1, &font_row_s,
                         Gdiplus::RectF(pad, 355.0f + slide_in, content_w, 34.0f), &sf_center, &bl);
        } else if (g_m.lyrics_synced) {
            if (!g_m.lyrics_measured) {
                for (size_t i = 0; i < g_m.lyrics.size(); i++) {
                    Gdiplus::RectF bound;
                    g.MeasureString(g_m.lyrics[i].text.c_str(), -1, &font_lyric,
                                    Gdiplus::RectF(0, 0, text_w, 500.0f), &sf_wrap, &bound);
                    g_m.lyrics[i].height = bound.Height + 20.0f;
                }
                g_m.lyrics_measured = 1;
            }

            double lyric_time = elapsed + (double)g_m.lyrics_offset_ms / 1000.0;
            int active_idx = 0;
            for (size_t i = 0; i < g_m.lyrics.size(); i++) {
                if (g_m.lyrics[i].time_sec <= lyric_time) active_idx = (int)i;
            }

            float active_offset = 0.0f;
            float acc_y = 0.0f;
            std::vector<float> base_offsets(g_m.lyrics.size(), 0.0f);
            for (size_t i = 0; i < g_m.lyrics.size(); i++) {
                base_offsets[i] = acc_y;
                if ((int)i == active_idx) active_offset = acc_y;
                acc_y += g_m.lyrics[i].height;
            }

            float anchor_y = 296.0f;
            float kf = 1.0f - expf(-11.5f * dt);

            for (size_t i = 0; i < g_m.lyrics.size(); i++) {
                float target_y = anchor_y + (base_offsets[i] - active_offset) - g_m.lyrics_scroll_offset;
                float target_f = ((int)i == active_idx) ? 1.0f : 0.0f;

                if (!g_m.scroll_initialized) {
                    g_m.lyrics[i].cur_y = target_y;
                    g_m.lyrics[i].focus = target_f;
                } else {
                    int dist = abs((int)i - active_idx);
                    if (dist > 6) dist = 6;
                    float rate = 11.5f / (1.0f + 0.16f * (float)dist);
                    float ky = 1.0f - expf(-rate * dt);

                    if (fabsf(target_y - g_m.lyrics[i].cur_y) < 0.2f) {
                        g_m.lyrics[i].cur_y = target_y;
                    } else {
                        g_m.lyrics[i].cur_y += (target_y - g_m.lyrics[i].cur_y) * ky;
                        still_anim = 1;
                    }

                    if (fabsf(target_f - g_m.lyrics[i].focus) < 0.008f) {
                        g_m.lyrics[i].focus = target_f;
                    } else {
                        g_m.lyrics[i].focus += (target_f - g_m.lyrics[i].focus) * kf;
                        still_anim = 1;
                    }
                }

                float draw_y = g_m.lyrics[i].cur_y + slide_in;
                float lh = g_m.lyrics[i].height;
                if (draw_y + lh >= 96.0f && draw_y <= 660.0f) {
                    float f = g_m.lyrics[i].focus;
                    float edge_fade = 1.0f;
                    if (draw_y < 168.0f) edge_fade = (draw_y - 104.0f) / 64.0f;
                    else if (draw_y + lh > 585.0f) edge_fade = (652.0f - (draw_y + lh)) / 67.0f;
                    edge_fade = clamp_f(edge_fade, 0.0f, 1.0f);

                    float base_dim = ((int)i < active_idx) ? 70.0f : 112.0f;
                    BYTE alpha = (BYTE)((base_dim + (252.0f - base_dim) * f) * edge_fade * la);
                    if (alpha > 2) {
                        float sc = 0.92f + 0.08f * f;
                        Gdiplus::GraphicsState ls = g.Save();
                        g.TranslateTransform(pad, draw_y);
                        g.ScaleTransform(sc, sc);
                        Gdiplus::SolidBrush lbr(Gdiplus::Color(alpha, 255, 255, 255));
                        g.DrawString(g_m.lyrics[i].text.c_str(), -1, &font_lyric,
                                     Gdiplus::RectF(0.0f, 0.0f, text_w, lh + 8.0f), &sf_wrap, &lbr);
                        g.Restore(ls);
                    }
                }
            }
            g_m.scroll_initialized = 1;
        } else {
            if (!g_m.lyrics_measured) {
                for (size_t i = 0; i < g_m.lyrics.size(); i++) {
                    if (g_m.lyrics[i].text.empty()) {
                        g_m.lyrics[i].height = 22.0f;
                    } else {
                        Gdiplus::RectF bound;
                        g.MeasureString(g_m.lyrics[i].text.c_str(), -1, &font_lyric_plain,
                                        Gdiplus::RectF(0, 0, text_w, 360.0f), &sf_wrap, &bound);
                        g_m.lyrics[i].height = bound.Height + 10.0f;
                    }
                }
                g_m.lyrics_measured = 1;
            }
            float cur_y = 114.0f - g_m.lyrics_scroll_offset + slide_in;
            for (size_t i = 0; i < g_m.lyrics.size(); i++) {
                float lh = g_m.lyrics[i].height;
                if (!g_m.lyrics[i].text.empty() && cur_y + lh >= 100.0f && cur_y <= 655.0f) {
                    Gdiplus::SolidBrush pl(Gdiplus::Color((BYTE)(238.0f * la), 255, 255, 255));
                    g.DrawString(g_m.lyrics[i].text.c_str(), -1, &font_lyric_plain,
                                 Gdiplus::RectF(pad, cur_y, text_w, lh), &sf_wrap, &pl);
                }
                cur_y += lh;
            }
        }
        g.Restore(saved);

        draw_offset_pill(g, w, la, uff);
    }

    /* 4. Panel animado de Historial / Cola */
    if (g_m.queue_alpha > 0.01f) {
        float qa = g_m.queue_alpha;
        float slide_in = (1.0f - qa) * 24.0f;
        Gdiplus::RectF body_rc(pad, 104.0f, content_w, 548.0f);
        Gdiplus::GraphicsState saved = g.Save();
        g.SetClip(body_rc);

        Gdiplus::SolidBrush qt_w(Gdiplus::Color((BYTE)(248.0f * qa), 255, 255, 255));
        Gdiplus::SolidBrush qt_s(Gdiplus::Color((BYTE)(175.0f * qa), 255, 255, 255));
        Gdiplus::SolidBrush qt_m(Gdiplus::Color((BYTE)(135.0f * qa), 255, 255, 255));

        g.DrawString(L"Historial de esta sesi\u00F3n", -1, &font_row_t,
                     Gdiplus::RectF(pad, 112.0f + slide_in, content_w, 28.0f), &sf_left, &qt_w);
        g.DrawString(L"AirPlay no env\u00EDa las pr\u00F3ximas canciones", -1, &font_time,
                     Gdiplus::RectF(pad, 140.0f + slide_in, content_w, 22.0f), &sf_left, &qt_m);

        float cy = 178.0f - g_m.queue_scroll_offset + slide_in;
        for (size_t i = 0; i < g_m.history.size(); i++) {
            if (cy + 62.0f >= 165.0f && cy <= 655.0f) {
                if (i == 0) {
                    Gdiplus::GraphicsPath row_bg;
                    add_round_rect(row_bg, pad, cy - 5.0f, content_w, 58.0f, 12.0f);
                    Gdiplus::SolidBrush rbr(Gdiplus::Color((BYTE)(32.0f * qa), 255, 255, 255));
                    g.FillPath(&rbr, &row_bg);
                }
                std::wstring tline = (i == 0) ? (L"\u25B6  " + g_m.history[i].title) : g_m.history[i].title;
                g.DrawString(tline.c_str(), -1, &font_row_t,
                             Gdiplus::RectF(pad + 12.0f, cy, content_w - 24.0f, 26.0f), &sf_left,
                             (i == 0) ? &qt_w : &qt_s);
                g.DrawString(g_m.history[i].artist.c_str(), -1, &font_row_s,
                             Gdiplus::RectF(pad + 12.0f, cy + 26.0f, content_w - 24.0f, 22.0f), &sf_left, &qt_m);
            }
            cy += 68.0f;
        }
        g.Restore(saved);
    }

    /* 5. Barra de progreso sincronizada con el iPhone (en las 3 vistas) */
    float bar_y = 0.0f, ty = 0.0f, vol_y = 0.0f, by = 0.0f;
    get_chrome_y_locked(&bar_y, &ty, &vol_y, &by);

    float bar_h = 7.0f;
    Gdiplus::GraphicsPath track_path;
    add_round_rect(track_path, pad, bar_y, content_w, bar_h, bar_h * 0.5f);
    Gdiplus::SolidBrush br_track(Gdiplus::Color(58, 255, 255, 255));
    g.FillPath(&br_track, &track_path);

    if (g_m.has_progress && g_m.duration_sec > 0.5) {
        double frac = elapsed / g_m.duration_sec;
        if (frac < 0.0) frac = 0.0;
        if (frac > 1.0) frac = 1.0;
        float fill_w = (float)(content_w * frac);
        if (fill_w < bar_h) fill_w = bar_h;

        Gdiplus::GraphicsPath fill_path;
        add_round_rect(fill_path, pad, bar_y, fill_w, bar_h, bar_h * 0.5f);
        Gdiplus::SolidBrush br_fill(Gdiplus::Color(220, 255, 255, 255));
        g.FillPath(&br_fill, &fill_path);

        wchar_t t_left[32], t_right[32];
        format_mmss(elapsed, 0, t_left, 32);
        format_mmss(g_m.duration_sec - elapsed, 1, t_right, 32);
        g.DrawString(t_left, -1, &font_time, Gdiplus::RectF(pad, bar_y + 13.0f, 110.0f, 20.0f), &sf_left, &br_muted);
        g.DrawString(t_right, -1, &font_time, Gdiplus::RectF(pad + content_w - 110.0f, bar_y + 13.0f, 110.0f, 20.0f), &sf_right, &br_muted);
    }

    /* 6. Botones de transporte (<<   ||   >>) con halo circular y deslizamiento estilo Apple Music */
    {
        int pa = (g_m.hover_btn == MUSIC_ACT_PREV) ? 34 : 0;
        int pf = (int)lround(64.0f * g_m.prev_flash * g_m.prev_flash);
        if (pf > pa) pa = pf;
        if (pa > 0) {
            float pr = (g_m.prev_flash > 0.01f) ? (35.0f + 5.0f * (1.0f - g_m.prev_flash)) : 34.0f;
            Gdiplus::SolidBrush hb(Gdiplus::Color((BYTE)pa, 255, 255, 255));
            g.FillEllipse(&hb, 134.0f - pr, ty - pr, pr * 2.0f, pr * 2.0f);
        }
        if (g_m.hover_btn == MUSIC_ACT_PLAYPAUSE) {
            Gdiplus::SolidBrush hb(Gdiplus::Color(34, 255, 255, 255));
            g.FillEllipse(&hb, 270.0f - 40.0f, ty - 40.0f, 80.0f, 80.0f);
        }
        int na = (g_m.hover_btn == MUSIC_ACT_NEXT) ? 34 : 0;
        int nf = (int)lround(64.0f * g_m.next_flash * g_m.next_flash);
        if (nf > na) na = nf;
        if (na > 0) {
            float nr = (g_m.next_flash > 0.01f) ? (35.0f + 5.0f * (1.0f - g_m.next_flash)) : 34.0f;
            Gdiplus::SolidBrush hb(Gdiplus::Color((BYTE)na, 255, 255, 255));
            g.FillEllipse(&hb, 406.0f - nr, ty - nr, nr * 2.0f, nr * 2.0f);
        }
    }

    Gdiplus::Color c_btn(246, 255, 255, 255);
    draw_prev_icon(g, 134.0f, ty, g_m.prev_anim_t, g_m.prev_anim_on, c_btn);
    draw_play_pause_icon(g, 270.0f, ty, g_m.is_playing, c_btn);
    draw_next_icon(g, 406.0f, ty, g_m.next_anim_t, g_m.next_anim_on, c_btn);

    /* 7. Barra de volumen interactiva estilo Apple Music (con recorrido animado) */
    Gdiplus::Color c_spk(lerp_f(148.0f, 225.0f, g_m.vol_expand), 255, 255, 255);
    draw_speaker_icon(g, 48.0f, vol_y, 0, c_spk);
    draw_speaker_icon(g, 492.0f, vol_y, 3, c_spk);

    float vol_x = 74.0f, vol_w = 392.0f;
    float vol_h = lerp_f(7.0f, 12.0f, g_m.vol_expand);
    Gdiplus::GraphicsPath v_track;
    add_round_rect(v_track, vol_x, vol_y - vol_h * 0.5f, vol_w, vol_h, vol_h * 0.5f);
    Gdiplus::SolidBrush v_tbr(Gdiplus::Color(58, 255, 255, 255));
    g.FillPath(&v_tbr, &v_track);

    float v_fill_w = vol_w * clamp_f(g_m.volume_vis_frac, 0.0f, 1.0f);
    if (v_fill_w > 0.5f) {
        if (v_fill_w < vol_h) v_fill_w = vol_h;
        Gdiplus::GraphicsPath v_fill;
        add_round_rect(v_fill, vol_x, vol_y - vol_h * 0.5f, v_fill_w, vol_h, vol_h * 0.5f);
        BYTE va = (BYTE)lerp_f(212.0f, 252.0f, g_m.vol_expand);
        Gdiplus::SolidBrush v_fbr(Gdiplus::Color(va, 255, 255, 255));
        g.FillPath(&v_fbr, &v_fill);
    }

    /* 8. Barra inferior anclada abajo: Letra | AirPlay -> PC | Cola */
    draw_lyrics_icon(g, 104.0f, by, g_m.view_mode == VIEW_LYRICS, g_m.hover_btn == MUSIC_ACT_LYRICS);
    draw_queue_icon(g, 436.0f, by, g_m.view_mode == VIEW_QUEUE, g_m.hover_btn == MUSIC_ACT_QUEUE);

    draw_airplay_mini_icon(g, 270.0f, by - 7.0f, Gdiplus::Color(220, 255, 255, 255));
    char badge_utf8[180];
    snprintf(badge_utf8, sizeof(badge_utf8), "iPhone \u2192 %s", g_m.device_name);
    std::wstring w_badge = utf8_to_wstr(badge_utf8);
    g.DrawString(w_badge.c_str(), -1, &font_badge, Gdiplus::RectF(140.0f, by + 22.0f, 260.0f, 22.0f), &sf_center, &br_sub);

    g_m.is_animating = still_anim;
    LeaveCriticalSection(&g_m.lock);
    return 0;
}

extern "C" void music_ui_destroy(void) {
    if (g_m.lock_ready) {
        EnterCriticalSection(&g_m.lock);
        delete g_m.cover_raw_bmp; g_m.cover_raw_bmp = NULL;
        delete g_m.shadow_bmp;    g_m.shadow_bmp = NULL;
        delete g_m.blur_bg_bmp;   g_m.blur_bg_bmp = NULL;
        free(g_m.bg_cache_bgra);  g_m.bg_cache_bgra = NULL;
        g_m.lyrics.clear();
        g_m.history.clear();
        LeaveCriticalSection(&g_m.lock);
        DeleteCriticalSection(&g_m.lock);
        g_m.lock_ready = 0;
    }
    if (g_m.gdiplus_token) {
        Gdiplus::GdiplusShutdown(g_m.gdiplus_token);
        g_m.gdiplus_token = 0;
    }
}
'@

# ----------------------------------------------------------
# 8) src/audio_wasapi.h & src/audio_wasapi.cpp (Anti-cortes para ALAC)
# ----------------------------------------------------------
$audioH = @'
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
'@

$audioCpp = @'
#define _WIN32_WINNT 0x0600
#define INITGUID
#include <windows.h>
#include <mmsystem.h>
#include <initguid.h>
#include <mmdeviceapi.h>
#include <audioclient.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <math.h>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavutil/channel_layout.h>
#include <libavutil/mem.h>
#include <libavutil/opt.h>
#include <libswresample/swresample.h>
}

#include "audio_wasapi.h"

#ifndef AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM
#define AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM 0x80000000
#endif
#ifndef AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY
#define AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY 0x08000000
#endif
#ifndef SWR_FLAG_RESAMPLE
#define SWR_FLAG_RESAMPLE 1
#endif

#define AUDIO_RING_CAP (1024 * 1024) /* ~5.9 segundos @ 44.1kHz 16-bit estereo */
#define BYTES_PER_MS   176           /* 44100 * 4 / 1000 = 176.4 */

struct AudioState {
    CRITICAL_SECTION dec_lock;
    CRITICAL_SECTION ring_lock;
    int locks_ready;

    AVCodecContext *codec_ctx;
    AVFrame *av_frame;
    AVPacket *av_pkt;
    SwrContext *swr_ctx;
    int swr_in_rate;
    int swr_in_fmt;
    int swr_in_ch;
    unsigned char active_ct;

    uint8_t ring[AUDIO_RING_CAP];
    size_t r_head;
    size_t r_tail;
    size_t r_used;
    int prebuffering;
    int had_underrun;
    int music_mode;
    float avg_fill_ms;
    int comp_pkt_cnt;
    int last_comp_delta;
    int fade_in_rem;

    volatile LONG mirroring_latency_ms;
    volatile ULONGLONG last_pkt_ms;
    volatile LONG flush_req;

    volatile LONG running;
    HANDLE play_thread;
    float gain;
    float current_gain;
    float volume_frac;
    ULONGLONG remote_vol_lock_until_ms;

    volatile LONG diag_rx_pkts;
    volatile LONG diag_dec_frames;
    volatile LONG diag_wasapi_pops;
    volatile LONG diag_last_av_err;
    volatile LONG diag_last_wasapi_hr;
};

static AudioState g_a;

static size_t target_max_bytes_locked(void) {
    int ms;
    if (g_a.music_mode) {
        ms = 1800; /* Absorbe rafagas Wi-Fi de AirPlay sin recortar audio */
    } else {
        int lat = (int)g_a.mirroring_latency_ms;
        if (lat < 80) lat = 80;
        ms = lat * 3;
        if (ms < 320) ms = 320;
        if (ms > 600) ms = 600;
    }
    size_t b = (size_t)ms * BYTES_PER_MS;
    b = (b + 3) & ~(size_t)3;
    if (b > AUDIO_RING_CAP - 4096) b = AUDIO_RING_CAP - 4096;
    return b;
}

static size_t target_prebuffer_bytes_locked(void) {
    int ms;
    if (g_a.music_mode) {
        ms = g_a.had_underrun ? 420 : 260;
    } else {
        int lat = (int)g_a.mirroring_latency_ms;
        if (lat < 80) lat = 80;
        if (lat > 200) lat = 200;
        ms = g_a.had_underrun ? lat : ((lat * 85) / 100);
        if (ms < 75) ms = 75;
    }
    size_t b = (size_t)ms * BYTES_PER_MS;
    b = (b + 3) & ~(size_t)3;
    size_t max_b = target_max_bytes_locked();
    if (b > max_b / 2) b = max_b / 2;
    return b;
}

static void ring_clear_locked(void) {
    g_a.r_head = 0;
    g_a.r_tail = 0;
    g_a.r_used = 0;
    g_a.prebuffering = 1;
    g_a.had_underrun = 0;
    g_a.avg_fill_ms = 0.0f;
    g_a.comp_pkt_cnt = 0;
    g_a.last_comp_delta = 0;
    g_a.fade_in_rem = 220;
}

static void ring_push(const uint8_t *pcm, size_t bytes, int is_music) {
    if (!pcm || bytes == 0) return;
    EnterCriticalSection(&g_a.ring_lock);

    if (g_a.music_mode != is_music) {
        g_a.music_mode = is_music;
        g_a.prebuffering = 1;
        g_a.had_underrun = 0;
        g_a.avg_fill_ms = 0.0f;
        g_a.comp_pkt_cnt = 0;
        g_a.last_comp_delta = 0;
        g_a.fade_in_rem = 220;
    }

    size_t max_lat = target_max_bytes_locked();
    if (g_a.r_used + bytes > max_lat) {
        size_t drop = (g_a.r_used + bytes) - max_lat;
        drop = (drop + 3) & ~(size_t)3;
        if (drop >= g_a.r_used) {
            g_a.r_head = 0;
            g_a.r_tail = 0;
            g_a.r_used = 0;
        } else {
            g_a.r_tail = (g_a.r_tail + drop) % AUDIO_RING_CAP;
            g_a.r_used -= drop;
        }
        g_a.fade_in_rem = 132;
    }
    if (bytes > AUDIO_RING_CAP) {
        pcm += (bytes - AUDIO_RING_CAP);
        bytes = AUDIO_RING_CAP;
        g_a.r_head = 0;
        g_a.r_tail = 0;
        g_a.r_used = 0;
    }

    size_t first = AUDIO_RING_CAP - g_a.r_head;
    if (first > bytes) first = bytes;
    memcpy(g_a.ring + g_a.r_head, pcm, first);
    if (bytes > first) {
        memcpy(g_a.ring, pcm + first, bytes - first);
    }
    g_a.r_head = (g_a.r_head + bytes) % AUDIO_RING_CAP;
    g_a.r_used += bytes;

    if (g_a.prebuffering && g_a.r_used >= target_prebuffer_bytes_locked()) {
        g_a.prebuffering = 0;
        g_a.fade_in_rem = 220;
    }

    LeaveCriticalSection(&g_a.ring_lock);
}

static size_t ring_available_bytes(void) {
    EnterCriticalSection(&g_a.ring_lock);
    if (g_a.prebuffering) {
        ULONGLONG age = GetTickCount64() - g_a.last_pkt_ms;
        if (g_a.r_used == 0 || age < 180) {
            LeaveCriticalSection(&g_a.ring_lock);
            return 0;
        }
        g_a.prebuffering = 0;
        g_a.fade_in_rem = 220;
    }
    size_t avail = g_a.r_used & ~(size_t)3;
    LeaveCriticalSection(&g_a.ring_lock);
    return avail;
}

static size_t ring_pop(uint8_t *out, size_t want) {
    EnterCriticalSection(&g_a.ring_lock);
    size_t take = (g_a.r_used < want) ? g_a.r_used : want;
    take &= ~(size_t)3;
    if (take > 0) {
        size_t first = AUDIO_RING_CAP - g_a.r_tail;
        if (first > take) first = take;
        memcpy(out, g_a.ring + g_a.r_tail, first);
        if (take > first) {
            memcpy(out + first, g_a.ring, take - first);
        }
        g_a.r_tail = (g_a.r_tail + take) % AUDIO_RING_CAP;
        g_a.r_used -= take;

        /* Micro fade-in de 5 ms tras cualquier arranque o recuperacion */
        if (g_a.fade_in_rem > 0) {
            int frames = (int)(take / 4);
            int n = (frames < g_a.fade_in_rem) ? frames : g_a.fade_in_rem;
            int16_t *s = (int16_t *)out;
            for (int i = 0; i < n; i++) {
                float k = (float)(220 - g_a.fade_in_rem) / 220.0f;
                if (k < 0.0f) k = 0.0f;
                if (k > 1.0f) k = 1.0f;
                s[i * 2]     = (int16_t)(s[i * 2] * k);
                s[i * 2 + 1] = (int16_t)(s[i * 2 + 1] * k);
                g_a.fade_in_rem--;
            }
        }
    }
    LeaveCriticalSection(&g_a.ring_lock);
    return take;
}

static void ring_mark_hw_underrun(void) {
    EnterCriticalSection(&g_a.ring_lock);
    if (!g_a.prebuffering && g_a.r_used == 0 && g_a.last_pkt_ms != 0 &&
        (GetTickCount64() - g_a.last_pkt_ms) < 2000) {
        g_a.had_underrun = 1;
        g_a.prebuffering = 1;
        g_a.fade_in_rem = 220;
    }
    LeaveCriticalSection(&g_a.ring_lock);
}

static int open_audio_decoder(unsigned char ct) {
    if (g_a.codec_ctx) {
        avcodec_free_context(&g_a.codec_ctx);
    }
    g_a.active_ct = ct;

    if (ct == 1) {
        printf("[AUDIO] Formato: PCM sin comprimir (buffer musica)\n");
        fflush(stdout);
        return 0;
    }

    AVCodecID cid = AV_CODEC_ID_NONE;
    const uint8_t *extra = NULL;
    int extra_len = 0;

    static const uint8_t aac_eld_asc[4] = { 0xF8, 0xE8, 0x50, 0x00 };
    static const uint8_t aac_lc_asc[2]  = { 0x12, 0x10 };
    static const uint8_t alac_cookie[36] = {
        0x00, 0x00, 0x00, 0x24, 'a', 'l', 'a', 'c',
        0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x01, 0x60,
        0x00, 0x10, 0x28, 0x0A, 0x0E, 0x02, 0x00, 0xFF,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0xAC, 0x44
    };

    if (ct == 8) {
        cid = AV_CODEC_ID_AAC;
        extra = aac_eld_asc;
        extra_len = sizeof(aac_eld_asc);
        printf("[AUDIO] Decodificador: AAC-ELD (mirroring estable)\n");
    } else if (ct == 4) {
        cid = AV_CODEC_ID_AAC;
        extra = aac_lc_asc;
        extra_len = sizeof(aac_lc_asc);
        printf("[AUDIO] Decodificador: AAC-LC (buffer musica)\n");
    } else if (ct == 2) {
        cid = AV_CODEC_ID_ALAC;
        extra = alac_cookie;
        extra_len = sizeof(alac_cookie);
        printf("[AUDIO] Decodificador: ALAC (buffer musica + compensacion de reloj)\n");
    } else {
        fprintf(stderr, "[AUDIO] Formato ct=%u no soportado.\n", (unsigned)ct);
        return -1;
    }
    fflush(stdout);

    const AVCodec *codec = avcodec_find_decoder(cid);
    if (!codec) return -1;

    g_a.codec_ctx = avcodec_alloc_context3(codec);
    if (!g_a.codec_ctx) return -1;

    g_a.codec_ctx->sample_rate = 44100;
    av_channel_layout_default(&g_a.codec_ctx->ch_layout, 2);

    if (extra && extra_len > 0) {
        g_a.codec_ctx->extradata = (uint8_t *)av_mallocz((size_t)extra_len + AV_INPUT_BUFFER_PADDING_SIZE);
        if (!g_a.codec_ctx->extradata) {
            avcodec_free_context(&g_a.codec_ctx);
            return -1;
        }
        memcpy(g_a.codec_ctx->extradata, extra, (size_t)extra_len);
        g_a.codec_ctx->extradata_size = extra_len;
    }

    if (avcodec_open2(g_a.codec_ctx, codec, NULL) < 0) {
        avcodec_free_context(&g_a.codec_ctx);
        return -1;
    }
    return 0;
}

static volatile LONG g_raw_pcm_mode = 0;
static volatile LONG g_wasapi_pad_ms = 0;
static float g_raw_cur_gain = 1.0f;

static const GUID kIID_IMMNotificationClient = { 0x7991eec9, 0x7e89, 0x4d85, { 0x83, 0x90, 0x6c, 0x70, 0x3c, 0xec, 0x60, 0xc0 } };

class WasapiDevNotif : public IMMNotificationClient {
    volatile LONG m_ref;
    volatile LONG m_changed;
public:
    WasapiDevNotif() : m_ref(1), m_changed(0) {}
    virtual ~WasapiDevNotif() {}

    int consume_changed(void) {
        return InterlockedExchange(&m_changed, 0) ? 1 : 0;
    }

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void **ppv) override {
        if (!ppv) return E_POINTER;
        *ppv = NULL;
        if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, kIID_IMMNotificationClient)) {
            *ppv = static_cast<IMMNotificationClient *>(this);
            AddRef();
            return S_OK;
        }
        return E_NOINTERFACE;
    }

    ULONG STDMETHODCALLTYPE AddRef() override {
        return (ULONG)InterlockedIncrement(&m_ref);
    }

    ULONG STDMETHODCALLTYPE Release() override {
        ULONG r = (ULONG)InterlockedDecrement(&m_ref);
        if (r == 0) delete this;
        return r;
    }

    HRESULT STDMETHODCALLTYPE OnDeviceStateChanged(LPCWSTR, DWORD) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE OnDeviceAdded(LPCWSTR) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE OnDeviceRemoved(LPCWSTR) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE OnPropertyValueChanged(LPCWSTR, const PROPERTYKEY) override { return S_OK; }

    HRESULT STDMETHODCALLTYPE OnDefaultDeviceChanged(EDataFlow flow, ERole role, LPCWSTR) override {
        if (flow == eRender && (role == eConsole || role == eMultimedia)) {
            InterlockedExchange(&m_changed, 1);
        }
        return S_OK;
    }
};

static DWORD WINAPI wasapi_thread_proc(LPVOID arg) {
    (void)arg;
    timeBeginPeriod(1);
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_TIME_CRITICAL);

    HRESULT hr = CoInitializeEx(NULL, COINIT_MULTITHREADED);
    int com_init = SUCCEEDED(hr);

    IMMDeviceEnumerator *enumerator = NULL;
    WasapiDevNotif *dev_notif = NULL;
    int notif_reg = 0;
    hr = CoCreateInstance(CLSID_MMDeviceEnumerator, NULL, CLSCTX_ALL, IID_IMMDeviceEnumerator, (void **)&enumerator);
    if (FAILED(hr) || !enumerator) goto exit_thread;

    dev_notif = new WasapiDevNotif();
    if (dev_notif && SUCCEEDED(enumerator->RegisterEndpointNotificationCallback(dev_notif))) {
        notif_reg = 1;
    }

    while (g_a.running) {
        if (dev_notif) dev_notif->consume_changed();
        IMMDevice *device = NULL;
        IAudioClient *client = NULL;
        IAudioRenderClient *render = NULL;
        LPWSTR active_dev_id = NULL;
        WAVEFORMATEX wfx;
        REFERENCE_TIME hns_buf = 1000000; /* 100 ms en hardware; se alimenta hasta 50 ms */
        UINT32 buf_frames = 0;
        int16_t last_l = 0, last_r = 0;

        hr = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device);
        if (FAILED(hr) || !device) {
            Sleep(250);
            continue;
        }
        device->GetId(&active_dev_id);

        hr = device->Activate(IID_IAudioClient, CLSCTX_ALL, NULL, (void **)&client);
        if (FAILED(hr) || !client) {
            if (active_dev_id) CoTaskMemFree(active_dev_id);
            device->Release();
            Sleep(250);
            continue;
        }

        memset(&wfx, 0, sizeof(wfx));
        wfx.wFormatTag = WAVE_FORMAT_PCM;
        wfx.nChannels = 2;
        wfx.nSamplesPerSec = 44100;
        wfx.wBitsPerSample = 16;
        wfx.nBlockAlign = (WORD)(wfx.nChannels * wfx.wBitsPerSample / 8);
        wfx.nAvgBytesPerSec = wfx.nSamplesPerSec * wfx.nBlockAlign;

        hr = client->Initialize(
            AUDCLNT_SHAREMODE_SHARED,
            AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,
            hns_buf, 0, &wfx, NULL
        );
        if (FAILED(hr)) {
            fprintf(stderr, "[AUDIO] Error al iniciar WASAPI (0x%08lX), reintentando...\n", (unsigned long)hr);
            fflush(stderr);
            client->Release();
            if (active_dev_id) CoTaskMemFree(active_dev_id);
            device->Release();
            Sleep(350);
            continue;
        }

        client->GetBufferSize(&buf_frames);
        UINT32 target_pad = 2205; /* ~50 ms en WASAPI -> absorbe jitter sin vaciar el ring buffer */
        if (buf_frames > 0 && target_pad > (buf_frames * 2) / 3) {
            target_pad = (buf_frames * 2) / 3;
        }

        hr = client->GetService(IID_IAudioRenderClient, (void **)&render);
        if (FAILED(hr) || !render) {
            client->Release();
            if (active_dev_id) CoTaskMemFree(active_dev_id);
            device->Release();
            Sleep(250);
            continue;
        }

        {
            static const GUID kIID_ISimpleAudioVolume = {
                0x87CE5498, 0x68D6, 0x44E5, { 0x92, 0x15, 0x6D, 0xA4, 0x7E, 0xF8, 0x83, 0xD8 }
            };
            ISimpleAudioVolume *sav = NULL;
            if (SUCCEEDED(client->GetService(kIID_ISimpleAudioVolume, (void **)&sav)) && sav) {
                float s_vol = 1.0f;
                BOOL s_mute = FALSE;
                sav->GetMasterVolume(&s_vol);
                sav->GetMute(&s_mute);
                if (s_vol < 0.99f || s_mute) {
                    printf("[AUDIO] Mezclador de Windows estaba en %.0f%% (mute=%d); restaurando sesion a 100%%\n",
                           s_vol * 100.0f, (int)s_mute);
                    fflush(stdout);
                    sav->SetMasterVolume(1.0f, NULL);
                    sav->SetMute(FALSE, NULL);
                }
                sav->Release();
            }
        }

        hr = client->Start();
        if (FAILED(hr)) {
            render->Release();
            client->Release();
            if (active_dev_id) CoTaskMemFree(active_dev_id);
            device->Release();
            Sleep(250);
            continue;
        }

        ULONGLONG last_dev_check = GetTickCount64();
        int reopen_device = 0;

        while (g_a.running && !reopen_device) {
            if (InterlockedExchange(&g_a.flush_req, 0) != 0) {
                client->Stop();
                client->Reset();
                client->Start();
                InterlockedExchange(&g_wasapi_pad_ms, 0);
                last_l = 0;
                last_r = 0;
                Sleep(4);
                continue;
            }

            UINT32 padding = 0;
            HRESULT phr = client->GetCurrentPadding(&padding);
            if (FAILED(phr)) {
                if (phr == (HRESULT)0x88890004 || phr == (HRESULT)0x88890010) {
                    printf("[AUDIO] Dispositivo WASAPI invalidado (0x%08lX); reabriendo salida...\n", (unsigned long)phr);
                    fflush(stdout);
                    reopen_device = 1;
                    break;
                }
                if ((HRESULT)InterlockedExchange(&g_a.diag_last_wasapi_hr, (LONG)phr) != phr) {
                    fprintf(stderr, "[AUDIO-ERR] WASAPI GetCurrentPadding fallo: 0x%08lX\n", (unsigned long)phr);
                    fflush(stderr);
                }
                Sleep(8);
                continue;
            }

            InterlockedExchange(&g_wasapi_pad_ms, (LONG)((padding * 1000u) / 44100u));
            UINT32 avail = (buf_frames > padding) ? (buf_frames - padding) : 0;
            UINT32 need_frames = (padding < target_pad) ? (target_pad - padding) : 0;
            if (need_frames > avail) need_frames = avail;

            if (need_frames > 0) {
                UINT32 ring_frames = (UINT32)(ring_available_bytes() / 4);
                if (ring_frames > 0) {
                    UINT32 take_frames = (need_frames < ring_frames) ? need_frames : ring_frames;
                    BYTE *dst = NULL;
                    HRESULT ghr = render->GetBuffer(take_frames, &dst);
                    if (SUCCEEDED(ghr) && dst) {
                        size_t want_bytes = (size_t)take_frames * 4;
                        size_t got = ring_pop(dst, want_bytes);
                        if (got > 0) InterlockedIncrement(&g_a.diag_wasapi_pops);
                        if (got < want_bytes) {
                            memset(dst + got, 0, want_bytes - got);
                        }
                        /* Volumen instantaneo en etapa de salida (evita retardo al subir buffer de Musica) */
                        if (got >= 4) {
                            float target_g = g_a.gain;
                            int16_t *samples = (int16_t *)dst;
                            size_t nf = got / 4;
                            if (g_raw_pcm_mode) {
                                float cg = g_raw_cur_gain;
                                const float kPreamp = 1.68f;
                                auto soft_lim = [](float x) -> int16_t {
                                    float n = x / 32767.0f;
                                    float an = fabsf(n);
                                    if (an > 0.80f) {
                                        float sgn = (n < 0.0f) ? -1.0f : 1.0f;
                                        n = sgn * (0.80f + 0.20f * tanhf((an - 0.80f) / 0.20f));
                                    }
                                    int v = (int)lround(n * 32767.0f);
                                    if (v > 32767) v = 32767;
                                    else if (v < -32768) v = -32768;
                                    return (int16_t)v;
                                };
                                for (size_t i = 0; i < nf; i++) {
                                    cg += (target_g - cg) * 0.008f;
                                    if (fabsf(target_g - cg) < 0.0005f) cg = target_g;
                                    float eg = cg * kPreamp;
                                    samples[i * 2]     = soft_lim((float)samples[i * 2]     * eg);
                                    samples[i * 2 + 1] = soft_lim((float)samples[i * 2 + 1] * eg);
                                }
                                g_raw_cur_gain = cg;
                            } else {
                                float cg = g_a.current_gain;
                                if (target_g < 0.999f || cg < 0.999f) {
                                    const float step = 0.0018f;
                                    for (size_t i = 0; i < nf; i++) {
                                        float diff = target_g - cg;
                                        if (fabsf(diff) <= step) cg = target_g;
                                        else cg += (diff > 0.0f) ? step : -step;
                                        samples[i * 2]     = (int16_t)(samples[i * 2]     * cg);
                                        samples[i * 2 + 1] = (int16_t)(samples[i * 2 + 1] * cg);
                                    }
                                    g_a.current_gain = cg;
                                } else {
                                    g_a.current_gain = 1.0f;
                                }
                            }
                        }
                        size_t got_frames = got / 4;
                        if (got_frames > 0) {
                            int16_t *s = (int16_t *)dst;
                            last_l = s[(got_frames - 1) * 2];
                            last_r = s[(got_frames - 1) * 2 + 1];
                        }
                        render->ReleaseBuffer(take_frames, 0);
                    } else if (FAILED(ghr)) {
                        if (ghr == (HRESULT)0x88890004 || ghr == (HRESULT)0x88890010) {
                            reopen_device = 1;
                            break;
                        }
                        InterlockedExchange(&g_a.diag_last_wasapi_hr, (LONG)ghr);
                    }
                } else if (padding < 441) {
                    /* Solo marcar underrun si el hardware realmente se quedo sin audio */
                    ring_mark_hw_underrun();
                    UINT32 sil = (avail < 220) ? avail : 220;
                    BYTE *dst = NULL;
                    if (SUCCEEDED(render->GetBuffer(sil, &dst)) && dst) {
                        int16_t *s = (int16_t *)dst;
                        for (UINT32 i = 0; i < sil; i++) {
                            last_l = (int16_t)(((int)last_l * 60) / 64);
                            last_r = (int16_t)(((int)last_r * 60) / 64);
                            s[i * 2]     = last_l;
                            s[i * 2 + 1] = last_r;
                        }
                        render->ReleaseBuffer(sil, 0);
                    }
                }
            }

            /* Deteccion instantanea por evento de cambio de salida predeterminada (fallback 2.5s si falla registro) */
            int check_default = (dev_notif && dev_notif->consume_changed()) ? 1 : 0;
            if (!check_default && !notif_reg) {
                ULONGLONG now_ms = GetTickCount64();
                if (now_ms - last_dev_check >= 2500) {
                    last_dev_check = now_ms;
                    check_default = 1;
                }
            }
            if (check_default) {
                IMMDevice *probe = NULL;
                if (SUCCEEDED(enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &probe)) && probe) {
                    LPWSTR probe_id = NULL;
                    if (SUCCEEDED(probe->GetId(&probe_id)) && probe_id) {
                        if (!active_dev_id || wcscmp(probe_id, active_dev_id) != 0) {
                            printf("[AUDIO] Dispositivo de salida predeterminado cambiado; migrando WASAPI al instante...\n");
                            fflush(stdout);
                            reopen_device = 2;
                        }
                        CoTaskMemFree(probe_id);
                    }
                    probe->Release();
                }
                if (reopen_device) break;
            }
            Sleep(4);
        }

        client->Stop();
        render->Release();
        client->Release();
        if (active_dev_id) CoTaskMemFree(active_dev_id);
        device->Release();
        if (reopen_device && g_a.running) Sleep(reopen_device == 2 ? 15 : 80);
    }

exit_thread:
    if (notif_reg && enumerator && dev_notif) {
        enumerator->UnregisterEndpointNotificationCallback(dev_notif);
    }
    if (dev_notif) dev_notif->Release();
    if (enumerator) enumerator->Release();
    if (com_init) CoUninitialize();
    timeEndPeriod(1);
    return 0;
}

extern "C" void audio_set_max_latency_ms(int ms) {
    if (ms < 25) ms = 25;
    if (ms > 250) ms = 250;
    InterlockedExchange(&g_a.mirroring_latency_ms, (LONG)ms);
}

extern "C" int audio_init(int mirroring_latency_ms) {
    memset(&g_a, 0, sizeof(g_a));
    InitializeCriticalSection(&g_a.dec_lock);
    InitializeCriticalSection(&g_a.ring_lock);
    g_a.locks_ready = 1;
    g_a.gain = 1.0f;
    g_a.current_gain = 1.0f;
    g_a.volume_frac = 1.0f;
    g_a.remote_vol_lock_until_ms = 0;
    g_a.running = 1;
    g_a.prebuffering = 1;
    g_a.fade_in_rem = 220;
    audio_set_max_latency_ms(mirroring_latency_ms);

    g_a.av_frame = av_frame_alloc();
    g_a.av_pkt = av_packet_alloc();
    if (!g_a.av_frame || !g_a.av_pkt) return -1;

    g_a.play_thread = CreateThread(NULL, 0, wasapi_thread_proc, NULL, 0, NULL);
    return g_a.play_thread ? 0 : -1;
}

static float volume_frac_to_gain(float frac) {
    if (frac <= 0.001f) return 0.0f;
    if (frac > 1.0f) frac = 1.0f;
    float db = -24.0f + frac * 24.0f;
    float g = powf(10.0f, db / 20.0f);
    if (frac < 0.04f) g *= (frac / 0.04f);
    if (g > 1.0f) g = 1.0f;
    return g;
}

extern "C" void audio_set_volume_db(float volume_db) {
    if (GetTickCount64() < g_a.remote_vol_lock_until_ms) return;
    if (volume_db <= -140.0f) {
        g_a.gain = 0.0f;
        g_a.volume_frac = 0.0f;
    } else {
        float f = (volume_db + 30.0f) / 30.0f;
        if (f < 0.0f) f = 0.0f;
        if (f > 1.0f) f = 1.0f;
        g_a.volume_frac = f;
        g_a.gain = volume_frac_to_gain(f);
    }
}

extern "C" void audio_set_volume_linear(float frac) {
    if (frac < 0.0f) frac = 0.0f;
    if (frac > 1.0f) frac = 1.0f;
    g_a.remote_vol_lock_until_ms = GetTickCount64() + 550;
    g_a.volume_frac = frac;
    g_a.gain = volume_frac_to_gain(frac);
}

extern "C" float audio_get_volume_linear(void) {
    return g_a.volume_frac;
}

extern "C" int audio_is_playing_recent(void) {
    ULONGLONG last = g_a.last_pkt_ms;
    if (last == 0) return 0;
    return (GetTickCount64() - last) < 500 ? 1 : 0;
}

extern "C" void audio_get_diag(unsigned long *rx_pkts, unsigned long *dec_frames,
                               unsigned long *wasapi_pops, int *ring_bytes,
                               int *prebuf, int *last_av_err, unsigned long *last_wasapi_hr,
                               unsigned long *ms_since_pkt) {
    if (rx_pkts) *rx_pkts = (unsigned long)g_a.diag_rx_pkts;
    if (dec_frames) *dec_frames = (unsigned long)g_a.diag_dec_frames;
    if (wasapi_pops) *wasapi_pops = (unsigned long)g_a.diag_wasapi_pops;
    if (last_av_err) *last_av_err = (int)g_a.diag_last_av_err;
    if (last_wasapi_hr) *last_wasapi_hr = (unsigned long)g_a.diag_last_wasapi_hr;
    if (ms_since_pkt) {
        ULONGLONG last = g_a.last_pkt_ms;
        *ms_since_pkt = (last == 0) ? 999999UL : (unsigned long)(GetTickCount64() - last);
    }
    if (g_a.locks_ready && (ring_bytes || prebuf)) {
        EnterCriticalSection(&g_a.ring_lock);
        if (ring_bytes) *ring_bytes = (int)g_a.r_used;
        if (prebuf) *prebuf = g_a.prebuffering;
        LeaveCriticalSection(&g_a.ring_lock);
    }
}

static void audio_drain_frames_locked(int is_music) {
    while (avcodec_receive_frame(g_a.codec_ctx, g_a.av_frame) == 0) {
        InterlockedIncrement(&g_a.diag_dec_frames);
        int in_rate = g_a.av_frame->sample_rate > 0 ? g_a.av_frame->sample_rate : 44100;
        int in_fmt  = g_a.av_frame->format;
        int in_ch   = g_a.av_frame->ch_layout.nb_channels > 0 ? g_a.av_frame->ch_layout.nb_channels : 2;

        if (!g_a.swr_ctx || g_a.swr_in_rate != in_rate || g_a.swr_in_fmt != in_fmt || g_a.swr_in_ch != in_ch) {
            if (g_a.swr_ctx) swr_free(&g_a.swr_ctx);
            AVChannelLayout out_layout;
            AVChannelLayout in_layout;
            av_channel_layout_default(&out_layout, 2);
            if (g_a.av_frame->ch_layout.nb_channels > 0) {
                av_channel_layout_copy(&in_layout, &g_a.av_frame->ch_layout);
            } else {
                av_channel_layout_default(&in_layout, 2);
            }

            if (swr_alloc_set_opts2(
                    &g_a.swr_ctx,
                    &out_layout, AV_SAMPLE_FMT_S16, 44100,
                    &in_layout, (AVSampleFormat)in_fmt, in_rate,
                    0, NULL) == 0) {
                /* Habilitar remuestreo continuo para compensacion inaudible de deriva de reloj */
                av_opt_set_int(g_a.swr_ctx, "flags", SWR_FLAG_RESAMPLE, 0);
                if (swr_init(g_a.swr_ctx) == 0) {
                    g_a.swr_in_rate = in_rate;
                    g_a.swr_in_fmt  = in_fmt;
                    g_a.swr_in_ch   = in_ch;
                    g_a.last_comp_delta = 0;
                    g_a.comp_pkt_cnt = 0;
                } else {
                    swr_free(&g_a.swr_ctx);
                }
            } else if (g_a.swr_ctx) {
                swr_free(&g_a.swr_ctx);
            }
            av_channel_layout_uninit(&out_layout);
            av_channel_layout_uninit(&in_layout);
        }

        if (g_a.swr_ctx) {
            /* Compensacion suave de deriva iPhone <-> DAC PC (+-0.25% max, inaudible) */
            size_t cur_used = 0;
            int is_prebuf = 1;
            EnterCriticalSection(&g_a.ring_lock);
            cur_used = g_a.r_used;
            is_prebuf = g_a.prebuffering;
            LeaveCriticalSection(&g_a.ring_lock);

            if (!is_prebuf) {
                float fill_ms = (float)cur_used / 176.4f;
                if (g_a.avg_fill_ms <= 0.1f) g_a.avg_fill_ms = fill_ms;
                else g_a.avg_fill_ms += (fill_ms - g_a.avg_fill_ms) * 0.04f;

                if (++g_a.comp_pkt_cnt >= 40) {
                    g_a.comp_pkt_cnt = 0;
                    float target_ms;
                    float deadzone_ms;
                    if (is_music) {
                        target_ms = 480.0f;
                        deadzone_ms = 65.0f;
                    } else {
                        int lat = (int)g_a.mirroring_latency_ms;
                        if (lat < 85) lat = 85;
                        if (lat > 180) lat = 180;
                        target_ms = (float)lat;
                        deadzone_ms = 18.0f;
                    }
                    float err_ms = g_a.avg_fill_ms - target_ms;
                    int delta = 0;
                    if (fabsf(err_ms) > deadzone_ms) {
                        float excess = (err_ms > 0.0f) ? (err_ms - deadzone_ms) : (err_ms + deadzone_ms);
                        float ratio = -excess * 0.000025f;
                        if (ratio > 0.0025f) ratio = 0.0025f;
                        if (ratio < -0.0025f) ratio = -0.0025f;
                        delta = (int)lround(ratio * 44100.0f);
                    }
                    if (delta != 0 || g_a.last_comp_delta != 0) {
                        swr_set_compensation(g_a.swr_ctx, delta, 44100);
                        g_a.last_comp_delta = delta;
                    }
                }
            }

            int max_out = (int)av_rescale_rnd(
                swr_get_delay(g_a.swr_ctx, in_rate) + g_a.av_frame->nb_samples,
                44100, in_rate, AV_ROUND_UP
            ) + 64;
            if (max_out > 0 && max_out <= 16384) {
                int16_t pcm_buf[16384 * 2];
                uint8_t *out_planes[1] = { (uint8_t *)pcm_buf };
                int converted = swr_convert(
                    g_a.swr_ctx,
                    out_planes, max_out,
                    (const uint8_t **)g_a.av_frame->extended_data,
                    g_a.av_frame->nb_samples
                );
                if (converted > 0) {
                    ring_push((const uint8_t *)pcm_buf, (size_t)converted * 4, is_music);
                }
            }
        }
    }
}

extern "C" void audio_push_raw_pcm(const uint8_t *pcm, int bytes) {
    if (!pcm || bytes <= 0 || !g_a.locks_ready) return;
    if (InterlockedExchange(&g_raw_pcm_mode, 1) == 0) g_raw_cur_gain = g_a.gain;
    g_a.last_pkt_ms = GetTickCount64();
    ring_push(pcm, (size_t)bytes, 1);
}

extern "C" int audio_get_buffered_ms(void) {
    if (!g_a.locks_ready) return 0;
    EnterCriticalSection(&g_a.ring_lock);
    int ms = (int)((double)g_a.r_used / 176.4) + (int)g_wasapi_pad_ms;
    LeaveCriticalSection(&g_a.ring_lock);
    return ms;
}

extern "C" void audio_feed_packet(const uint8_t *data, int len, unsigned char ct) {
    if (!data || len <= 0 || !g_a.locks_ready) return;
    InterlockedExchange(&g_raw_pcm_mode, 0);
    ULONGLONG now_ms = GetTickCount64();
    ULONGLONG prev_ms = g_a.last_pkt_ms;
    g_a.last_pkt_ms = now_ms;
    InterlockedIncrement(&g_a.diag_rx_pkts);

    int is_music = (ct != 8) ? 1 : 0;
    int resumed_after_gap = (prev_ms != 0 && (now_ms - prev_ms) > 2500) ? 1 : 0;
    if (resumed_after_gap) {
        EnterCriticalSection(&g_a.ring_lock);
        ring_clear_locked();
        LeaveCriticalSection(&g_a.ring_lock);
        InterlockedExchange(&g_a.flush_req, 1);
    }

    EnterCriticalSection(&g_a.dec_lock);
    static int s_consec_av_err = 0;
    if (resumed_after_gap && ct != 1) {
        s_consec_av_err = 0;
        if (g_a.swr_ctx) {
            swr_set_compensation(g_a.swr_ctx, 0, 44100);
            g_a.last_comp_delta = 0;
        }
        printf("[AUDIO] Reanudacion tras pausa larga (%llu ms); reiniciando decodificador ct=%u...\n",
               (unsigned long long)(now_ms - prev_ms), (unsigned)ct);
        fflush(stdout);
        if (open_audio_decoder(ct) != 0) {
            LeaveCriticalSection(&g_a.dec_lock);
            return;
        }
    } else if (ct != g_a.active_ct) {
        s_consec_av_err = 0;
        if (open_audio_decoder(ct) != 0) {
            LeaveCriticalSection(&g_a.dec_lock);
            return;
        }
    }

    if (ct == 1) {
        ring_push(data, (size_t)len, is_music);
        LeaveCriticalSection(&g_a.dec_lock);
        return;
    }

    if (g_a.codec_ctx && av_new_packet(g_a.av_pkt, len) == 0) {
        memcpy(g_a.av_pkt->data, data, (size_t)len);
        int ret = avcodec_send_packet(g_a.codec_ctx, g_a.av_pkt);
        if (ret == AVERROR(EAGAIN)) {
            audio_drain_frames_locked(is_music);
            ret = avcodec_send_packet(g_a.codec_ctx, g_a.av_pkt);
        }
        if (ret == 0) {
            s_consec_av_err = 0;
            audio_drain_frames_locked(is_music);
        } else if (ret != AVERROR(EAGAIN)) {
            InterlockedExchange(&g_a.diag_last_av_err, ret);
            if (++s_consec_av_err >= 4) {
                s_consec_av_err = 0;
                printf("[AUDIO] Reabriendo decodificador ct=%u tras errores consecutivos (%d)...\n", (unsigned)ct, ret);
                fflush(stdout);
                open_audio_decoder(ct);
            }
        }
        av_packet_unref(g_a.av_pkt);
    }
    LeaveCriticalSection(&g_a.dec_lock);
}

extern "C" void audio_flush_buffer(void) {
    if (!g_a.locks_ready) return;
    g_a.last_pkt_ms = 0;
    EnterCriticalSection(&g_a.ring_lock);
    ring_clear_locked();
    LeaveCriticalSection(&g_a.ring_lock);

    EnterCriticalSection(&g_a.dec_lock);
    if (g_a.codec_ctx) avcodec_flush_buffers(g_a.codec_ctx);
    if (g_a.swr_ctx) {
        swr_set_compensation(g_a.swr_ctx, 0, 44100);
        g_a.last_comp_delta = 0;
    }
    LeaveCriticalSection(&g_a.dec_lock);

    InterlockedExchange(&g_a.flush_req, 1);
}

extern "C" void audio_destroy(void) {
    InterlockedExchange(&g_a.running, 0);
    if (g_a.play_thread) {
        WaitForSingleObject(g_a.play_thread, 2000);
        CloseHandle(g_a.play_thread);
        g_a.play_thread = NULL;
    }
    if (g_a.swr_ctx) swr_free(&g_a.swr_ctx);
    if (g_a.av_pkt) av_packet_free(&g_a.av_pkt);
    if (g_a.av_frame) av_frame_free(&g_a.av_frame);
    if (g_a.codec_ctx) avcodec_free_context(&g_a.codec_ctx);
    if (g_a.locks_ready) {
        DeleteCriticalSection(&g_a.ring_lock);
        DeleteCriticalSection(&g_a.dec_lock);
        g_a.locks_ready = 0;
    }
}
'@

# ----------------------------------------------------------
# 9) src/video_d3d11.h & src/video_d3d11.cpp (D3D11 + Tray + Icono + Interaccion)
# ----------------------------------------------------------
$videoH = @'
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
'@

$videoCpp = @'
#ifdef _WIN32_WINNT
#undef _WIN32_WINNT
#endif
#define _WIN32_WINNT 0x0A00
#ifndef NTDDI_VERSION
#define NTDDI_VERSION 0x0A000000
#endif
#include <windows.h>
#include <shellapi.h>
#include <d3d11.h>
#include <dxgi.h>
#include <dxgi1_2.h>
#include <dcomp.h>
#include <d3dcompiler.h>
#include <dwmapi.h>
#ifndef PBT_APMRESUMESUSPEND
#define PBT_APMRESUMESUSPEND 0x0007
#endif
#ifndef PBT_APMRESUMEAUTOMATIC
#define PBT_APMRESUMEAUTOMATIC 0x0012
#endif
#ifndef WS_EX_NOREDIRECTIONBITMAP
#define WS_EX_NOREDIRECTIONBITMAP 0x00200000L
#endif

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <math.h>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libswscale/swscale.h>
#include <libavutil/imgutils.h>
#include <libavutil/log.h>
}

#include "resource.h"
#include "video_d3d11.h"
#include "music_ui.h"
#include "audio_wasapi.h"
#include "url_player.h"
#include "dacp_client.h"
#include "smtc_bridge.h"

#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

#include <algorithm>
using std::min;
using std::max;
#include <gdiplus.h>
#define WM_APP_NEW_FRAME    (WM_APP + 1)
#define WM_APP_HIDE         (WM_APP + 2)
#define WM_APP_QUIT         (WM_APP + 3)
#define WM_APP_MUSIC_REDRAW  (WM_APP + 4)
#define WM_APP_APPLY_TOPMOST (WM_APP + 5)
#define WM_APP_URL_REDRAW    (WM_APP + 6)
#define WM_APP_CONNECTING     (WM_APP + 7)
#define WM_APP_URL_STOP_MORPH (WM_APP + 8)
#define TIMER_URL_HUD         2
#define TIMER_MUSIC_SHOW      3
#define TIMER_SPLASH_ANIM     4
#define TIMER_MUSIC_PP_ANIM   5
#define TIMER_MORPH_ANIM      6
extern "C" int music_ui_play_anim_active(void);
#define WM_APP_TRAY          (WM_APP + 10)
#define WM_APP_VSYNC         (WM_APP + 11)
#define WM_APP_SMTC_CMD      (WM_APP + 12)
#define WM_APP_SMTC_SYNC     (WM_APP + 13)

#define TIMER_MUSIC_TICK 101

#define MENU_STATUS_HEADER   2000
#define MENU_PRESET_LOW      2001
#define MENU_PRESET_BALANCED 2002
#define MENU_PRESET_HIGH     2003
#define MENU_PRESET_ULTRA    2004
#define MENU_FPS_30          2010
#define MENU_FPS_60          2011
#define MENU_TOGGLE_VSYNC    2020
#define MENU_TOGGLE_ASPECT   2021
#define MENU_TOGGLE_TOPMOST  2022
#define MENU_FULLSCREEN      2030
#define MENU_OPEN_CFG        2031
#define MENU_SHOW_WINDOW     2032
#define MENU_EXIT_APP        2099

enum DisplayMode {
    MODE_IDLE = 0,
    MODE_VIDEO = 1,
    MODE_MUSIC = 2,
    MODE_URL_VIDEO = 3
};

static const char *g_hlsl =
    "cbuffer FadeCB : register(b0) {\n"
    "    float fade_alpha; float vp_w; float vp_h; float corner_r;\n"
    "    float corner_n; float border_alpha; float pass_mode; float win_opacity;\n"
    "};\n"
    "struct VSOut { float4 pos : SV_Position; float2 uv : TEXCOORD0; };\n"
    "VSOut vs_main(uint id : SV_VertexID) {\n"
    "    VSOut o;\n"
    "    float2 uv = float2((id << 1) & 2, id & 2);\n"
    "    o.uv = uv;\n"
    "    o.pos = float4(uv.x * 2.0f - 1.0f, 1.0f - uv.y * 2.0f, 0.0f, 1.0f);\n"
    "    return o;\n"
    "}\n"
    "Texture2D tex0 : register(t0);\n"
    "Texture2D tex1 : register(t1);\n"
    "Texture2D tex2 : register(t2);\n"
    "SamplerState smp0 : register(s0);\n"
    "float4 ps_main(VSOut i) : SV_Target {\n"
    "    float mask = 1.0f;\n"
    "    float rim = 0.0f;\n"
    "    if (corner_r > 0.5f && vp_w > 2.0f && vp_h > 2.0f) {\n"
    "        float2 sz = float2(vp_w, vp_h);\n"
    "        float2 half_sz = sz * 0.5f;\n"
    "        float2 p = abs(i.uv - 0.5f) * sz;\n"
    "        float r_eff = min(corner_r * 1.528f, min(half_sz.x, half_sz.y) - 0.5f);\n"
    "        float2 q = p - (half_sz - r_eff);\n"
    "        float d;\n"
    "        if (q.x > 0.0f && q.y > 0.0f) {\n"
    "            float n = max(corner_n, 2.0f);\n"
    "            float2 qn = q / r_eff;\n"
    "            float dn = pow(pow(qn.x, n) + pow(qn.y, n), 1.0f / n);\n"
    "            float2 g = pow(max(qn, 1e-5f), n - 1.0f) * pow(max(dn, 1e-5f), 1.0f - n);\n"
    "            float gl = max(length(g), 1e-4f);\n"
    "            d = (dn - 1.0f) * r_eff / gl;\n"
    "        } else {\n"
    "            d = max(q.x, q.y) - r_eff;\n"
    "        }\n"
    "        mask = 1.0f - smoothstep(-0.65f, 0.65f, d);\n"
    "        rim = smoothstep(-1.75f, -0.75f, d) * (1.0f - smoothstep(-0.30f, 0.55f, d));\n"
    "    }\n"
    "    if (pass_mode > 2.5f) {\n"
    "        float y = tex0.Sample(smp0, i.uv).r;\n"
    "        float u = tex1.Sample(smp0, i.uv).r - 0.5f;\n"
    "        float v = tex2.Sample(smp0, i.uv).r - 0.5f;\n"
    "        float3 rgb;\n"
    "        if (pass_mode < 3.5f) {\n"
    "            y = (y - 16.0f / 255.0f) * (255.0f / 219.0f);\n"
    "            u *= (255.0f / 224.0f);\n"
    "            v *= (255.0f / 224.0f);\n"
    "            rgb = float3(y + 1.5748f * v, y - 0.1873f * u - 0.4681f * v, y + 1.8556f * u);\n"
    "        } else if (pass_mode < 4.5f) {\n"
    "            rgb = float3(y + 1.5748f * v, y - 0.1873f * u - 0.4681f * v, y + 1.8556f * u);\n"
    "        } else if (pass_mode < 5.5f) {\n"
    "            y = (y - 16.0f / 255.0f) * (255.0f / 219.0f);\n"
    "            u *= (255.0f / 224.0f);\n"
    "            v *= (255.0f / 224.0f);\n"
    "            rgb = float3(y + 1.4020f * v, y - 0.3441f * u - 0.7141f * v, y + 1.7720f * u);\n"
    "        } else {\n"
    "            rgb = float3(y + 1.4020f * v, y - 0.3441f * u - 0.7141f * v, y + 1.7720f * u);\n"
    "        }\n"
    "        rgb = saturate(rgb) * fade_alpha;\n"
    "        rgb = lerp(rgb, float3(1.0f, 1.0f, 1.0f), rim * border_alpha * max(fade_alpha, 0.35f));\n"
    "        float a = mask * win_opacity;\n"
    "        return float4(rgb * a, a);\n"
    "    }\n"
    "    if (pass_mode > 1.5f) {\n"
    "        float3 rgb = float3(1.0f, 1.0f, 1.0f) * (rim * border_alpha * 0.6f);\n"
    "        float a = mask * win_opacity;\n"
    "        return float4(rgb * a, a);\n"
    "    }\n"
    "    float4 c = tex0.Sample(smp0, i.uv);\n"
    "    if (pass_mode > 0.5f) {\n"
    "        float m = fade_alpha * mask * win_opacity;\n"
    "        return float4(c.rgb * m, c.a * m);\n"
    "    }\n"
    "    float3 rgb = c.rgb * fade_alpha;\n"
    "    rgb = lerp(rgb, float3(1.0f, 1.0f, 1.0f), rim * border_alpha * max(fade_alpha, 0.35f));\n"
    "    float a = mask * win_opacity;\n"
    "    return float4(rgb * a, a);\n"
    "}\n";

struct VideoState {
    CRITICAL_SECTION dec_lock;
    CRITICAL_SECTION frame_lock;
    int locks_ready;

    AVCodecContext *codec_ctx;
    AVFrame *av_frame;
    AVPacket *av_pkt;
    SwsContext *sws_ctx;
    int sws_w;
    int sws_h;
    int sws_fmt;
    int sws_range;
    int sws_cs;

    uint8_t *bgra_buf;
    int bgra_w;
    int bgra_h;
    int bgra_stride;
    int frame_dirty;
    volatile LONG frame_msg_pending;
    volatile LONG mode;
    UINT music_timer_ms;

    AirPlayConfig cfg;
    char cfg_path[MAX_PATH];
    VideoConfigChangedCb on_cfg_change;
    VideoExitRequestedCb on_exit_req;

    HANDLE ui_thread;
    HANDLE ui_ready_ev;
    HWND hwnd;
    HICON hicon_big;
    HICON hicon_small;
    NOTIFYICONDATAW nid;
    int tray_added;
    UINT msg_taskbar_created;
    char title[128];

    ID3D11Device *device;
    ID3D11DeviceContext *ctx;
    IDXGISwapChain *swapchain;
    ID3D11RenderTargetView *rtv;
    ID3D11VertexShader *vs;
    ID3D11PixelShader *ps;
    ID3D11SamplerState *sampler;
    ID3D11RasterizerState *rast;
    ID3D11Texture2D *video_tex;
    ID3D11ShaderResourceView *video_srv;
    ID3D11Texture2D *video_y_tex;
    ID3D11Texture2D *video_u_tex;
    ID3D11Texture2D *video_v_tex;
    ID3D11ShaderResourceView *video_y_srv;
    ID3D11ShaderResourceView *video_u_srv;
    ID3D11ShaderResourceView *video_v_srv;
    uint8_t *yuv_y_buf;
    uint8_t *yuv_u_buf;
    uint8_t *yuv_v_buf;
    int yuv_w;
    int yuv_h;
    int yuv_full_range;
    int yuv_is_601;
    int frame_is_yuv;
    int tex_is_yuv;
    int tex_yuv_full_range;
    int tex_yuv_is_601;
    int cur_codec_is_hevc;
    ID3D11Texture2D *hud_tex;
    ID3D11ShaderResourceView *hud_srv;
    ID3D11BlendState *blend_premul;
    ID3D11Buffer *fade_cb;
    IDCompositionDevice *dcomp_dev;
    IDCompositionTarget *dcomp_target;
    IDCompositionVisual *dcomp_visual;
    ID3D11Texture2D *ctrl_tex;
    ID3D11ShaderResourceView *ctrl_srv;
    uint8_t *ctrl_bgra;
    int ctrl_tex_w;
    int ctrl_tex_h;
    int ctrl_dirty;
    int ctrl_last_hover;
    int ctrl_last_max;
    int ctrl_last_top;
    int user_sized_in_move;
    int power_awake_mode;
    volatile LONG power_resume_pending;
    int smtc_music_play_override;
    ULONGLONG smtc_override_until_ms;
    float win_ctrl_alpha;
    int win_ctrl_hover;
    int win_ctrl_near_corner;
    double win_ctrl_last_move_s;
    int win_drag_pending;
    int win_drag_x;
    int win_drag_y;
    float corner_r_cur;
    int pop_anim_state;
    int pop_hide_cleanup;
    double pop_start_s;
    float pop_from_scale;
    float pop_scale;
    float pop_alpha;
    HANDLE vsync_thread;
    HANDLE vsync_wake_ev;
    HANDLE vsync_tick_ev;
    volatile LONG vsync_stop;
    volatile LONG vsync_active;
    volatile LONG vsync_msg_pending;
    double vsync_last_s;
    double hud_last_render_s;
    float url_hud_alpha_last;
    int hud_force_redraw;
    int last_url_mx;
    int last_url_my;
    float fade_alpha;
    int morph_state;
    int morph_to_music;
    double morph_start_s;
    RECT morph_from_rc;
    RECT morph_to_rc;
    RECT splash_cur_rc;
    volatile LONG url_stop_pending;
    int resize_anim_active;
    double resize_anim_start_s;
    RECT resize_from_rc;
    RECT resize_to_rc;
    uint8_t *hud_bgra;
    int url_hud_timer_on;
    int hud_tex_w;
    int hud_tex_h;
    HWND splash_hwnd;
    int splash_state;
    int splash_revealed;
    double splash_start_s;
    double splash_anim_s;
    RECT splash_from_rc;
    RECT splash_to_rc;
    ULONG_PTR gdip_tok;
    HDC splash_dc;
    HBITMAP splash_hbmp;
    HGDIOBJ splash_old_obj;
    void *splash_bits;
    int splash_dib_w;
    int splash_dib_h;
    uint32_t *splash_icon_px;
    uint32_t *splash_glyph_px;
    int splash_icon_size;
    int splash_timer_hi;
    double splash_last_render_s;
    uint32_t splash_bg_r;
    uint32_t splash_bg_g;
    uint32_t splash_bg_b;
    volatile LONG music_has_meta;
    volatile LONG music_has_art;
    int music_meta_seen_ui;
    int music_shown_this_session;
    ULONGLONG music_show_deadline_ms;
    int tex_w;
    int tex_h;
    int client_w;
    int client_h;
    float vp_x;
    float vp_y;
    float vp_w;
    float vp_h;
    int hover_hand;
    int drag_active;
    int tracking_mouse;
    VideoSessionCloseCb on_session_close_req;

    int is_fullscreen;
    WINDOWPLACEMENT saved_placement;
    DWORD saved_style;
};

static VideoState g_v;

template <typename T>
static void safe_release(T *&p) {
    if (p) {
        p->Release();
        p = NULL;
    }
}

static void on_music_redraw_from_lyrics(void) {
    if (g_v.hwnd && g_v.mode == MODE_MUSIC) {
        PostMessageW(g_v.hwnd, WM_APP_MUSIC_REDRAW, 0, 0);
    }
}

static void tray_add(HWND hwnd) {
    if (!hwnd || g_v.tray_added) return;
    memset(&g_v.nid, 0, sizeof(g_v.nid));
    g_v.nid.cbSize = sizeof(g_v.nid);
    g_v.nid.hWnd = hwnd;
    g_v.nid.uID = 1;
    g_v.nid.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
    g_v.nid.uCallbackMessage = WM_APP_TRAY;
    g_v.nid.hIcon = g_v.hicon_small ? g_v.hicon_small : g_v.hicon_big;

    char tip_utf8[128];
    snprintf(tip_utf8, sizeof(tip_utf8), "AirPlay - %s", g_v.title);
    MultiByteToWideChar(CP_UTF8, 0, tip_utf8, -1, g_v.nid.szTip, 128);
    g_v.nid.szTip[127] = L'\0';

    if (Shell_NotifyIconW(NIM_ADD, &g_v.nid)) {
        g_v.tray_added = 1;
    }
}

static void tray_remove(void) {
    if (g_v.tray_added) {
        Shell_NotifyIconW(NIM_DELETE, &g_v.nid);
        g_v.tray_added = 0;
    }
}

static int d3d_create_rtv(void) {
    safe_release(g_v.rtv);
    ID3D11Texture2D *backbuf = NULL;
    HRESULT hr = g_v.swapchain->GetBuffer(0, IID_ID3D11Texture2D, (void **)&backbuf);
    if (FAILED(hr) || !backbuf) return -1;
    hr = g_v.device->CreateRenderTargetView(backbuf, NULL, &g_v.rtv);
    backbuf->Release();
    return SUCCEEDED(hr) ? 0 : -1;
}

static const GUID kIID_IDXGIDevice         = { 0x54ec77fa, 0x1377, 0x44e6, { 0x8c, 0x32, 0x88, 0xfd, 0x5f, 0x44, 0xc8, 0x4c } };
static const GUID kIID_IDXGIAdapter        = { 0x2411e7e1, 0x12ac, 0x4ccf, { 0xbd, 0x14, 0x97, 0x98, 0xe8, 0x53, 0x4d, 0xc0 } };
static const GUID kIID_IDXGIFactory2       = { 0x50c83a1c, 0xe072, 0x4c48, { 0x87, 0xb0, 0x36, 0x30, 0xfa, 0x36, 0xa6, 0xd0 } };
static const GUID kIID_IDCompositionDevice = { 0xc37ea93a, 0xe7aa, 0x450d, { 0xb1, 0x6f, 0x97, 0x46, 0xcb, 0x04, 0x07, 0xf3 } };

static int d3d_init(HWND hwnd) {
    RECT rc;
    GetClientRect(hwnd, &rc);
    g_v.client_w = (rc.right - rc.left) > 0 ? (rc.right - rc.left) : 360;
    g_v.client_h = (rc.bottom - rc.top) > 0 ? (rc.bottom - rc.top) : 780;

    D3D_FEATURE_LEVEL levels[] = { D3D_FEATURE_LEVEL_11_0, D3D_FEATURE_LEVEL_10_1, D3D_FEATURE_LEVEL_10_0 };
    D3D_FEATURE_LEVEL chosen = D3D_FEATURE_LEVEL_11_0;
    UINT dev_flags = D3D11_CREATE_DEVICE_BGRA_SUPPORT;

    HRESULT hr = D3D11CreateDevice(
        NULL, D3D_DRIVER_TYPE_HARDWARE, NULL, dev_flags,
        levels, 3, D3D11_SDK_VERSION,
        &g_v.device, &chosen, &g_v.ctx
    );
    if (FAILED(hr)) {
        hr = D3D11CreateDevice(
            NULL, D3D_DRIVER_TYPE_WARP, NULL, dev_flags,
            levels, 3, D3D11_SDK_VERSION,
            &g_v.device, &chosen, &g_v.ctx
        );
        if (FAILED(hr)) return -1;
    }

    IDXGIDevice *dxgi_dev = NULL;
    IDXGIAdapter *dxgi_adp = NULL;
    IDXGIFactory2 *dxgi_fac = NULL;
    IDXGISwapChain1 *sc1 = NULL;
    int dcomp_ok = 0;

    if (SUCCEEDED(g_v.device->QueryInterface(kIID_IDXGIDevice, (void **)&dxgi_dev)) && dxgi_dev) {
        if (SUCCEEDED(dxgi_dev->GetParent(kIID_IDXGIAdapter, (void **)&dxgi_adp)) && dxgi_adp) {
            if (SUCCEEDED(dxgi_adp->GetParent(kIID_IDXGIFactory2, (void **)&dxgi_fac)) && dxgi_fac) {
                DXGI_SWAP_CHAIN_DESC1 scd;
                memset(&scd, 0, sizeof(scd));
                scd.Width = (UINT)g_v.client_w;
                scd.Height = (UINT)g_v.client_h;
                scd.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
                scd.SampleDesc.Count = 1;
                scd.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
                scd.BufferCount = 2;
                scd.Scaling = DXGI_SCALING_STRETCH;
                scd.SwapEffect = DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL;
                scd.AlphaMode = DXGI_ALPHA_MODE_PREMULTIPLIED;

                if (SUCCEEDED(dxgi_fac->CreateSwapChainForComposition(g_v.device, &scd, NULL, &sc1)) && sc1) {
                    if (SUCCEEDED(DCompositionCreateDevice(dxgi_dev, kIID_IDCompositionDevice, (void **)&g_v.dcomp_dev)) && g_v.dcomp_dev) {
                        if (SUCCEEDED(g_v.dcomp_dev->CreateTargetForHwnd(hwnd, TRUE, &g_v.dcomp_target)) &&
                            SUCCEEDED(g_v.dcomp_dev->CreateVisual(&g_v.dcomp_visual))) {
                            g_v.dcomp_visual->SetContent(sc1);
                            g_v.dcomp_target->SetRoot(g_v.dcomp_visual);
                            g_v.dcomp_dev->Commit();
                            g_v.swapchain = sc1;
                            sc1 = NULL;
                            dcomp_ok = 1;
                        }
                    }
                    if (!dcomp_ok && sc1) { sc1->Release(); sc1 = NULL; }
                }
                if (!dcomp_ok) {
                    safe_release(g_v.dcomp_visual);
                    safe_release(g_v.dcomp_target);
                    safe_release(g_v.dcomp_dev);
                    scd.AlphaMode = DXGI_ALPHA_MODE_IGNORE;
                    scd.SwapEffect = DXGI_SWAP_EFFECT_DISCARD;
                    scd.BufferCount = 1;
                    if (SUCCEEDED(dxgi_fac->CreateSwapChainForHwnd(g_v.device, hwnd, &scd, NULL, NULL, &sc1)) && sc1) {
                        g_v.swapchain = sc1;
                        sc1 = NULL;
                    }
                }
            }
        }
    }
    safe_release(dxgi_fac);
    safe_release(dxgi_adp);
    safe_release(dxgi_dev);
    if (!g_v.swapchain) return -1;

    if (d3d_create_rtv() != 0) return -1;

    ID3DBlob *vs_blob = NULL;
    ID3DBlob *ps_blob = NULL;
    ID3DBlob *err_blob = NULL;

    hr = D3DCompile(g_hlsl, strlen(g_hlsl), NULL, NULL, NULL, "vs_main", "vs_4_0", 0, 0, &vs_blob, &err_blob);
    if (err_blob) { err_blob->Release(); err_blob = NULL; }
    if (FAILED(hr)) return -1;

    hr = D3DCompile(g_hlsl, strlen(g_hlsl), NULL, NULL, NULL, "ps_main", "ps_4_0", 0, 0, &ps_blob, &err_blob);
    if (err_blob) { err_blob->Release(); err_blob = NULL; }
    if (FAILED(hr)) { vs_blob->Release(); return -1; }

    hr = g_v.device->CreateVertexShader(vs_blob->GetBufferPointer(), vs_blob->GetBufferSize(), NULL, &g_v.vs);
    vs_blob->Release();
    if (FAILED(hr)) { ps_blob->Release(); return -1; }

    hr = g_v.device->CreatePixelShader(ps_blob->GetBufferPointer(), ps_blob->GetBufferSize(), NULL, &g_v.ps);
    ps_blob->Release();
    if (FAILED(hr)) return -1;

    D3D11_SAMPLER_DESC samp;
    memset(&samp, 0, sizeof(samp));
    samp.Filter = D3D11_FILTER_MIN_MAG_MIP_LINEAR;
    samp.AddressU = D3D11_TEXTURE_ADDRESS_CLAMP;
    samp.AddressV = D3D11_TEXTURE_ADDRESS_CLAMP;
    samp.AddressW = D3D11_TEXTURE_ADDRESS_CLAMP;
    samp.ComparisonFunc = D3D11_COMPARISON_NEVER;
    samp.MaxLOD = D3D11_FLOAT32_MAX;
    if (FAILED(g_v.device->CreateSamplerState(&samp, &g_v.sampler))) return -1;

    D3D11_RASTERIZER_DESC rd;
    memset(&rd, 0, sizeof(rd));
    rd.FillMode = D3D11_FILL_SOLID;
    rd.CullMode = D3D11_CULL_NONE;
    rd.DepthClipEnable = TRUE;
    if (FAILED(g_v.device->CreateRasterizerState(&rd, &g_v.rast))) return -1;

    D3D11_BUFFER_DESC cbd;
    memset(&cbd, 0, sizeof(cbd));
    cbd.ByteWidth = 32;
    cbd.Usage = D3D11_USAGE_DEFAULT;
    cbd.BindFlags = D3D11_BIND_CONSTANT_BUFFER;
    float init_cb[8] = { 1.0f, 360.0f, 780.0f, 0.0f, 3.25f, 0.0f, 0.0f, 1.0f };
    D3D11_SUBRESOURCE_DATA init_sd;
    memset(&init_sd, 0, sizeof(init_sd));
    init_sd.pSysMem = init_cb;
    g_v.device->CreateBuffer(&cbd, &init_sd, &g_v.fade_cb);
    g_v.fade_alpha = 1.0f;
    g_v.pop_scale = 1.0f;
    g_v.pop_alpha = 1.0f;
    g_v.pop_from_scale = 1.0f;
    g_v.ctrl_dirty = 1;
    g_v.hud_force_redraw = 1;
    g_v.last_url_mx = -99999;
    g_v.last_url_my = -99999;
    g_v.ctrl_last_hover = -1;
    g_v.ctrl_last_max = -1;
    g_v.ctrl_last_top = -1;
    g_v.smtc_music_play_override = -1;
    g_v.smtc_override_until_ms = 0;

    return 0;
}

static void d3d_cleanup(void) {
    safe_release(g_v.video_srv);
    safe_release(g_v.video_tex);
    safe_release(g_v.video_y_srv);
    safe_release(g_v.video_u_srv);
    safe_release(g_v.video_v_srv);
    safe_release(g_v.video_y_tex);
    safe_release(g_v.video_u_tex);
    safe_release(g_v.video_v_tex);
    g_v.tex_is_yuv = 0;
    safe_release(g_v.hud_srv);
    safe_release(g_v.hud_tex);
    safe_release(g_v.ctrl_srv);
    safe_release(g_v.ctrl_tex);
    free(g_v.ctrl_bgra);
    g_v.ctrl_bgra = NULL;
    g_v.ctrl_tex_w = 0;
    g_v.ctrl_tex_h = 0;
    safe_release(g_v.blend_premul);
    safe_release(g_v.fade_cb);
    free(g_v.hud_bgra);
    g_v.hud_bgra = NULL;
    safe_release(g_v.rast);
    safe_release(g_v.sampler);
    safe_release(g_v.ps);
    safe_release(g_v.vs);
    safe_release(g_v.rtv);
    safe_release(g_v.dcomp_visual);
    safe_release(g_v.dcomp_target);
    safe_release(g_v.dcomp_dev);
    safe_release(g_v.swapchain);
    safe_release(g_v.ctx);
    safe_release(g_v.device);
    g_v.tex_w = 0;
    g_v.tex_h = 0;
}

static void get_non_client_size(HWND hwnd, int *out_w, int *out_h) {
    (void)hwnd;
    if (out_w) *out_w = 0;
    if (out_h) *out_h = 0;
}

static void d3d_render(void);
static void vsync_pacer_update(void);
static void win_pop_begin_open(HWND hwnd);
static void win_pop_begin_close(HWND hwnd, int do_cleanup);
static void win_pop_finish_close_now(HWND hwnd);
static void apply_topmost(HWND hwnd);
static void toggle_fullscreen(HWND hwnd);
static void refresh_music_frame_locked(void);
static void update_music_timer(HWND hwnd);
static void ensure_url_hud_timer(HWND hwnd);
static int  calc_content_window_rect(HWND hwnd, int content_w, int content_h, int is_music, RECT *out_rc);

static double splash_qpc_sec(void) {
    static LARGE_INTEGER freq = {};
    if (freq.QuadPart == 0) QueryPerformanceFrequency(&freq);
    LARGE_INTEGER now;
    QueryPerformanceCounter(&now);
    return (freq.QuadPart > 0) ? ((double)now.QuadPart / (double)freq.QuadPart) : ((double)GetTickCount64() / 1000.0);
}

static void splash_set_hi_timer(int enable) {
    typedef UINT (WINAPI *PFN_TimePeriod)(UINT);
    static HMODULE hwinmm = NULL;
    static PFN_TimePeriod pBegin = NULL;
    static PFN_TimePeriod pEnd = NULL;
    if (!hwinmm) {
        hwinmm = LoadLibraryW(L"winmm.dll");
        if (hwinmm) {
            pBegin = (PFN_TimePeriod)GetProcAddress(hwinmm, "timeBeginPeriod");
            pEnd   = (PFN_TimePeriod)GetProcAddress(hwinmm, "timeEndPeriod");
        }
    }
    if (enable && !g_v.splash_timer_hi && pBegin) {
        pBegin(1);
        g_v.splash_timer_hi = 1;
    } else if (!enable && g_v.splash_timer_hi && pEnd) {
        pEnd(1);
        g_v.splash_timer_hi = 0;
    }
}

static void splash_disable_dwm_transitions(HWND hwnd) {
    static HWND s_done_hwnd = NULL;
    if (!hwnd || hwnd == s_done_hwnd) return;
    s_done_hwnd = hwnd;
    typedef HRESULT (WINAPI *PFN_DwmSetAttr)(HWND, DWORD, LPCVOID, DWORD);
    static HMODULE hdwm = NULL;
    static PFN_DwmSetAttr pSet = NULL;
    if (!hdwm) {
        hdwm = LoadLibraryW(L"dwmapi.dll");
        if (hdwm) pSet = (PFN_DwmSetAttr)GetProcAddress(hdwm, "DwmSetWindowAttribute");
    }
    if (pSet) {
        BOOL val = TRUE;
        pSet(hwnd, 3 /* DWMWA_TRANSITIONS_FORCEDISABLED */, &val, sizeof(val));
    }
}

static int splash_ensure_dib(int need_w, int need_h) {
    if (need_w < 64) need_w = 64;
    if (need_h < 64) need_h = 64;
    if (g_v.splash_dc && g_v.splash_hbmp && g_v.splash_bits &&
        g_v.splash_dib_w >= need_w && g_v.splash_dib_h >= need_h) {
        return 1;
    }
    int alloc_w = (need_w > g_v.splash_dib_w) ? need_w : g_v.splash_dib_w;
    int alloc_h = (need_h > g_v.splash_dib_h) ? need_h : g_v.splash_dib_h;
    if (alloc_w < 320) alloc_w = 320;
    if (alloc_h < 320) alloc_h = 320;

    if (g_v.splash_dc) {
        if (g_v.splash_old_obj) SelectObject(g_v.splash_dc, g_v.splash_old_obj);
        if (g_v.splash_hbmp) DeleteObject(g_v.splash_hbmp);
        DeleteDC(g_v.splash_dc);
        g_v.splash_dc = NULL;
        g_v.splash_hbmp = NULL;
        g_v.splash_old_obj = NULL;
        g_v.splash_bits = NULL;
        g_v.splash_dib_w = 0;
        g_v.splash_dib_h = 0;
    }

    BITMAPINFO bmi;
    memset(&bmi, 0, sizeof(bmi));
    bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bmi.bmiHeader.biWidth = alloc_w;
    bmi.bmiHeader.biHeight = -alloc_h;
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;
    bmi.bmiHeader.biCompression = BI_RGB;

    HDC scr_dc = GetDC(NULL);
    HDC mem_dc = CreateCompatibleDC(scr_dc);
    void *bits = NULL;
    HBITMAP hbmp = CreateDIBSection(mem_dc, &bmi, DIB_RGB_COLORS, &bits, NULL, 0);
    ReleaseDC(NULL, scr_dc);
    if (!hbmp || !bits) {
        if (hbmp) DeleteObject(hbmp);
        if (mem_dc) DeleteDC(mem_dc);
        return 0;
    }
    g_v.splash_dc = mem_dc;
    g_v.splash_hbmp = hbmp;
    g_v.splash_old_obj = SelectObject(mem_dc, hbmp);
    g_v.splash_bits = bits;
    g_v.splash_dib_w = alloc_w;
    g_v.splash_dib_h = alloc_h;
    return 1;
}

static void splash_free_resources(void) {
    splash_set_hi_timer(0);
    if (g_v.splash_dc) {
        if (g_v.splash_old_obj) SelectObject(g_v.splash_dc, g_v.splash_old_obj);
        if (g_v.splash_hbmp) DeleteObject(g_v.splash_hbmp);
        DeleteDC(g_v.splash_dc);
        g_v.splash_dc = NULL;
        g_v.splash_hbmp = NULL;
        g_v.splash_old_obj = NULL;
        g_v.splash_bits = NULL;
        g_v.splash_dib_w = 0;
        g_v.splash_dib_h = 0;
    }
    free(g_v.splash_icon_px);
    g_v.splash_icon_px = NULL;
    free(g_v.splash_glyph_px);
    g_v.splash_glyph_px = NULL;
    g_v.splash_icon_size = 0;
}

static void splash_add_round_rect_f(Gdiplus::GraphicsPath &path, float x, float y, float w, float h, float r) {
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

static void splash_downsample_2x(const uint32_t *hi, uint32_t *dst, int S) {
    int SS = S * 2;
    for (int y = 0; y < S; y++) {
        const uint32_t *r0 = hi + (y * 2) * SS;
        const uint32_t *r1 = hi + (y * 2 + 1) * SS;
        uint32_t *dst_row = dst + y * S;
        for (int x = 0; x < S; x++) {
            uint32_t p0 = r0[x * 2],     p1 = r0[x * 2 + 1];
            uint32_t p2 = r1[x * 2],     p3 = r1[x * 2 + 1];
            uint32_t a   = (((p0 >> 24) & 0xFFu) + ((p1 >> 24) & 0xFFu) + ((p2 >> 24) & 0xFFu) + ((p3 >> 24) & 0xFFu) + 2u) >> 2;
            uint32_t r   = (((p0 >> 16) & 0xFFu) + ((p1 >> 16) & 0xFFu) + ((p2 >> 16) & 0xFFu) + ((p3 >> 16) & 0xFFu) + 2u) >> 2;
            uint32_t g_c = (((p0 >> 8)  & 0xFFu) + ((p1 >> 8)  & 0xFFu) + ((p2 >> 8)  & 0xFFu) + ((p3 >> 8)  & 0xFFu) + 2u) >> 2;
            uint32_t b   = ((p0 & 0xFFu) + (p1 & 0xFFu) + (p2 & 0xFFu) + (p3 & 0xFFu) + 2u) >> 2;
            dst_row[x] = (a << 24) | (r << 16) | (g_c << 8) | b;
        }
    }
}

static void splash_draw_airplay_glyph_hi(Gdiplus::Graphics &g, int SS) {
    float cx = (float)SS * 0.5f;
    float rx = 102.0f, ry = 104.0f, rw = 276.0f, rh = 184.0f;
    float rr = 34.0f, d = rr * 2.0f, gap = 60.0f;

    Gdiplus::GraphicsPath mon_p;
    mon_p.AddLine(cx - gap, ry + rh, rx + rr, ry + rh);
    mon_p.AddArc(rx, ry + rh - d, d, d, 90.0f, 90.0f);
    mon_p.AddLine(rx, ry + rh - rr, rx, ry + rr);
    mon_p.AddArc(rx, ry, d, d, 180.0f, 90.0f);
    mon_p.AddLine(rx + rr, ry, rx + rw - rr, ry);
    mon_p.AddArc(rx + rw - d, ry, d, d, 270.0f, 90.0f);
    mon_p.AddLine(rx + rw, ry + rr, rx + rw, ry + rh - rr);
    mon_p.AddArc(rx + rw - d, ry + rh - d, d, d, 0.0f, 90.0f);
    mon_p.AddLine(rx + rw - rr, ry + rh, cx + gap, ry + rh);

    Gdiplus::Pen pen_mon(Gdiplus::Color(255, 255, 255, 255), 34.0f);
    pen_mon.SetStartCap(Gdiplus::LineCapRound);
    pen_mon.SetEndCap(Gdiplus::LineCapRound);
    pen_mon.SetLineJoin(Gdiplus::LineJoinRound);
    g.DrawPath(&pen_mon, &mon_p);

    /* Punta del triangulo alineada al borde interno inferior del monitor (274) para que el interior quede simetrico */
    Gdiplus::PointF tri[3] = {
        Gdiplus::PointF(cx, 274.0f),
        Gdiplus::PointF(cx + 90.0f, 376.0f),
        Gdiplus::PointF(cx - 90.0f, 376.0f)
    };
    Gdiplus::SolidBrush br_tri(Gdiplus::Color(255, 255, 255, 255));
    Gdiplus::Pen pen_tri(Gdiplus::Color(255, 255, 255, 255), 8.0f);
    pen_tri.SetLineJoin(Gdiplus::LineJoinRound);
    g.FillPolygon(&br_tri, tri, 3);
    g.DrawPolygon(&pen_tri, tri, 3);
}

static void splash_build_icon_cache(HINSTANCE hinst) {
    (void)hinst;
    const int S = 240;     /* 4x icono base iOS */
    const int SS = S * 2;  /* Supermuestreo 2x (480x480 -> 240x240) */
    free(g_v.splash_icon_px);
    free(g_v.splash_glyph_px);
    g_v.splash_icon_px  = (uint32_t *)calloc((size_t)S * (size_t)S, sizeof(uint32_t));
    g_v.splash_glyph_px = (uint32_t *)calloc((size_t)S * (size_t)S, sizeof(uint32_t));
    g_v.splash_icon_size = S;
    g_v.splash_bg_r = 26;
    g_v.splash_bg_g = 28;
    g_v.splash_bg_b = 33;
    if (!g_v.splash_icon_px || !g_v.splash_glyph_px) return;

    uint32_t *hi_full  = (uint32_t *)calloc((size_t)SS * (size_t)SS, sizeof(uint32_t));
    uint32_t *hi_glyph = (uint32_t *)calloc((size_t)SS * (size_t)SS, sizeof(uint32_t));
    if (!hi_full || !hi_glyph) {
        free(hi_full);
        free(hi_glyph);
        return;
    }

    int loaded_custom = 0;
    wchar_t png_path[MAX_PATH];
    DWORD plen = GetModuleFileNameW(NULL, png_path, MAX_PATH);
    if (plen > 0 && plen < MAX_PATH - 20) {
        wchar_t *slash = wcsrchr(png_path, L'\\');
        if (slash) {
            wcscpy(slash + 1, L"splash_icon.png");
            if (GetFileAttributesW(png_path) != INVALID_FILE_ATTRIBUTES) {
                Gdiplus::Bitmap ext_bmp(png_path);
                if (ext_bmp.GetLastStatus() == Gdiplus::Ok && ext_bmp.GetWidth() > 0 && ext_bmp.GetHeight() > 0) {
                    Gdiplus::Bitmap dst_hi(SS, SS, SS * 4, PixelFormat32bppPARGB, (BYTE *)hi_full);
                    Gdiplus::Graphics g(&dst_hi);
                    g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
                    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
                    g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
                    g.SetCompositingQuality(Gdiplus::CompositingQualityHighQuality);

                    Gdiplus::GraphicsPath clip_p;
                    splash_add_round_rect_f(clip_p, 2.0f, 2.0f, (float)(SS - 4), (float)(SS - 4), 106.0f);
                    g.SetClip(&clip_p);

                    Gdiplus::ImageAttributes ia;
                    ia.SetWrapMode(Gdiplus::WrapModeTileFlipXY);
                    Gdiplus::Rect dst_rc(0, 0, SS, SS);
                    g.DrawImage(&ext_bmp, dst_rc, 0, 0, (INT)ext_bmp.GetWidth(), (INT)ext_bmp.GetHeight(), Gdiplus::UnitPixel, &ia);
                    memcpy(hi_glyph, hi_full, (size_t)SS * (size_t)SS * 4);
                    loaded_custom = 1;
                }
            }
        }
    }

    if (!loaded_custom) {
        /* 1) Icono completo en reposo (cuerpo carbon + borde gris al ras + glifo AirPlay) */
        {
            Gdiplus::Bitmap dst_hi(SS, SS, SS * 4, PixelFormat32bppPARGB, (BYTE *)hi_full);
            Gdiplus::Graphics g(&dst_hi);
            g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
            g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
            g.SetCompositingQuality(Gdiplus::CompositingQualityHighQuality);

            Gdiplus::GraphicsPath outer_p;
            splash_add_round_rect_f(outer_p, 2.0f, 2.0f, (float)(SS - 4), (float)(SS - 4), 106.0f);
            Gdiplus::LinearGradientBrush br_bg(
                Gdiplus::PointF(0.0f, 0.0f),
                Gdiplus::PointF(0.0f, (float)SS + 2.0f),
                Gdiplus::Color(255, 36, 38, 44),
                Gdiplus::Color(255, 20, 21, 25)
            );
            br_bg.SetWrapMode(Gdiplus::WrapModeTileFlipXY);
            g.FillPath(&br_bg, &outer_p);

            Gdiplus::GraphicsPath rim_p;
            splash_add_round_rect_f(rim_p, 9.0f, 9.0f, (float)(SS - 18), (float)(SS - 18), 99.0f);
            Gdiplus::LinearGradientBrush br_rim(
                Gdiplus::PointF(0.0f, 0.0f),
                Gdiplus::PointF(0.0f, (float)SS + 2.0f),
                Gdiplus::Color(255, 108, 112, 120),
                Gdiplus::Color(255, 70, 73, 80)
            );
            br_rim.SetWrapMode(Gdiplus::WrapModeTileFlipXY);
            Gdiplus::Pen pen_rim(&br_rim, 14.0f);
            g.DrawPath(&pen_rim, &rim_p);

            Gdiplus::GraphicsPath in_p;
            splash_add_round_rect_f(in_p, 17.0f, 17.0f, (float)(SS - 34), (float)(SS - 34), 91.0f);
            Gdiplus::Pen pen_in(Gdiplus::Color(165, 10, 11, 14), 2.0f);
            g.DrawPath(&pen_in, &in_p);

            splash_draw_airplay_glyph_hi(g, SS);
        }

        /* 2) Solo el glifo blanco sobre transparente (para escalarlo levemente y desvanecerlo rapido al abrir) */
        {
            Gdiplus::Bitmap dst_g(SS, SS, SS * 4, PixelFormat32bppPARGB, (BYTE *)hi_glyph);
            Gdiplus::Graphics gg(&dst_g);
            gg.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
            gg.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
            gg.SetCompositingQuality(Gdiplus::CompositingQualityHighQuality);
            splash_draw_airplay_glyph_hi(gg, SS);
        }
    }

    splash_downsample_2x(hi_full,  g_v.splash_icon_px,  S);
    splash_downsample_2x(hi_glyph, g_v.splash_glyph_px, S);
    free(hi_full);
    free(hi_glyph);

    uint32_t sc = g_v.splash_icon_px[(S * 2 / 5) * S + (S / 2)];
    if (((sc >> 24) & 0xFFu) >= 240u) {
        g_v.splash_bg_r = (sc >> 16) & 0xFFu;
        g_v.splash_bg_g = (sc >> 8)  & 0xFFu;
        g_v.splash_bg_b = sc & 0xFFu;
    }
}

static int has_saved_win_pos(void) {
    if (g_v.cfg.win_cx <= -32000 || g_v.cfg.win_cx >= 32000 ||
        g_v.cfg.win_cy <= -32000 || g_v.cfg.win_cy >= 32000) return 0;
    POINT pt = { g_v.cfg.win_cx, g_v.cfg.win_cy };
    return (MonitorFromPoint(pt, MONITOR_DEFAULTTONULL) != NULL) ? 1 : 0;
}

static RECT splash_calc_home_rect(HWND main_hwnd) {
    HMONITOR mon = NULL;
    if (has_saved_win_pos()) {
        POINT pt = { g_v.cfg.win_cx, g_v.cfg.win_cy };
        mon = MonitorFromPoint(pt, MONITOR_DEFAULTTONEAREST);
    } else {
        mon = MonitorFromWindow(main_hwnd, MONITOR_DEFAULTTOPRIMARY);
    }
    MONITORINFO mi;
    mi.cbSize = sizeof(mi);
    GetMonitorInfoW(mon, &mi);
    int ww = mi.rcWork.right - mi.rcWork.left;
    int wh = mi.rcWork.bottom - mi.rcWork.top;
    const int side = 240;
    int x = has_saved_win_pos() ? (g_v.cfg.win_cx - side / 2) : (mi.rcWork.left + (ww - side) / 2);
    int y = has_saved_win_pos() ? (g_v.cfg.win_cy - side / 2) : (mi.rcWork.top  + (wh - side) / 2);
    if (x < mi.rcWork.left) x = mi.rcWork.left;
    if (y < mi.rcWork.top)  y = mi.rcWork.top;
    if (x + side > mi.rcWork.right)  x = mi.rcWork.right  - side;
    if (y + side > mi.rcWork.bottom) y = mi.rcWork.bottom - side;
    RECT r = { x, y, x + side, y + side };
    return r;
}

static void splash_draw_spinner_in_monitor(uint32_t *dst, int stride, int cw, int ch, float alpha, double spinner_sec) {
    if (alpha <= 0.02f || cw < 64 || ch < 64) return;
    /* Centro geometrico exacto de toda la ventanita de carga (240x240) */
    float sc = (float)cw / 240.0f;
    float cx = (float)cw * 0.5f;
    float cy = (float)ch * 0.5f;

    Gdiplus::Bitmap bmp(cw, ch, stride * 4, PixelFormat32bppPARGB, (BYTE *)dst);
    Gdiplus::Graphics g(&bmp);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);

    float r_in  = 6.2f * sc;
    float r_out = 13.8f * sc;
    float pen_w = 2.6f * sc;
    int head = (int)(spinner_sec * 12.0) % 12;
    const float kPi = 3.14159265f;
    for (int i = 0; i < 12; i++) {
        int dist = (head - i + 12) % 12;
        float t = 1.0f - (float)dist / 12.0f;
        int a_sp = (int)lround((52.0f + 203.0f * (t * t)) * alpha);
        if (a_sp > 255) a_sp = 255;
        if (a_sp < 0) a_sp = 0;
        float ang = ((float)i * 30.0f - 90.0f) * (kPi / 180.0f);
        float ca = cosf(ang), sa = sinf(ang);
        Gdiplus::Pen ps(Gdiplus::Color((BYTE)a_sp, 255, 255, 255), pen_w);
        ps.SetStartCap(Gdiplus::LineCapRound);
        ps.SetEndCap(Gdiplus::LineCapRound);
        g.DrawLine(&ps, cx + ca * r_in, cy + sa * r_in, cx + ca * r_out, cy + sa * r_out);
    }
}

static void splash_render_fast(const RECT &card_rc, float corner_r, float global_alpha,
                               float glyph_alpha, float glyph_scale, float black_mix,
                               int show_spinner, double spinner_sec) {
    if (!g_v.splash_hwnd) return;
    int cw = card_rc.right - card_rc.left;
    int ch = card_rc.bottom - card_rc.top;
    if (cw < 24 || ch < 24) return;
    if (global_alpha < 0.0f) global_alpha = 0.0f;
    if (global_alpha > 1.0f) global_alpha = 1.0f;
    if (glyph_alpha < 0.0f) glyph_alpha = 0.0f;
    if (glyph_alpha > 1.0f) glyph_alpha = 1.0f;
    if (black_mix < 0.0f) black_mix = 0.0f;
    if (black_mix > 1.0f) black_mix = 1.0f;

    if (!splash_ensure_dib(cw, ch)) return;

    int stride = g_v.splash_dib_w;
    uint32_t *dst = (uint32_t *)g_v.splash_bits;
    int S = g_v.splash_icon_size;

    /* Estado de carga en reposo (240x240): copia exacta del icono Retina + spinner centrado en el monitor */
    if (g_v.splash_icon_px && S > 0 && cw == S && ch == S && glyph_alpha >= 0.995f && global_alpha >= 0.995f && black_mix <= 0.005f) {
        for (int y = 0; y < S; y++) {
            memcpy(dst + y * stride, g_v.splash_icon_px + y * S, (size_t)S * 4);
        }
        if (show_spinner) {
            splash_draw_spinner_in_monitor(dst, stride, cw, ch, 1.0f, spinner_sec);
        }
        HDC scr_dc = GetDC(NULL);
        POINT pt_dst = { card_rc.left, card_rc.top };
        SIZE  sz_wnd = { cw, ch };
        POINT pt_src = { 0, 0 };
        BLENDFUNCTION bf = { AC_SRC_OVER, 0, 255, AC_SRC_ALPHA };
        UpdateLayeredWindow(g_v.splash_hwnd, scr_dc, &pt_dst, &sz_wnd, g_v.splash_dc, &pt_src, 0, &bf, ULW_ALPHA);
        ReleaseDC(NULL, scr_dc);
        return;
    }

    /* 1) Rectangulo redondeado en expansion: pasa rapidamente a negro absoluto (#000000) con el borde gris fundiendose en los bordes */
    float R = corner_r;
    if (R * 2.0f > (float)cw) R = (float)cw * 0.5f;
    if (R * 2.0f > (float)ch) R = (float)ch * 0.5f;
    if (R < 1.0f) R = 1.0f;

    uint32_t ga_i = (uint32_t)lround(255.0f * global_alpha);
    if (ga_i > 255u) ga_i = 255u;
    float keep_bg = 1.0f - black_mix;
    uint32_t base_r = (uint32_t)lround((float)g_v.splash_bg_r * keep_bg);
    uint32_t base_g = (uint32_t)lround((float)g_v.splash_bg_g * keep_bg);
    uint32_t base_b = (uint32_t)lround((float)g_v.splash_bg_b * keep_bg);
    uint32_t fill_px = (ga_i << 24) |
                       (((base_r * ga_i + 127u) / 255u) << 16) |
                       (((base_g * ga_i + 127u) / 255u) << 8)  |
                       ((base_b * ga_i + 127u) / 255u);

    int has_rim = (keep_bg > 0.015f);
    const float rim_w = 7.0f;
    uint32_t rim_r = (uint32_t)lround(base_r + (90.0f - (float)base_r) * keep_bg);
    uint32_t rim_g = (uint32_t)lround(base_g + (94.0f - (float)base_g) * keep_bg);
    uint32_t rim_b = (uint32_t)lround(base_b + (102.0f - (float)base_b) * keep_bg);
    uint32_t rim_px = (ga_i << 24) |
                      (((rim_r * ga_i + 127u) / 255u) << 16) |
                      (((rim_g * ga_i + 127u) / 255u) << 8)  |
                      ((rim_b * ga_i + 127u) / 255u);

    auto pack_edge = [&](float cov, float dist_edge) -> uint32_t {
        if (cov <= 0.0f) return 0u;
        uint32_t a = (cov >= 1.0f) ? ga_i : (uint32_t)lround(cov * (float)ga_i);
        uint32_t cr = base_r, cg = base_g, cb = base_b;
        if (has_rim && dist_edge < rim_w) {
            float rt = (dist_edge < rim_w - 1.5f) ? 1.0f : ((rim_w - dist_edge) / 1.5f);
            if (rt < 0.0f) rt = 0.0f;
            cr = (uint32_t)lround((float)base_r + ((float)rim_r - (float)base_r) * rt);
            cg = (uint32_t)lround((float)base_g + ((float)rim_g - (float)base_g) * rt);
            cb = (uint32_t)lround((float)base_b + ((float)rim_b - (float)base_b) * rt);
        }
        return (a << 24) |
               (((cr * a + 127u) / 255u) << 16) |
               (((cg * a + 127u) / 255u) << 8)  |
               ((cb * a + 127u) / 255u);
    };

    int ir = (int)ceilf(R);
    int irim = has_rim ? 8 : 0;
    for (int y = 0; y < ch; y++) {
        uint32_t *row = dst + y * stride;
        if (y >= ir && y < ch - ir) {
            if (!has_rim) {
                for (int x = 0; x < cw; x++) row[x] = fill_px;
            } else {
                int xl = (irim < cw) ? irim : cw;
                int xr = (cw - irim > xl) ? (cw - irim) : xl;
                for (int x = 0; x < xl; x++) row[x] = pack_edge(1.0f, (float)x + 0.5f);
                for (int x = xl; x < xr; x++) row[x] = fill_px;
                for (int x = xr; x < cw; x++) row[x] = pack_edge(1.0f, (float)cw - ((float)x + 0.5f));
            }
        } else {
            float fy = (float)y + 0.5f;
            float cy = (fy < R) ? R : ((float)ch - R);
            float dy = fy - cy;
            float dy2 = dy * dy;
            float dy_edge = (fy < R) ? fy : ((float)ch - fy);
            int x_left_end = (ir < cw) ? ir : cw;
            int x_right_beg = (cw - ir > x_left_end) ? (cw - ir) : x_left_end;

            for (int x = 0; x < x_left_end; x++) {
                float dx = ((float)x + 0.5f) - R;
                float d = sqrtf(dx * dx + dy2);
                row[x] = pack_edge(R - d + 0.5f, R - d);
            }
            if (has_rim && dy_edge < rim_w) {
                uint32_t mid_px = (dy_edge < rim_w - 1.5f) ? rim_px : pack_edge(1.0f, dy_edge);
                for (int x = x_left_end; x < x_right_beg; x++) row[x] = mid_px;
            } else {
                for (int x = x_left_end; x < x_right_beg; x++) row[x] = fill_px;
            }
            for (int x = x_right_beg; x < cw; x++) {
                float dx = ((float)x + 0.5f) - ((float)cw - R);
                float d = sqrtf(dx * dx + dy2);
                row[x] = pack_edge(R - d + 0.5f, R - d);
            }
        }
    }

    /* 2) Glifo AirPlay: crece apenas un ~16% y desaparece por completo en los primeros ~95ms */
    if (g_v.splash_glyph_px && S > 0 && glyph_alpha > 0.01f) {
        int side = (int)lround((float)S * glyph_scale);
        if (side < 24) side = 24;
        int ox = (cw - side) / 2;
        int oy = (ch - side) / 2;
        uint32_t ia_u = (uint32_t)lround(255.0f * glyph_alpha);
        if (ia_u > 255u) ia_u = 255u;
        float inv_side = (side > 1) ? ((float)(S - 1) / (float)(side - 1)) : 0.0f;

        int y_beg = (oy > 0) ? oy : 0;
        int y_end = (oy + side < ch) ? (oy + side) : ch;
        int x_beg = (ox > 0) ? ox : 0;
        int x_end = (ox + side < cw) ? (ox + side) : cw;

        for (int dy = y_beg; dy < y_end; dy++) {
            float fsy = (float)(dy - oy) * inv_side;
            int sy0 = (int)fsy;
            int sy1 = (sy0 + 1 < S) ? (sy0 + 1) : (S - 1);
            float wy = fsy - (float)sy0;
            const uint32_t *srow0 = g_v.splash_glyph_px + sy0 * S;
            const uint32_t *srow1 = g_v.splash_glyph_px + sy1 * S;
            uint32_t *drow = dst + dy * stride;

            for (int dx = x_beg; dx < x_end; dx++) {
                uint32_t dp = drow[dx];
                uint32_t da = (dp >> 24) & 0xFFu;
                if (da == 0u) continue;

                float fsx = (float)(dx - ox) * inv_side;
                int sx0 = (int)fsx;
                int sx1 = (sx0 + 1 < S) ? (sx0 + 1) : (S - 1);
                float wx = fsx - (float)sx0;

                uint32_t p00 = srow0[sx0], p10 = srow0[sx1];
                uint32_t p01 = srow1[sx0], p11 = srow1[sx1];
                float w00 = (1.0f - wx) * (1.0f - wy);
                float w10 = wx * (1.0f - wy);
                float w01 = (1.0f - wx) * wy;
                float w11 = wx * wy;

                uint32_t sa = (uint32_t)(((p00 >> 24) & 0xFFu) * w00 + ((p10 >> 24) & 0xFFu) * w10 +
                                         ((p01 >> 24) & 0xFFu) * w01 + ((p11 >> 24) & 0xFFu) * w11 + 0.5f);
                if (sa == 0u) continue;
                uint32_t sr_s = (uint32_t)(((p00 >> 16) & 0xFFu) * w00 + ((p10 >> 16) & 0xFFu) * w10 +
                                           ((p01 >> 16) & 0xFFu) * w01 + ((p11 >> 16) & 0xFFu) * w11 + 0.5f);
                uint32_t sg_s = (uint32_t)(((p00 >> 8)  & 0xFFu) * w00 + ((p10 >> 8)  & 0xFFu) * w10 +
                                           ((p01 >> 8)  & 0xFFu) * w01 + ((p11 >> 8)  & 0xFFu) * w11 + 0.5f);
                uint32_t sb_s = (uint32_t)((p00 & 0xFFu) * w00 + (p10 & 0xFFu) * w10 +
                                           (p01 & 0xFFu) * w01 + (p11 & 0xFFu) * w11 + 0.5f);

                uint32_t eff_a = (sa * ia_u + 127u) / 255u;
                uint32_t inv_a = 255u - eff_a;
                uint32_t mult = (ia_u * da + 127u) / 255u;

                uint32_t out_r = (sr_s * mult + 127u) / 255u + (((dp >> 16) & 0xFFu) * inv_a + 127u) / 255u;
                uint32_t out_g = (sg_s * mult + 127u) / 255u + (((dp >> 8)  & 0xFFu) * inv_a + 127u) / 255u;
                uint32_t out_b = (sb_s * mult + 127u) / 255u + ((dp & 0xFFu)         * inv_a + 127u) / 255u;
                if (out_r > da) out_r = da;
                if (out_g > da) out_g = da;
                if (out_b > da) out_b = da;
                drow[dx] = (da << 24) | (out_r << 16) | (out_g << 8) | out_b;
            }
        }
    }

    if (show_spinner) {
        splash_draw_spinner_in_monitor(dst, stride, cw, ch, global_alpha * glyph_alpha, spinner_sec);
    }

    HDC scr_dc = GetDC(NULL);
    POINT pt_dst = { card_rc.left, card_rc.top };
    SIZE  sz_wnd = { cw, ch };
    POINT pt_src = { 0, 0 };
    BLENDFUNCTION bf = { AC_SRC_OVER, 0, 255, AC_SRC_ALPHA };
    UpdateLayeredWindow(g_v.splash_hwnd, scr_dc, &pt_dst, &sz_wnd, g_v.splash_dc, &pt_src, 0, &bf, ULW_ALPHA);
    ReleaseDC(NULL, scr_dc);
}

static void splash_hide_now(HWND main_hwnd) {
    /* splash_hide_vsync */
    if (main_hwnd) KillTimer(main_hwnd, TIMER_SPLASH_ANIM);
    if (g_v.splash_hwnd) ShowWindow(g_v.splash_hwnd, SW_HIDE);
    g_v.splash_state = 0;
    g_v.splash_revealed = 0;
    if (g_v.morph_state == 0 && !g_v.resize_anim_active) splash_set_hi_timer(0);
    vsync_pacer_update();
}

static RECT splash_scale_rect_center(RECT rc, float sc) {
    int rw = rc.right - rc.left;
    int rh = rc.bottom - rc.top;
    int cx = (rc.left + rc.right) / 2;
    int cy = (rc.top + rc.bottom) / 2;
    int cw = (int)lround((double)rw * sc);
    int ch = (int)lround((double)rh * sc);
    if (cw < 12) cw = 12;
    if (ch < 12) ch = 12;
    RECT out;
    out.left   = cx - cw / 2;
    out.top    = cy - ch / 2;
    out.right  = out.left + cw;
    out.bottom = out.top + ch;
    return out;
}

static void splash_begin_close(HWND main_hwnd) {
    if (!main_hwnd || !g_v.splash_hwnd || g_v.splash_state == 0) {
        splash_hide_now(main_hwnd);
        return;
    }
    if (g_v.splash_state == 5) return;
    g_v.splash_from_rc = g_v.splash_cur_rc;
    if (g_v.splash_from_rc.right <= g_v.splash_from_rc.left) {
        g_v.splash_from_rc = splash_calc_home_rect(main_hwnd);
    }
    g_v.splash_anim_s = splash_qpc_sec();
    g_v.splash_last_render_s = 0.0;
    g_v.splash_state = 5;
    splash_set_hi_timer(1);
    vsync_pacer_update();
}

static void splash_show_loading(HWND main_hwnd) {
    if (!main_hwnd || !g_v.splash_hwnd) return;
    splash_disable_dwm_transitions(main_hwnd);
    if (g_v.morph_state != 0) {
        KillTimer(main_hwnd, TIMER_MORPH_ANIM);
        g_v.morph_state = 0;
        g_v.fade_alpha = 1.0f;
    }
    if (g_v.splash_state != 0 && g_v.splash_state != 5) return;

    if (IsWindowVisible(main_hwnd) && g_v.pop_anim_state != 2) {
        if (g_v.is_fullscreen) toggle_fullscreen(main_hwnd);
        RECT from_rc;
        GetWindowRect(main_hwnd, &from_rc);
        g_v.splash_from_rc = from_rc;
        g_v.splash_cur_rc = from_rc;
        g_v.splash_to_rc = splash_calc_home_rect(main_hwnd);
        g_v.splash_start_s = splash_qpc_sec();
        g_v.splash_anim_s = g_v.splash_start_s;
        g_v.splash_last_render_s = 0.0;
        g_v.splash_state = 3; /* Encoger ventana actual hasta el cuadradito de carga */
        g_v.splash_revealed = 0;

        splash_set_hi_timer(1);
        splash_render_fast(from_rc, 8.0f, 1.0f, 0.0f, 1.12f, 1.0f, 0, 0.0);
        ShowWindow(g_v.splash_hwnd, SW_SHOWNOACTIVATE);
        SetWindowPos(g_v.splash_hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        ShowWindow(main_hwnd, SW_HIDE);
        safe_release(g_v.video_srv);
        safe_release(g_v.video_tex);
        g_v.tex_w = 0;
        g_v.tex_h = 0;
        vsync_pacer_update();
        return;
    }

    g_v.splash_from_rc = splash_calc_home_rect(main_hwnd);
    g_v.splash_start_s = splash_qpc_sec();
    g_v.splash_anim_s = g_v.splash_start_s;
    g_v.splash_last_render_s = 0.0;
    g_v.splash_state = 4; /* Abrir desde el punto central hacia el cuadradito de carga */
    g_v.splash_revealed = 0;

    splash_set_hi_timer(1);
    RECT pt_rc = splash_scale_rect_center(g_v.splash_from_rc, 0.08f);
    g_v.splash_cur_rc = pt_rc;
    splash_render_fast(pt_rc, 4.0f, 0.0f, 0.0f, 0.15f, 0.0f, 0, 0.0);
    ShowWindow(g_v.splash_hwnd, SW_SHOWNOACTIVATE);
    SetWindowPos(g_v.splash_hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    vsync_pacer_update();
}

static void splash_begin_expand(HWND main_hwnd) {
    splash_disable_dwm_transitions(main_hwnd);
    if (!main_hwnd || !g_v.splash_hwnd) {
        ShowWindow(main_hwnd, SW_SHOW);
        apply_topmost(main_hwnd);
        SetForegroundWindow(main_hwnd);
        return;
    }
    RECT to_rc;
    GetWindowRect(main_hwnd, &to_rc);
    int tw = to_rc.right - to_rc.left;
    int th = to_rc.bottom - to_rc.top;
    splash_ensure_dib(tw, th);

    if (g_v.splash_state == 2) {
        g_v.splash_to_rc = to_rc;
        return;
    }
    if (g_v.splash_state == 3 || g_v.splash_state == 4) {
        /* Video cargo rapido durante encogimiento o apertura: expandir desde la posicion actual */
        g_v.splash_from_rc = g_v.splash_cur_rc;
    } else if (g_v.splash_state == 0 || g_v.splash_state == 5) {
        g_v.splash_from_rc = splash_calc_home_rect(main_hwnd);
        g_v.splash_cur_rc = g_v.splash_from_rc;
        g_v.splash_start_s = splash_qpc_sec();
        splash_set_hi_timer(1);
        splash_render_fast(g_v.splash_from_rc, 54.0f, 1.0f, 1.0f, 1.0f, 0.0f, 1, 0.0);
        ShowWindow(g_v.splash_hwnd, SW_SHOWNOACTIVATE);
        SetWindowPos(g_v.splash_hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    }
    g_v.splash_to_rc = to_rc;
    g_v.splash_anim_s = splash_qpc_sec();
    g_v.splash_last_render_s = 0.0;
    g_v.splash_state = 2;
    g_v.splash_revealed = 0;
    vsync_pacer_update();
}

static void splash_on_timer(HWND main_hwnd) {
    if (!main_hwnd || !g_v.splash_hwnd || g_v.splash_state == 0) {
        splash_hide_now(main_hwnd);
        return;
    }
    double now = splash_qpc_sec();
    if (g_v.splash_last_render_s > 0.0 && (now - g_v.splash_last_render_s) < 0.0015) {
        return;
    }
    g_v.splash_last_render_s = now;

    if (g_v.splash_state == 4) {
        double dt = now - g_v.splash_anim_s;
        const double open_dur = 0.24;
        float t = (dt < open_dur) ? (float)(dt / open_dur) : 1.0f;
        float e = 1.0f - powf(1.0f - t, 4.0f);
        float sc = 0.08f + 0.92f * e;
        RECT cur = splash_scale_rect_center(g_v.splash_from_rc, sc);
        g_v.splash_cur_rc = cur;
        float rad = 54.0f * sc;
        float at = (t < 0.55f) ? (t / 0.55f) : 1.0f;
        float al = at * at * (3.0f - 2.0f * at);
        splash_render_fast(cur, rad, al, al, sc, 0.0f, (sc > 0.55f) ? 1 : 0, now - g_v.splash_start_s);
        if (dt >= open_dur) {
            g_v.splash_cur_rc = g_v.splash_from_rc;
            g_v.splash_state = 1;
        }
        return;
    }

    if (g_v.splash_state == 5) {
        double dt = now - g_v.splash_anim_s;
        const double close_dur = 0.16;
        float t = (dt < close_dur) ? (float)(dt / close_dur) : 1.0f;
        float e = t * t * t;
        float sc = 1.0f - 0.92f * e;
        RECT cur = splash_scale_rect_center(g_v.splash_from_rc, sc);
        g_v.splash_cur_rc = cur;
        float min_s = (float)((cur.right - cur.left < cur.bottom - cur.top) ? (cur.right - cur.left) : (cur.bottom - cur.top));
        float rad = 54.0f * sc;
        if (rad > min_s * 0.45f) rad = min_s * 0.45f;
        float al = 1.0f - (t * t * (3.0f - 2.0f * t));
        splash_render_fast(cur, rad, al, al, sc, 0.0f, 0, now - g_v.splash_start_s);
        if (dt >= close_dur) {
            splash_hide_now(main_hwnd);
        }
        return;
    }

    if (g_v.splash_state == 3) {
        double dt = now - g_v.splash_anim_s;
        const double shrink_dur = 0.34;
        float te = (dt < shrink_dur) ? (float)(dt / shrink_dur) : 1.0f;
        float e = 1.0f - powf(1.0f - te, 3.0f);

        RECT cur;
        cur.left   = (LONG)lround(g_v.splash_from_rc.left   + (g_v.splash_to_rc.left   - g_v.splash_from_rc.left)   * e);
        cur.top    = (LONG)lround(g_v.splash_from_rc.top    + (g_v.splash_to_rc.top    - g_v.splash_from_rc.top)    * e);
        cur.right  = (LONG)lround(g_v.splash_from_rc.right  + (g_v.splash_to_rc.right  - g_v.splash_from_rc.right)  * e);
        cur.bottom = (LONG)lround(g_v.splash_from_rc.bottom + (g_v.splash_to_rc.bottom - g_v.splash_from_rc.bottom) * e);
        g_v.splash_cur_rc = cur;

        float rad = 8.0f + (54.0f - 8.0f) * e;
        float bm_t = te / 0.65f;
        if (bm_t > 1.0f) bm_t = 1.0f;
        float black_mix = 1.0f - (bm_t * bm_t * (3.0f - 2.0f * bm_t));
        float glyph_a = (te > 0.32f) ? ((te - 0.32f) / 0.68f) : 0.0f;
        if (glyph_a > 1.0f) glyph_a = 1.0f;
        float glyph_sc = 1.12f - 0.12f * glyph_a;

        splash_render_fast(cur, rad, 1.0f, glyph_a, glyph_sc, black_mix, glyph_a > 0.25f ? 1 : 0, now - g_v.splash_start_s);
        if (dt >= shrink_dur) {
            g_v.splash_from_rc = g_v.splash_to_rc;
            g_v.splash_cur_rc = g_v.splash_to_rc;
            g_v.splash_state = 1;
        }
        return;
    }

    if (g_v.splash_state == 1) {
        double dt = now - g_v.splash_start_s;
        if (dt > 20.0) {
            splash_begin_close(main_hwnd);
            return;
        }
        g_v.splash_cur_rc = g_v.splash_from_rc;
        splash_render_fast(g_v.splash_from_rc, 54.0f, 1.0f, 1.0f, 1.0f, 0.0f, 1, dt);
    } else if (g_v.splash_state == 2) {
        double dt = now - g_v.splash_anim_s;
        const double exp_dur = 0.48;
        const double fade_start = 0.41;
        const double total_dur = 0.54;

        float te = (dt < exp_dur) ? (float)(dt / exp_dur) : 1.0f;
        float e = 1.0f - powf(1.0f - te, 3.0f);

        RECT cur;
        cur.left   = (LONG)lround(g_v.splash_from_rc.left   + (g_v.splash_to_rc.left   - g_v.splash_from_rc.left)   * e);
        cur.top    = (LONG)lround(g_v.splash_from_rc.top    + (g_v.splash_to_rc.top    - g_v.splash_from_rc.top)    * e);
        cur.right  = (LONG)lround(g_v.splash_from_rc.right  + (g_v.splash_to_rc.right  - g_v.splash_from_rc.right)  * e);
        cur.bottom = (LONG)lround(g_v.splash_from_rc.bottom + (g_v.splash_to_rc.bottom - g_v.splash_from_rc.bottom) * e);
        float rad = 54.0f + (8.0f - 54.0f) * e;

        /* En los primeros ~95ms (te <= 0.20): el glifo crece levemente (+16%) y desaparece a negro absoluto (#000000) */
        float ft = te / 0.20f;
        if (ft > 1.0f) ft = 1.0f;
        float black_mix = ft * ft * (3.0f - 2.0f * ft);
        float glyph_a = (ft < 1.0f) ? powf(1.0f - ft, 1.8f) : 0.0f;
        float glyph_sc = 1.0f + 0.16f * ft;

        if (dt >= fade_start && !g_v.splash_revealed) {
            g_v.splash_revealed = 1;
            ShowWindow(main_hwnd, SW_SHOW);
            apply_topmost(main_hwnd);
            SetForegroundWindow(main_hwnd);
            d3d_render();
            SetWindowPos(g_v.splash_hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        }

        float glob_a = 1.0f;
        if (dt >= fade_start) {
            float tf = (float)((dt - fade_start) / (total_dur - fade_start));
            if (tf > 1.0f) tf = 1.0f;
            glob_a = 1.0f - tf;
        }
        splash_render_fast(cur, rad, glob_a, glyph_a, glyph_sc, black_mix, 0, now - g_v.splash_start_s);

        if (dt >= total_dur) {
            splash_hide_now(main_hwnd);
        }
    }
}
static void splash_tick_if_active(HWND main_hwnd) {
    if (g_v.splash_state != 0) {
        splash_on_timer(main_hwnd);
    }
}

static LRESULT CALLBACK splash_wnd_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    if (msg == WM_NCHITTEST) return HTTRANSPARENT;
    return DefWindowProcW(hwnd, msg, wp, lp);
}
static int calc_content_window_rect(HWND hwnd, int content_w, int content_h, int is_music, RECT *out_rc) {
    if (!hwnd || !out_rc || content_w <= 0 || content_h <= 0) return 0;

    HMONITOR mon = NULL;
    if (has_saved_win_pos()) {
        POINT pt = { g_v.cfg.win_cx, g_v.cfg.win_cy };
        mon = MonitorFromPoint(pt, MONITOR_DEFAULTTONEAREST);
    } else {
        mon = MonitorFromWindow(hwnd, MONITOR_DEFAULTTOPRIMARY);
    }
    MONITORINFO mi;
    mi.cbSize = sizeof(mi);
    GetMonitorInfoW(mon, &mi);

    int work_w = mi.rcWork.right - mi.rcWork.left;
    int work_h = mi.rcWork.bottom - mi.rcWork.top;

    int target_cw, target_ch;
    if (is_music) {
        if (g_v.cfg.music_win_h >= 360) {
            target_ch = g_v.cfg.music_win_h;
            if (target_ch > work_h - 16) target_ch = work_h - 16;
            if (target_ch < 360) target_ch = 360;
        } else {
            target_ch = (int)(work_h * 0.72);
            if (target_ch < 540) target_ch = 540;
            if (target_ch > 780) target_ch = 780;
        }
        target_cw = (int)lround((double)target_ch * ((double)content_w / (double)content_h));
        if (target_cw > work_w - 16) {
            target_cw = work_w - 16;
            target_ch = (int)lround((double)target_cw * ((double)content_h / (double)content_w));
        }
    } else if (g_v.mode == MODE_URL_VIDEO && g_v.cfg.url_win_w >= 320) {
        target_cw = g_v.cfg.url_win_w;
        if (target_cw > work_w) target_cw = work_w;
        target_ch = (int)lround((double)target_cw * ((double)content_h / (double)content_w));
        if (target_ch > work_h) {
            target_ch = work_h;
            target_cw = (int)lround((double)target_ch * ((double)content_w / (double)content_h));
        }
        if (target_cw < 240) target_cw = 240;
        if (target_ch < 240) target_ch = 240;
    } else if (g_v.mode != MODE_URL_VIDEO && g_v.cfg.mirror_win_long >= 320) {
        int want_long = g_v.cfg.mirror_win_long;
        if (content_h >= content_w) {
            target_ch = want_long;
            if (target_ch > work_h) target_ch = work_h;
            target_cw = (int)lround((double)target_ch * ((double)content_w / (double)content_h));
            if (target_cw > work_w) {
                target_cw = work_w;
                target_ch = (int)lround((double)target_cw * ((double)content_h / (double)content_w));
            }
        } else {
            target_cw = want_long;
            if (target_cw > work_w) target_cw = work_w;
            target_ch = (int)lround((double)target_cw * ((double)content_h / (double)content_w));
            if (target_ch > work_h) {
                target_ch = work_h;
                target_cw = (int)lround((double)target_ch * ((double)content_w / (double)content_h));
            }
        }
        if (target_cw < 240) target_cw = 240;
        if (target_ch < 240) target_ch = 240;
    } else {
        int is_compact_vid = (g_v.mode == MODE_URL_VIDEO) ||
                             (content_w > content_h &&
                              ((content_w == 2560 && content_h == 1440) ||
                               (content_w == 1920 && content_h == 1080)));
        int max_w = (int)(work_w * (is_compact_vid ? 0.48 : 0.85));
        int max_h = (int)(work_h * (is_compact_vid ? 0.54 : 0.85));
        if (is_compact_vid) {
            if (max_w > 960) max_w = 960;
            if (max_h > 600) max_h = 600;
        }
        double scale = (double)max_h / (double)content_h;
        if ((double)content_w * scale > (double)max_w) {
            scale = (double)max_w / (double)content_w;
        }
        if (scale > 1.0) scale = 1.0;
        target_cw = (int)lround(content_w * scale);
        target_ch = (int)lround(content_h * scale);
        if (target_cw < 240) target_cw = 240;
        if (target_ch < 240) target_ch = 240;
    }

    int nc_w = 0, nc_h = 0;
    get_non_client_size(hwnd, &nc_w, &nc_h);
    int win_w = target_cw + nc_w;
    int win_h = target_ch + nc_h;
    int x = has_saved_win_pos() ? (g_v.cfg.win_cx - win_w / 2) : (mi.rcWork.left + (work_w - win_w) / 2);
    int y = has_saved_win_pos() ? (g_v.cfg.win_cy - win_h / 2) : (mi.rcWork.top + (work_h - win_h) / 2);
    if (x + win_w > mi.rcWork.right)  x = mi.rcWork.right  - win_w;
    if (y + win_h > mi.rcWork.bottom) y = mi.rcWork.bottom - win_h;
    if (x < mi.rcWork.left) x = mi.rcWork.left;
    if (y < mi.rcWork.top)  y = mi.rcWork.top;

    out_rc->left = x;
    out_rc->top = y;
    out_rc->right = x + win_w;
    out_rc->bottom = y + win_h;
    return 1;
}

static const UINT_PTR TIMER_RESIZE_ANIM = 99;

static void resize_anim_cancel(HWND hwnd) {
    /* resize_cancel_vsync */
    if (hwnd) KillTimer(hwnd, TIMER_RESIZE_ANIM);
    if (g_v.resize_anim_active) {
        g_v.resize_anim_active = 0;
        if (g_v.splash_state == 0 && g_v.morph_state == 0) splash_set_hi_timer(0);
    }
    vsync_pacer_update();
}

static void resize_anim_on_timer(HWND hwnd) {
    if (!hwnd || !g_v.resize_anim_active) {
        if (hwnd) KillTimer(hwnd, TIMER_RESIZE_ANIM);
        return;
    }
    if (g_v.is_fullscreen || IsZoomed(hwnd) || !IsWindowVisible(hwnd) ||
        g_v.morph_state != 0 || g_v.splash_state != 0) {
        resize_anim_cancel(hwnd);
        return;
    }
    double now = splash_qpc_sec();
    double dt = now - g_v.resize_anim_start_s;
    const double dur = 0.28;
    float t = (dt < dur) ? (float)(dt / dur) : 1.0f;
    float e = (t < 0.5f) ? (4.0f * t * t * t) : (1.0f - powf(-2.0f * t + 2.0f, 3.0f) * 0.5f);

    RECT cur;
    cur.left   = (LONG)lround(g_v.resize_from_rc.left   + (g_v.resize_to_rc.left   - g_v.resize_from_rc.left)   * e);
    cur.top    = (LONG)lround(g_v.resize_from_rc.top    + (g_v.resize_to_rc.top    - g_v.resize_from_rc.top)    * e);
    cur.right  = (LONG)lround(g_v.resize_from_rc.right  + (g_v.resize_to_rc.right  - g_v.resize_from_rc.right)  * e);
    cur.bottom = (LONG)lround(g_v.resize_from_rc.bottom + (g_v.resize_to_rc.bottom - g_v.resize_from_rc.bottom) * e);

    /* resize_anim_no_dbl_render */
    int prev_cw = g_v.client_w, prev_ch = g_v.client_h;
    SetWindowPos(hwnd, NULL, cur.left, cur.top, cur.right - cur.left, cur.bottom - cur.top, SWP_NOZORDER | SWP_NOACTIVATE);
    if (g_v.client_w == prev_cw && g_v.client_h == prev_ch) d3d_render();

    if (dt >= dur) {
        int end_cw = g_v.client_w, end_ch = g_v.client_h;
        SetWindowPos(hwnd, NULL, g_v.resize_to_rc.left, g_v.resize_to_rc.top,
                     g_v.resize_to_rc.right - g_v.resize_to_rc.left,
                     g_v.resize_to_rc.bottom - g_v.resize_to_rc.top,
                     SWP_NOZORDER | SWP_NOACTIVATE);
        resize_anim_cancel(hwnd);
        if (g_v.client_w == end_cw && g_v.client_h == end_ch) d3d_render();
    }
}

static void resize_window_to_content(HWND hwnd, int content_w, int content_h, int is_music) {
    if (content_w <= 0 || content_h <= 0 || g_v.is_fullscreen || IsZoomed(hwnd)) return;
    RECT rc;
    if (!calc_content_window_rect(hwnd, content_w, content_h, is_music, &rc)) return;

    if (IsWindowVisible(hwnd) && g_v.splash_state == 0 && g_v.morph_state == 0) {
        if (g_v.resize_anim_active &&
            labs(g_v.resize_to_rc.left   - rc.left)   <= 2 &&
            labs(g_v.resize_to_rc.top    - rc.top)    <= 2 &&
            labs(g_v.resize_to_rc.right  - rc.right)  <= 2 &&
            labs(g_v.resize_to_rc.bottom - rc.bottom) <= 2) {
            return;
        }
        RECT cur;
        if (GetWindowRect(hwnd, &cur)) {
            if (labs(cur.left   - rc.left)   <= 2 &&
                labs(cur.top    - rc.top)    <= 2 &&
                labs(cur.right  - rc.right)  <= 2 &&
                labs(cur.bottom - rc.bottom) <= 2) {
                resize_anim_cancel(hwnd);
                return;
            }
            g_v.resize_from_rc = cur;
            g_v.resize_to_rc = rc;
            g_v.resize_anim_start_s = splash_qpc_sec();
            g_v.resize_anim_active = 1;
            splash_set_hi_timer(1);
            vsync_pacer_update();
            return;
        }
    }

    resize_anim_cancel(hwnd);
    SetWindowPos(hwnd, NULL, rc.left, rc.top, rc.right - rc.left, rc.bottom - rc.top, SWP_NOZORDER | SWP_NOACTIVATE);
}

static void morph_cancel_now(HWND hwnd) {
    if (hwnd) KillTimer(hwnd, TIMER_MORPH_ANIM);
    if (g_v.morph_state != 0) {
        g_v.morph_state = 0;
        g_v.morph_to_music = 0;
        g_v.fade_alpha = 1.0f;
        if (g_v.splash_state == 0 && !g_v.resize_anim_active) splash_set_hi_timer(0);
    }
}

static void morph_on_timer(HWND hwnd) {
    if (!hwnd || g_v.morph_state == 0) {
        if (hwnd) KillTimer(hwnd, TIMER_MORPH_ANIM);
        return;
    }
    /* abort_morph_on_video */
    if (g_v.mode == MODE_VIDEO || g_v.mode == MODE_URL_VIDEO) {
        morph_cancel_now(hwnd);
        g_v.fade_alpha = 1.0f;
        return;
    }
    double now = splash_qpc_sec();
    double dt = now - g_v.morph_start_s;

    if (g_v.morph_state == 1) {
        /* Fase 1: fade a negro del video */
        const double fade_out_dur = 0.18;
        float t = (dt < fade_out_dur) ? (float)(dt / fade_out_dur) : 1.0f;
        g_v.fade_alpha = 1.0f - (t * t * (3.0f - 2.0f * t));
        d3d_render();
        if (dt >= fade_out_dur) {
            g_v.fade_alpha = 0.0f;
            d3d_render();
            if (g_v.is_fullscreen) toggle_fullscreen(hwnd);
            if (g_v.morph_to_music) {
                GetWindowRect(hwnd, &g_v.morph_from_rc);
                calc_content_window_rect(hwnd, MUSIC_UI_W, MUSIC_UI_H, 1, &g_v.morph_to_rc);
                g_v.morph_state = 2;
                g_v.morph_start_s = now;
            } else {
                g_v.morph_state = 4; /* Espera breve en negro: solo vuelve a Musica si retoma audio */
                g_v.morph_start_s = now;
            }
        }
    } else if (g_v.morph_state == 2) {
        /* Fase 2: redimensionar suavemente en negro al tamano de Musica */
        const double res_dur = 0.30;
        float t = (dt < res_dur) ? (float)(dt / res_dur) : 1.0f;
        float e = (t < 0.5f) ? (4.0f * t * t * t) : (1.0f - powf(-2.0f * t + 2.0f, 3.0f) * 0.5f);
        RECT cur;
        cur.left   = (LONG)lround(g_v.morph_from_rc.left   + (g_v.morph_to_rc.left   - g_v.morph_from_rc.left)   * e);
        cur.top    = (LONG)lround(g_v.morph_from_rc.top    + (g_v.morph_to_rc.top    - g_v.morph_from_rc.top)    * e);
        cur.right  = (LONG)lround(g_v.morph_from_rc.right  + (g_v.morph_to_rc.right  - g_v.morph_from_rc.right)  * e);
        cur.bottom = (LONG)lround(g_v.morph_from_rc.bottom + (g_v.morph_to_rc.bottom - g_v.morph_from_rc.bottom) * e);
        g_v.fade_alpha = 0.0f;
        SetWindowPos(hwnd, NULL, cur.left, cur.top, cur.right - cur.left, cur.bottom - cur.top, SWP_NOZORDER | SWP_NOACTIVATE);
        if (dt >= res_dur) {
            SetWindowPos(hwnd, NULL, g_v.morph_to_rc.left, g_v.morph_to_rc.top,
                         g_v.morph_to_rc.right - g_v.morph_to_rc.left,
                         g_v.morph_to_rc.bottom - g_v.morph_to_rc.top,
                         SWP_NOZORDER | SWP_NOACTIVATE);
            InterlockedExchange(&g_v.mode, MODE_MUSIC);
            g_v.music_shown_this_session = 1;
            music_ui_set_playing_state(audio_is_playing_recent(), 0);
            refresh_music_frame_locked();
            g_v.morph_state = 3;
            g_v.morph_start_s = now;
            update_music_timer(hwnd);
        }
    } else if (g_v.morph_state == 3) {
        /* Fase 3: fade in de la vista de Musica */
        const double fade_in_dur = 0.22;
        float t = (dt < fade_in_dur) ? (float)(dt / fade_in_dur) : 1.0f;
        g_v.fade_alpha = t * t * (3.0f - 2.0f * t);
        refresh_music_frame_locked();
        d3d_render();
        if (dt >= fade_in_dur) {
            g_v.fade_alpha = 1.0f;
            g_v.morph_state = 0;
            g_v.morph_to_music = 0;
            KillTimer(hwnd, TIMER_MORPH_ANIM);
            if (g_v.splash_state == 0 && !g_v.resize_anim_active) splash_set_hi_timer(0);
            d3d_render();
        }
    } else if (g_v.morph_state == 4) {
        /* Espera breve en negro antes de ocultar si no vuelve a sonar musica */
        g_v.fade_alpha = 0.0f;
        if (g_v.morph_to_music) {
            GetWindowRect(hwnd, &g_v.morph_from_rc);
            calc_content_window_rect(hwnd, MUSIC_UI_W, MUSIC_UI_H, 1, &g_v.morph_to_rc);
            g_v.morph_state = 2;
            g_v.morph_start_s = now;
            return;
        }
        if (dt >= 0.65) {
            morph_cancel_now(hwnd);
            g_v.fade_alpha = 0.0f;
            g_v.music_shown_this_session = 0;
            g_v.music_show_deadline_ms = 0;
            win_pop_begin_close(hwnd, 1);
        }
    }
}

static void enforce_aspect_ratio_on_sizing(HWND hwnd, WPARAM edge, RECT *r) {
    if (!g_v.cfg.lock_aspect || g_v.is_fullscreen || g_v.tex_w <= 0 || g_v.tex_h <= 0) return;

    double ar = (double)g_v.tex_w / (double)g_v.tex_h;
    int nc_w = 0, nc_h = 0;
    get_non_client_size(hwnd, &nc_w, &nc_h);

    int cw = (r->right - r->left) - nc_w;
    int ch = (r->bottom - r->top) - nc_h;
    int min_side = 240;

    if (edge == WMSZ_LEFT || edge == WMSZ_RIGHT) {
        if (cw < min_side) cw = min_side;
        int new_ch = (int)lround((double)cw / ar);
        if (new_ch < min_side) {
            new_ch = min_side;
            cw = (int)lround((double)new_ch * ar);
        }
        if (edge == WMSZ_LEFT) r->left = r->right - (cw + nc_w);
        else r->right = r->left + (cw + nc_w);
        r->bottom = r->top + (new_ch + nc_h);
    } else if (edge == WMSZ_TOP || edge == WMSZ_BOTTOM) {
        if (ch < min_side) ch = min_side;
        int new_cw = (int)lround((double)ch * ar);
        if (new_cw < min_side) {
            new_cw = min_side;
            ch = (int)lround((double)new_cw / ar);
        }
        if (edge == WMSZ_TOP) r->top = r->bottom - (ch + nc_h);
        else r->bottom = r->top + (ch + nc_h);
        r->right = r->left + (new_cw + nc_w);
    } else {
        if (cw < min_side) cw = min_side;
        int new_ch = (int)lround((double)cw / ar);
        if (new_ch < min_side) {
            new_ch = min_side;
            cw = (int)lround((double)new_ch * ar);
        }
        if (edge == WMSZ_TOPLEFT || edge == WMSZ_BOTTOMLEFT) {
            r->left = r->right - (cw + nc_w);
        } else {
            r->right = r->left + (cw + nc_w);
        }
        if (edge == WMSZ_TOPLEFT || edge == WMSZ_TOPRIGHT) {
            r->top = r->bottom - (new_ch + nc_h);
        } else {
            r->bottom = r->top + (new_ch + nc_h);
        }
    }
}

static void apply_topmost(HWND hwnd) {
    if (!hwnd) return;
    HWND insert = g_v.cfg.always_on_top ? HWND_TOPMOST : HWND_NOTOPMOST;
    SetWindowPos(hwnd, insert, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
}

static void toggle_fullscreen(HWND hwnd) {
    if (!g_v.is_fullscreen) {
        g_v.saved_placement.length = sizeof(WINDOWPLACEMENT);
        GetWindowPlacement(hwnd, &g_v.saved_placement);
        g_v.saved_style = (DWORD)GetWindowLongPtrW(hwnd, GWL_STYLE);

        HMONITOR mon = MonitorFromWindow(hwnd, MONITOR_DEFAULTTOPRIMARY);
        MONITORINFO mi;
        mi.cbSize = sizeof(mi);
        GetMonitorInfoW(mon, &mi);

        /* fs_clean_hud_state */
        resize_anim_cancel(hwnd);
        g_v.is_fullscreen = 1;
        g_v.win_ctrl_hover = 0;
        g_v.win_ctrl_alpha = 0.0f;
        g_v.ctrl_dirty = 1;
        g_v.last_url_mx = -99999;
        g_v.last_url_my = -99999;
        g_v.hud_force_redraw = 1;
        if (g_v.mode == MODE_URL_VIDEO) url_player_hud_on_mouse_leave();
        SetWindowLongPtrW(hwnd, GWL_STYLE, g_v.saved_style & ~(WS_OVERLAPPEDWINDOW));
        SetWindowPos(
            hwnd, HWND_TOP,
            mi.rcMonitor.left, mi.rcMonitor.top,
            mi.rcMonitor.right - mi.rcMonitor.left,
            mi.rcMonitor.bottom - mi.rcMonitor.top,
            SWP_NOOWNERZORDER | SWP_FRAMECHANGED
        );
        SetForegroundWindow(hwnd);
        vsync_pacer_update();
    } else {
        resize_anim_cancel(hwnd);
        g_v.is_fullscreen = 0;
        g_v.win_ctrl_hover = 0;
        g_v.ctrl_dirty = 1;
        g_v.last_url_mx = -99999;
        g_v.last_url_my = -99999;
        g_v.hud_force_redraw = 1;
        if (g_v.mode == MODE_URL_VIDEO) url_player_hud_on_mouse_leave();
        SetWindowLongPtrW(hwnd, GWL_STYLE, g_v.saved_style);
        SetWindowPlacement(hwnd, &g_v.saved_placement);
        SetWindowPos(hwnd, g_v.cfg.always_on_top ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
        vsync_pacer_update();
    }
}

static void refresh_music_frame_locked(void) {
    if (g_v.mode != MODE_MUSIC) return;
    EnterCriticalSection(&g_v.frame_lock);
    if (g_v.bgra_w != MUSIC_UI_W || g_v.bgra_h != MUSIC_UI_H || !g_v.bgra_buf) {
        free(g_v.bgra_buf);
        g_v.bgra_w = MUSIC_UI_W;
        g_v.bgra_h = MUSIC_UI_H;
        g_v.bgra_stride = MUSIC_UI_W * 4;
        g_v.bgra_buf = (uint8_t *)malloc((size_t)g_v.bgra_stride * (size_t)MUSIC_UI_H);
    }
    if (g_v.bgra_buf) {
        if (music_ui_render_bgra(g_v.bgra_buf, MUSIC_UI_W, MUSIC_UI_H) == 0) {
            g_v.frame_dirty = 1;
        }
    }
    LeaveCriticalSection(&g_v.frame_lock);
}

static void update_power_awake_state(HWND hwnd) {
    int want = 0;
    if (hwnd && IsWindowVisible(hwnd) && g_v.pop_anim_state != 2) {
        if (g_v.mode == MODE_VIDEO) {
            want = 2;
        } else if (g_v.mode == MODE_URL_VIDEO) {
            want = url_player_is_paused() ? 0 : 2;
        } else if (g_v.mode == MODE_MUSIC) {
            want = audio_is_playing_recent() ? 1 : 0;
        }
    }
    if (want != g_v.power_awake_mode) {
        EXECUTION_STATE es = ES_CONTINUOUS;
        if (want == 2) es |= ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED;
        else if (want == 1) es |= ES_SYSTEM_REQUIRED;
        SetThreadExecutionState(es);
        g_v.power_awake_mode = want;
    }
    if (!hwnd || g_v.pop_anim_state == 2) {
        smtc_sync_ui(SMTC_MODE_OFF, 0);
    } else if (g_v.mode == MODE_MUSIC && g_v.morph_state == 0) {
        ULONGLONG now_ms = GetTickCount64();
        int playing = audio_is_playing_recent();
        if (g_v.smtc_music_play_override >= 0) {
            if (now_ms < g_v.smtc_override_until_ms) playing = g_v.smtc_music_play_override;
            else g_v.smtc_music_play_override = -1;
        }
        smtc_sync_ui(SMTC_MODE_MUSIC, playing);
    } else if (g_v.mode == MODE_URL_VIDEO && g_v.morph_state == 0) {
        smtc_sync_ui(SMTC_MODE_VIDEO, url_player_is_paused() ? 0 : 1);
    } else {
        smtc_sync_ui(SMTC_MODE_OFF, 0);
    }
}

static void sync_smtc_state(void) {
    update_power_awake_state(g_v.hwnd);
}

static void handle_smtc_command(HWND hwnd, int cmd) {
    if (!hwnd || cmd == 0) return;
    if (g_v.mode == MODE_MUSIC) {
        if (cmd == SMTC_CMD_PLAY || cmd == SMTC_CMD_PAUSE || cmd == SMTC_CMD_TOGGLE) {
            int cur_playing = (g_v.smtc_music_play_override >= 0 && GetTickCount64() < g_v.smtc_override_until_ms)
                              ? g_v.smtc_music_play_override : audio_is_playing_recent();
            int next_playing = (cmd == SMTC_CMD_PLAY) ? 1 : ((cmd == SMTC_CMD_PAUSE) ? 0 : !cur_playing);
            g_v.smtc_music_play_override = next_playing;
            g_v.smtc_override_until_ms = GetTickCount64() + 1000;
            music_ui_toggle_play_optimistic();
            refresh_music_frame_locked();
            d3d_render();
            update_music_timer(hwnd);
            dacp_send_command_async("playpause");
            sync_smtc_state();
        } else if (cmd == SMTC_CMD_NEXT) {
            music_ui_trigger_skip_anim(1);
            refresh_music_frame_locked();
            d3d_render();
            update_music_timer(hwnd);
            dacp_send_command_async("nextitem");
        } else if (cmd == SMTC_CMD_PREV) {
            music_ui_trigger_skip_anim(-1);
            refresh_music_frame_locked();
            d3d_render();
            update_music_timer(hwnd);
            dacp_send_command_async("previtem");
        } else if (cmd == SMTC_CMD_STOP) {
            PostMessageW(hwnd, WM_CLOSE, 0, 0);
        }
    } else if (g_v.mode == MODE_URL_VIDEO) {
        if (cmd == SMTC_CMD_PLAY) {
            if (url_player_is_paused()) url_player_toggle_pause();
            g_v.hud_force_redraw = 1;
            d3d_render();
            ensure_url_hud_timer(hwnd);
        } else if (cmd == SMTC_CMD_PAUSE) {
            if (!url_player_is_paused()) url_player_toggle_pause();
            g_v.hud_force_redraw = 1;
            d3d_render();
            ensure_url_hud_timer(hwnd);
        } else if (cmd == SMTC_CMD_TOGGLE) {
            url_player_toggle_pause();
            g_v.hud_force_redraw = 1;
            d3d_render();
            ensure_url_hud_timer(hwnd);
        } else if (cmd == SMTC_CMD_NEXT) {
            url_player_seek_relative(10.0);
            g_v.hud_force_redraw = 1;
            d3d_render();
            ensure_url_hud_timer(hwnd);
        } else if (cmd == SMTC_CMD_PREV) {
            url_player_seek_relative(-10.0);
            g_v.hud_force_redraw = 1;
            d3d_render();
            ensure_url_hud_timer(hwnd);
        } else if (cmd == SMTC_CMD_STOP) {
            PostMessageW(hwnd, WM_CLOSE, 0, 0);
        }
        sync_smtc_state();
    }
}

static int copy_clean_frame_to_clipboard(HWND hwnd) {
    int w = 0, h = 0;
    HGLOBAL hMem = NULL;

    EnterCriticalSection(&g_v.frame_lock);
    if (g_v.frame_is_yuv && g_v.mode != MODE_MUSIC && g_v.yuv_y_buf && g_v.yuv_u_buf && g_v.yuv_v_buf && g_v.yuv_w > 0 && g_v.yuv_h > 0) {
        /* yuv_to_dib_ondemand */
        w = g_v.yuv_w;
        h = g_v.yuv_h;
        int cw = w / 2;
        size_t img_bytes = (size_t)w * (size_t)h * 4;
        hMem = GlobalAlloc(GMEM_MOVEABLE, sizeof(BITMAPINFOHEADER) + img_bytes);
        if (hMem) {
            uint8_t *ptr = (uint8_t *)GlobalLock(hMem);
            if (ptr) {
                BITMAPINFOHEADER *bih = (BITMAPINFOHEADER *)ptr;
                memset(bih, 0, sizeof(*bih));
                bih->biSize = sizeof(*bih);
                bih->biWidth = w;
                bih->biHeight = h;
                bih->biPlanes = 1;
                bih->biBitCount = 32;
                bih->biCompression = BI_RGB;
                bih->biSizeImage = (DWORD)img_bytes;

                uint8_t *dst = ptr + sizeof(BITMAPINFOHEADER);
                int full_r = g_v.yuv_full_range;
                int is_601 = g_v.yuv_is_601;
                auto clp = [](float f) -> uint8_t {
                    int v = (int)lroundf(f * 255.0f);
                    return (uint8_t)(v < 0 ? 0 : (v > 255 ? 255 : v));
                };
                for (int y = 0; y < h; y++) {
                    int sy = h - 1 - y;
                    const uint8_t *yrow = g_v.yuv_y_buf + (size_t)sy * (size_t)w;
                    const uint8_t *urow = g_v.yuv_u_buf + (size_t)(sy / 2) * (size_t)cw;
                    const uint8_t *vrow = g_v.yuv_v_buf + (size_t)(sy / 2) * (size_t)cw;
                    uint8_t *drow = dst + (size_t)y * (size_t)w * 4;
                    for (int x = 0; x < w; x++) {
                        float Y = (float)yrow[x] / 255.0f;
                        float U = (float)urow[x >> 1] / 255.0f - 0.5f;
                        float V = (float)vrow[x >> 1] / 255.0f - 0.5f;
                        if (!full_r) {
                            Y = (Y - 16.0f / 255.0f) * (255.0f / 219.0f);
                            U *= (255.0f / 224.0f);
                            V *= (255.0f / 224.0f);
                        }
                        float R, G, B;
                        if (is_601) {
                            R = Y + 1.4020f * V;
                            G = Y - 0.3441f * U - 0.7141f * V;
                            B = Y + 1.7720f * U;
                        } else {
                            R = Y + 1.5748f * V;
                            G = Y - 0.1873f * U - 0.4681f * V;
                            B = Y + 1.8556f * U;
                        }
                        drow[x * 4 + 0] = clp(B);
                        drow[x * 4 + 1] = clp(G);
                        drow[x * 4 + 2] = clp(R);
                        drow[x * 4 + 3] = 255;
                    }
                }
                GlobalUnlock(hMem);
            } else {
                GlobalFree(hMem);
                hMem = NULL;
            }
        }
    } else if (g_v.bgra_buf && g_v.bgra_w > 0 && g_v.bgra_h > 0) {
        w = g_v.bgra_w;
        h = g_v.bgra_h;
        size_t img_bytes = (size_t)w * (size_t)h * 4;
        hMem = GlobalAlloc(GMEM_MOVEABLE, sizeof(BITMAPINFOHEADER) + img_bytes);
        if (hMem) {
            uint8_t *ptr = (uint8_t *)GlobalLock(hMem);
            if (ptr) {
                BITMAPINFOHEADER *bih = (BITMAPINFOHEADER *)ptr;
                memset(bih, 0, sizeof(*bih));
                bih->biSize = sizeof(*bih);
                bih->biWidth = w;
                bih->biHeight = h; /* bottom-up: maxima compatibilidad en Windows */
                bih->biPlanes = 1;
                bih->biBitCount = 32;
                bih->biCompression = BI_RGB;
                bih->biSizeImage = (DWORD)img_bytes;

                uint8_t *dst = ptr + sizeof(BITMAPINFOHEADER);
                int row_b = w * 4;
                for (int y = 0; y < h; y++) {
                    const uint8_t *srow = g_v.bgra_buf + (size_t)(h - 1 - y) * (size_t)g_v.bgra_stride;
                    uint8_t *drow = dst + (size_t)y * (size_t)row_b;
                    memcpy(drow, srow, (size_t)row_b);
                    for (int x = 3; x < row_b; x += 4) drow[x] = 255;
                }
                GlobalUnlock(hMem);
            } else {
                GlobalFree(hMem);
                hMem = NULL;
            }
        }
    }
    LeaveCriticalSection(&g_v.frame_lock);

    if (!hMem) return 0;
    if (!OpenClipboard(hwnd)) {
        GlobalFree(hMem);
        return 0;
    }
    EmptyClipboard();
    if (!SetClipboardData(CF_DIB, hMem)) {
        CloseClipboard();
        GlobalFree(hMem);
        return 0;
    }
    CloseClipboard();
    printf("[VIDEO] Captura limpia copiada al portapapeles (%dx%d)\n", w, h);
    fflush(stdout);
    return 1;
}

static void win_pop_finish_close_now(HWND hwnd) {
    int do_cleanup = g_v.pop_hide_cleanup;
    g_v.pop_anim_state = 0;
    g_v.pop_scale = 1.0f;
    g_v.pop_alpha = 1.0f;
    g_v.pop_from_scale = 1.0f;
    g_v.pop_hide_cleanup = 0;
    g_v.fade_alpha = 1.0f;
    if (hwnd) {
        if (g_v.is_fullscreen) toggle_fullscreen(hwnd);
        ShowWindow(hwnd, SW_HIDE);
    }
    if (do_cleanup) {
        safe_release(g_v.video_srv);
        safe_release(g_v.video_tex);
        g_v.tex_w = 0;
        g_v.tex_h = 0;
    }
    if (g_v.splash_state == 0 && g_v.morph_state == 0 && !g_v.resize_anim_active) {
        splash_set_hi_timer(0);
    }
    update_power_awake_state(hwnd);
    vsync_pacer_update();
}

static void win_pop_begin_open(HWND hwnd) {
    if (!hwnd) return;
    splash_disable_dwm_transitions(hwnd);
    g_v.pop_anim_state = 1;
    g_v.pop_hide_cleanup = 0;
    g_v.pop_start_s = splash_qpc_sec();
    g_v.pop_from_scale = 0.03f;
    g_v.pop_scale = 0.03f;
    g_v.pop_alpha = 0.0f;
    g_v.win_ctrl_alpha = 0.0f;
    g_v.win_ctrl_hover = 0;
    splash_set_hi_timer(1);
    vsync_pacer_update();
}

static void win_pop_begin_close(HWND hwnd, int do_cleanup) {
    if (!hwnd || !IsWindowVisible(hwnd)) {
        g_v.pop_hide_cleanup = do_cleanup;
        win_pop_finish_close_now(hwnd);
        return;
    }
    if (g_v.pop_anim_state == 2) {
        if (do_cleanup) g_v.pop_hide_cleanup = 1;
        return;
    }
    splash_disable_dwm_transitions(hwnd);
    g_v.pop_from_scale = (g_v.pop_anim_state == 1 && g_v.pop_scale > 0.05f) ? g_v.pop_scale : 1.0f;
    g_v.pop_scale = g_v.pop_from_scale;
    g_v.pop_alpha = (g_v.pop_anim_state == 1) ? g_v.pop_alpha : 1.0f;
    g_v.pop_anim_state = 2;
    g_v.pop_hide_cleanup = do_cleanup ? 1 : 0;
    g_v.pop_start_s = splash_qpc_sec();
    g_v.win_ctrl_alpha = 0.0f;
    g_v.win_ctrl_hover = 0;
    splash_set_hi_timer(1);
    vsync_pacer_update();
}

static int win_pop_on_vsync(HWND hwnd, double now) {
    if (g_v.pop_anim_state == 1) {
        double dt = now - g_v.pop_start_s;
        const double open_dur = 0.24;
        float t = (dt < open_dur) ? (float)(dt / open_dur) : 1.0f;
        if (t < 0.0f) t = 0.0f;
        float e = 1.0f - powf(1.0f - t, 4.0f);
        g_v.pop_scale = 0.03f + 0.97f * e;
        float at = (t < 0.55f) ? (t / 0.55f) : 1.0f;
        g_v.pop_alpha = at * at * (3.0f - 2.0f * at);
        if (dt >= open_dur) {
            g_v.pop_anim_state = 0;
            g_v.pop_scale = 1.0f;
            g_v.pop_alpha = 1.0f;
        }
        return 1;
    } else if (g_v.pop_anim_state == 2) {
        double dt = now - g_v.pop_start_s;
        const double close_dur = 0.18;
        float t = (dt < close_dur) ? (float)(dt / close_dur) : 1.0f;
        if (t < 0.0f) t = 0.0f;
        float e = t * t * t;
        float from_s = (g_v.pop_from_scale > 0.05f) ? g_v.pop_from_scale : 1.0f;
        g_v.pop_scale = from_s + (0.03f - from_s) * e;
        float at = (t > 0.12f) ? ((t - 0.12f) / 0.88f) : 0.0f;
        g_v.pop_alpha = 1.0f - (at * at * (3.0f - 2.0f * at));
        if (dt >= close_dur) {
            win_pop_finish_close_now(hwnd);
            return 0;
        }
        return 1;
    }
    return 0;
}

static float calc_target_corner_radius(float vp_w, float vp_h) {
    if (!g_v.dcomp_dev || g_v.is_fullscreen || (g_v.hwnd && IsZoomed(g_v.hwnd))) return 0.0f;
    if (g_v.mode == MODE_URL_VIDEO) return 0.0f;
    float s = (vp_w < vp_h) ? vp_w : vp_h;
    if (s <= 1.0f) return 0.0f;
    if (g_v.mode == MODE_MUSIC || (g_v.morph_state == 2 && g_v.morph_to_music) || g_v.morph_state == 3) {
        float r = s * 0.055f;
        if (r < 18.0f) r = 18.0f;
        if (r > 26.0f) r = 26.0f;
        return r;
    }
    if (g_v.mode == MODE_VIDEO) {
        double tw = (g_v.tex_w > 0) ? (double)g_v.tex_w : (double)vp_w;
        double th = (g_v.tex_h > 0) ? (double)g_v.tex_h : (double)vp_h;
        double ar = (tw > th) ? (tw / th) : (th / tw);
        if (ar >= 1.90) {
            return s * 0.140f; /* Curvatura continua iPhone (55pt / 393pt) */
        }
        float r = s * 0.032f;
        if (r < 12.0f) r = 12.0f;
        if (r > 22.0f) r = 22.0f;
        return r;
    }
    return 0.0f;
}

static int win_ctrl_enabled_for_mode(void) {
    return (g_v.mode == MODE_VIDEO || g_v.mode == MODE_MUSIC) && g_v.morph_state == 0 && g_v.pop_anim_state == 0;
}

static void win_ctrl_get_rect(int *ox, int *oy, int *ow, int *oh) {
    const int pw = 136, ph = 34;
    float vx = (g_v.vp_w > 20.0f) ? g_v.vp_x : 0.0f;
    float vy = (g_v.vp_h > 20.0f) ? g_v.vp_y : 0.0f;
    float vw = (g_v.vp_w > 20.0f) ? g_v.vp_w : (float)(g_v.client_w > 0 ? g_v.client_w : 360);
    int margin = (int)lround(g_v.corner_r_cur * 0.30f);
    if (margin < 12) margin = 12;
    if (margin > 24) margin = 24;
    int px = (int)lround(vx + vw) - pw - margin;
    int py = (int)lround(vy) + margin;
    if (px < 8) px = 8;
    if (py < 8) py = 8;
    if (ox) *ox = px;
    if (oy) *oy = py;
    if (ow) *ow = pw;
    if (oh) *oh = ph;
}

static int win_ctrl_hit_test(int mx, int my) {
    if (!win_ctrl_enabled_for_mode()) return 0;
    int px, py, pw, ph;
    win_ctrl_get_rect(&px, &py, &pw, &ph);
    if (mx < px || mx >= px + pw || my < py || my >= py + ph) return 0;
    int lx = mx - px;
    int ly = my - py;
    if (ly < 2 || ly > ph - 2) return 0;
    if (lx >= 4   && lx < 36)  return 4; /* Siempre visible (Pin) */
    if (lx >= 36  && lx < 68)  return 1; /* Minimizar */
    if (lx >= 68  && lx < 100) return 2; /* Pantalla completa / restaurar */
    if (lx >= 100 && lx <= 132) return 3; /* Cerrar */
    return 0;
}

static int win_ctrl_in_proximity(int mx, int my) {
    if (!win_ctrl_enabled_for_mode()) return 0;
    int px, py, pw, ph;
    win_ctrl_get_rect(&px, &py, &pw, &ph);
    int x0 = px - 36;
    int y0 = 0;
    int x1 = (g_v.client_w > 0) ? g_v.client_w : (px + pw + 24);
    int y1 = py + ph + 28;
    return (mx >= x0 && mx <= x1 && my >= y0 && my <= y1) ? 1 : 0;
}

static int win_ctrl_want_visible(double now) {
    if (!win_ctrl_enabled_for_mode() || !g_v.tracking_mouse) return 0;
    if (g_v.mode == MODE_MUSIC) {
        return (g_v.win_ctrl_hover != 0 || g_v.win_ctrl_near_corner) ? 1 : 0;
    }
    return (g_v.win_ctrl_hover != 0 || (now - g_v.win_ctrl_last_move_s) < 1.6) ? 1 : 0;
}

static void win_ctrl_render_bgra(uint8_t *dst, int w, int h, int hover_btn, int is_fs, int is_top) {
    memset(dst, 0, (size_t)w * (size_t)h * 4);
    Gdiplus::Bitmap bmp(w, h, w * 4, PixelFormat32bppPARGB, dst);
    Gdiplus::Graphics g(&bmp);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);

    /* Capsula oscura translucida estilo macOS/HUD */
    float r = (float)(h - 2) * 0.5f;
    Gdiplus::GraphicsPath pill;
    pill.AddArc(1.0f, 1.0f, r * 2.0f, r * 2.0f, 90.0f, 180.0f);
    pill.AddArc((float)w - 1.0f - r * 2.0f, 1.0f, r * 2.0f, r * 2.0f, 270.0f, 180.0f);
    pill.CloseFigure();

    Gdiplus::SolidBrush bg(Gdiplus::Color(196, 20, 20, 24));
    g.FillPath(&bg, &pill);
    Gdiplus::Pen rim_pen(Gdiplus::Color(52, 255, 255, 255), 1.0f);
    g.DrawPath(&rim_pen, &pill);

    const float cx[4] = { 20.0f, 52.0f, 84.0f, 116.0f };
    const int btn_id[4] = { 4, 1, 2, 3 };
    const float cy = 17.0f;
    const float br = 12.5f;

    /* Fondo sutil cuando Siempre visible esta activo */
    if (is_top && hover_btn != 4) {
        Gdiplus::SolidBrush act_b(Gdiplus::Color(36, 255, 255, 255));
        g.FillEllipse(&act_b, cx[0] - br, cy - br, br * 2.0f, br * 2.0f);
    }

    for (int i = 0; i < 4; i++) {
        if (hover_btn == btn_id[i]) {
            Gdiplus::Color hc = (btn_id[i] == 3)
                ? Gdiplus::Color(225, 232, 62, 62)
                : Gdiplus::Color((btn_id[i] == 4 && is_top) ? 74 : 52, 255, 255, 255);
            Gdiplus::SolidBrush hb(hc);
            g.FillEllipse(&hb, cx[i] - br, cy - br, br * 2.0f, br * 2.0f);
        }
    }

    /* 4: Siempre visible (icono PiP/anclado consistente con Video URL) */
    {
        BYTE pa = (BYTE)(is_top ? 248 : 168);
        Gdiplus::Pen p_out(Gdiplus::Color(pa, 255, 255, 255), 1.35f);
        g.DrawRectangle(&p_out, cx[0] - 6.0f, cy - 4.4f, 12.0f, 8.8f);
        Gdiplus::SolidBrush b_in(Gdiplus::Color(pa, 255, 255, 255));
        g.FillRectangle(&b_in, cx[0] - 0.5f, cy - 0.2f, 6.2f, 4.4f);
    }

    Gdiplus::Pen ipen(Gdiplus::Color(235, 255, 255, 255), 1.55f);
    ipen.SetStartCap(Gdiplus::LineCapRound);
    ipen.SetEndCap(Gdiplus::LineCapRound);

    /* 1: Minimizar (-) */
    g.DrawLine(&ipen, cx[1] - 4.8f, cy, cx[1] + 4.8f, cy);

    /* 2: Pantalla completa / ventana */
    if (!is_fs) {
        g.DrawRectangle(&ipen, cx[2] - 4.3f, cy - 4.3f, 8.6f, 8.6f);
    } else {
        g.DrawRectangle(&ipen, cx[2] - 4.8f, cy - 2.6f, 6.8f, 6.8f);
        g.DrawLine(&ipen, cx[2] - 2.0f, cy - 4.8f, cx[2] + 4.8f, cy - 4.8f);
        g.DrawLine(&ipen, cx[2] + 4.8f, cy - 4.8f, cx[2] + 4.8f, cy + 2.0f);
    }

    /* 3: Cerrar (X) */
    g.DrawLine(&ipen, cx[3] - 4.2f, cy - 4.2f, cx[3] + 4.2f, cy + 4.2f);
    g.DrawLine(&ipen, cx[3] + 4.2f, cy - 4.2f, cx[3] - 4.2f, cy + 4.2f);
}

static int vsync_pacer_needs_run(void) {
    if (!g_v.hwnd) return 0;
    if (g_v.splash_state != 0 || g_v.morph_state != 0 || g_v.resize_anim_active != 0 || g_v.pop_anim_state != 0) return 1;
    if (!IsWindowVisible(g_v.hwnd)) return 0;
    if (g_v.mode == MODE_URL_VIDEO && url_player_hud_needs_tick()) return 1;
    if (g_v.mode == MODE_MUSIC && (music_ui_play_anim_active() || music_ui_recommended_tick_ms() <= 30)) return 1;
    if (win_ctrl_enabled_for_mode()) {
        double now = splash_qpc_sec();
        int want_show = win_ctrl_want_visible(now);
        float tgt = want_show ? 1.0f : 0.0f;
        if (fabsf(g_v.win_ctrl_alpha - tgt) > 0.004f) return 1;
        if (g_v.mode == MODE_VIDEO && want_show && g_v.win_ctrl_hover == 0) return 1;
    }
    float target_r = calc_target_corner_radius(
        g_v.vp_w > 1.0f ? g_v.vp_w : (float)g_v.client_w,
        g_v.vp_h > 1.0f ? g_v.vp_h : (float)g_v.client_h
    );
    if (fabsf(g_v.corner_r_cur - target_r) > 0.25f) return 1;
    return 0;
}

static void vsync_pacer_update(void) {
    int need = vsync_pacer_needs_run();
    InterlockedExchange(&g_v.vsync_active, need ? 1 : 0);
    if (g_v.vsync_wake_ev) {
        if (need) SetEvent(g_v.vsync_wake_ev);
        else ResetEvent(g_v.vsync_wake_ev);
    }
}

static DWORD WINAPI vsync_pacer_thread(LPVOID arg) {
    (void)arg;
    typedef HRESULT (WINAPI *PFN_DwmFlush)(void);
    HMODULE hdwm = LoadLibraryW(L"dwmapi.dll");
    PFN_DwmFlush pFlush = hdwm ? (PFN_DwmFlush)GetProcAddress(hdwm, "DwmFlush") : NULL;
    while (!InterlockedCompareExchange(&g_v.vsync_stop, 0, 0)) {
        if (!InterlockedCompareExchange(&g_v.vsync_active, 0, 0)) {
            WaitForSingleObject(g_v.vsync_wake_ev, 500);
            continue;
        }
        if (pFlush) {
            if (FAILED(pFlush())) Sleep(7);
        } else {
            Sleep(7);
        }
        if (InterlockedCompareExchange(&g_v.vsync_stop, 0, 0)) break;
        if (!InterlockedCompareExchange(&g_v.vsync_active, 0, 0)) continue;
        if (g_v.vsync_tick_ev) SetEvent(g_v.vsync_tick_ev);
    }
    return 0;
}

static void vsync_pacer_start(void) {
    if (g_v.vsync_thread) return;
    InterlockedExchange(&g_v.vsync_stop, 0);
    InterlockedExchange(&g_v.vsync_active, 0);
    InterlockedExchange(&g_v.vsync_msg_pending, 0);
    g_v.vsync_wake_ev = CreateEventW(NULL, TRUE, FALSE, NULL);
    g_v.vsync_tick_ev = CreateEventW(NULL, FALSE, FALSE, NULL);
    g_v.vsync_thread = CreateThread(NULL, 0, vsync_pacer_thread, NULL, 0, NULL);
}

static void vsync_pacer_stop(void) {
    InterlockedExchange(&g_v.vsync_stop, 1);
    InterlockedExchange(&g_v.vsync_active, 0);
    if (g_v.vsync_wake_ev) SetEvent(g_v.vsync_wake_ev);
    if (g_v.vsync_thread) {
        WaitForSingleObject(g_v.vsync_thread, 1000);
        CloseHandle(g_v.vsync_thread);
        g_v.vsync_thread = NULL;
    }
    if (g_v.vsync_wake_ev) {
        CloseHandle(g_v.vsync_wake_ev);
        g_v.vsync_wake_ev = NULL;
    }
    if (g_v.vsync_tick_ev) {
        CloseHandle(g_v.vsync_tick_ev);
        g_v.vsync_tick_ev = NULL;
    }
}

static void d3d_ensure_blend_premul(void) {
    if (g_v.blend_premul || !g_v.device) return;
    D3D11_BLEND_DESC bd;
    memset(&bd, 0, sizeof(bd));
    bd.RenderTarget[0].BlendEnable = TRUE;
    bd.RenderTarget[0].SrcBlend = D3D11_BLEND_ONE;
    bd.RenderTarget[0].DestBlend = D3D11_BLEND_INV_SRC_ALPHA;
    bd.RenderTarget[0].BlendOp = D3D11_BLEND_OP_ADD;
    bd.RenderTarget[0].SrcBlendAlpha = D3D11_BLEND_ONE;
    bd.RenderTarget[0].DestBlendAlpha = D3D11_BLEND_INV_SRC_ALPHA;
    bd.RenderTarget[0].BlendOpAlpha = D3D11_BLEND_OP_ADD;
    bd.RenderTarget[0].RenderTargetWriteMask = D3D11_COLOR_WRITE_ENABLE_ALL;
    g_v.device->CreateBlendState(&bd, &g_v.blend_premul);
}

static void d3d_set_cb(float fade_alpha, float vp_w, float vp_h, float corner_r, float border_alpha, float pass_mode, float win_opacity) {
    if (!g_v.fade_cb) return;
    float cb_data[8] = { fade_alpha, vp_w, vp_h, corner_r, 3.25f, border_alpha, pass_mode, win_opacity };
    g_v.ctx->UpdateSubresource(g_v.fade_cb, 0, NULL, cb_data, 0, 0);
    g_v.ctx->PSSetConstantBuffers(0, 1, &g_v.fade_cb);
}

static void d3d_render(void) {
    if (!g_v.device || !g_v.ctx || !g_v.swapchain || !g_v.rtv) return;

    int size_changed = 0;
    int new_w = 0, new_h = 0;
    int is_music = (g_v.mode == MODE_MUSIC);

    EnterCriticalSection(&g_v.frame_lock);
    if (g_v.frame_dirty) {
        if (g_v.frame_is_yuv && !is_music && g_v.yuv_y_buf && g_v.yuv_u_buf && g_v.yuv_v_buf && g_v.yuv_w > 0 && g_v.yuv_h > 0) {
            int yw = g_v.yuv_w, yh = g_v.yuv_h;
            int cw = yw / 2, ch = yh / 2;
            if (!g_v.tex_is_yuv || yw != g_v.tex_w || yh != g_v.tex_h || !g_v.video_y_tex) {
                safe_release(g_v.video_y_srv); safe_release(g_v.video_u_srv); safe_release(g_v.video_v_srv);
                safe_release(g_v.video_y_tex); safe_release(g_v.video_u_tex); safe_release(g_v.video_v_tex);

                auto mk_r8 = [&](int tw, int th, ID3D11Texture2D **ot, ID3D11ShaderResourceView **os) -> int {
                    D3D11_TEXTURE2D_DESC td;
                    memset(&td, 0, sizeof(td));
                    td.Width = (UINT)tw;
                    td.Height = (UINT)th;
                    td.MipLevels = 1;
                    td.ArraySize = 1;
                    td.Format = DXGI_FORMAT_R8_UNORM;
                    td.SampleDesc.Count = 1;
                    td.Usage = D3D11_USAGE_DYNAMIC;
                    td.BindFlags = D3D11_BIND_SHADER_RESOURCE;
                    td.CPUAccessFlags = D3D11_CPU_ACCESS_WRITE;
                    if (FAILED(g_v.device->CreateTexture2D(&td, NULL, ot))) return 0;
                    if (FAILED(g_v.device->CreateShaderResourceView(*ot, NULL, os))) return 0;
                    return 1;
                };
                if (mk_r8(yw, yh, &g_v.video_y_tex, &g_v.video_y_srv) &&
                    mk_r8(cw, ch, &g_v.video_u_tex, &g_v.video_u_srv) &&
                    mk_r8(cw, ch, &g_v.video_v_tex, &g_v.video_v_srv)) {
                    int dim_diff = (yw != g_v.tex_w || yh != g_v.tex_h);
                    g_v.tex_w = yw;
                    g_v.tex_h = yh;
                    g_v.tex_is_yuv = 1;
                    if (dim_diff) {
                        size_changed = 1;
                        new_w = g_v.tex_w;
                        new_h = g_v.tex_h;
                    }
                }
            }
            if (g_v.video_y_tex && g_v.video_u_tex && g_v.video_v_tex) {
                auto up_plane = [&](ID3D11Texture2D *tex, const uint8_t *src, int pw, int ph) {
                    D3D11_MAPPED_SUBRESOURCE m;
                    if (SUCCEEDED(g_v.ctx->Map(tex, 0, D3D11_MAP_WRITE_DISCARD, 0, &m))) {
                        uint8_t *dst = (uint8_t *)m.pData;
                        if ((int)m.RowPitch == pw) {
                            memcpy(dst, src, (size_t)pw * (size_t)ph);
                        } else {
                            for (int y = 0; y < ph; y++) memcpy(dst + y * m.RowPitch, src + y * pw, (size_t)pw);
                        }
                        g_v.ctx->Unmap(tex, 0);
                    }
                };
                up_plane(g_v.video_y_tex, g_v.yuv_y_buf, yw, yh);
                up_plane(g_v.video_u_tex, g_v.yuv_u_buf, cw, ch);
                up_plane(g_v.video_v_tex, g_v.yuv_v_buf, cw, ch);
                g_v.tex_yuv_full_range = g_v.yuv_full_range;
                g_v.tex_yuv_is_601 = g_v.yuv_is_601;
            }
            g_v.frame_dirty = 0;
        } else if (g_v.bgra_buf && g_v.bgra_w > 0 && g_v.bgra_h > 0) {
            if (g_v.tex_is_yuv || g_v.bgra_w != g_v.tex_w || g_v.bgra_h != g_v.tex_h || !g_v.video_tex) {
                safe_release(g_v.video_srv);
                safe_release(g_v.video_tex);

                D3D11_TEXTURE2D_DESC td;
                memset(&td, 0, sizeof(td));
                td.Width = (UINT)g_v.bgra_w;
                td.Height = (UINT)g_v.bgra_h;
                td.MipLevels = 1;
                td.ArraySize = 1;
                td.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
                td.SampleDesc.Count = 1;
                td.Usage = D3D11_USAGE_DYNAMIC;
                td.BindFlags = D3D11_BIND_SHADER_RESOURCE;
                td.CPUAccessFlags = D3D11_CPU_ACCESS_WRITE;

                if (SUCCEEDED(g_v.device->CreateTexture2D(&td, NULL, &g_v.video_tex))) {
                    g_v.device->CreateShaderResourceView(g_v.video_tex, NULL, &g_v.video_srv);
                    int dim_diff = (g_v.bgra_w != g_v.tex_w || g_v.bgra_h != g_v.tex_h);
                    g_v.tex_w = g_v.bgra_w;
                    g_v.tex_h = g_v.bgra_h;
                    g_v.tex_is_yuv = 0;
                    if (dim_diff) {
                        size_changed = 1;
                        new_w = g_v.tex_w;
                        new_h = g_v.tex_h;
                    }
                }
            }

            if (g_v.video_tex) {
                D3D11_MAPPED_SUBRESOURCE mapped;
                if (SUCCEEDED(g_v.ctx->Map(g_v.video_tex, 0, D3D11_MAP_WRITE_DISCARD, 0, &mapped))) {
                    int row_bytes = g_v.bgra_w * 4;
                    uint8_t *dst = (uint8_t *)mapped.pData;
                    const uint8_t *src = g_v.bgra_buf;
                    for (int y = 0; y < g_v.bgra_h; y++) {
                        memcpy(dst + y * mapped.RowPitch, src + y * g_v.bgra_stride, (size_t)row_bytes);
                    }
                    g_v.ctx->Unmap(g_v.video_tex, 0);
                }
            }
            g_v.frame_dirty = 0;
        }
    }
    LeaveCriticalSection(&g_v.frame_lock);

    if (size_changed && g_v.morph_state == 0 && g_v.pop_anim_state != 2) {
        if (!is_music) {
            printf("[VIDEO] Resolucion recibida: %dx%d\n", new_w, new_h);
            fflush(stdout);
        }
        resize_window_to_content(g_v.hwnd, new_w, new_h, is_music);
    }

    int show_after_present = 0;
    if (!IsWindowVisible(g_v.hwnd) && g_v.tex_w > 0 && g_v.tex_h > 0 && g_v.pop_anim_state != 2) {
        int allow_show = 0;
        if (!is_music) {
            allow_show = size_changed ? 1 : 0;
        } else if (!g_v.music_shown_this_session) {
            ULONGLONG now_ms = GetTickCount64();
            int ready = (g_v.music_has_meta && g_v.music_has_art);
            int expired = (g_v.music_show_deadline_ms != 0 && now_ms >= g_v.music_show_deadline_ms);
            allow_show = (ready || expired) ? 1 : 0;
            if (!allow_show) {
                SetTimer(g_v.hwnd, TIMER_MUSIC_SHOW, 40, NULL);
            }
        }
        if (allow_show) {
            if (is_music) g_v.music_shown_this_session = 1;
            KillTimer(g_v.hwnd, TIMER_MUSIC_SHOW);
            g_v.corner_r_cur = calc_target_corner_radius((float)g_v.client_w, (float)g_v.client_h);
            if (g_v.mode == MODE_URL_VIDEO) {
                splash_begin_expand(g_v.hwnd);
            } else {
                splash_hide_now(g_v.hwnd);
                win_pop_begin_open(g_v.hwnd);
                show_after_present = 1;
            }
        }
    }

    float pop_sc = (g_v.pop_anim_state != 0) ? g_v.pop_scale : 1.0f;
    float pop_op = (g_v.pop_anim_state != 0) ? g_v.pop_alpha : 1.0f;
    if (pop_sc < 0.02f) pop_sc = 0.02f;
    if (pop_sc > 1.0f) pop_sc = 1.0f;
    if (pop_op < 0.0f) pop_op = 0.0f;
    if (pop_op > 1.0f) pop_op = 1.0f;

    int opaque_bg = (!g_v.dcomp_dev) || (g_v.pop_anim_state == 0 && (g_v.is_fullscreen || (g_v.hwnd && IsZoomed(g_v.hwnd)) || g_v.mode == MODE_URL_VIDEO));
    float clear[4] = { 0.0f, 0.0f, 0.0f, opaque_bg ? 1.0f : 0.0f };
    g_v.ctx->OMSetRenderTargets(1, &g_v.rtv, NULL);
    g_v.ctx->ClearRenderTargetView(g_v.rtv, clear);

    float fa = g_v.fade_alpha;
    if (fa < 0.0f) fa = 0.0f;
    if (fa > 1.0f) fa = 1.0f;

    float vp_x = 0.0f, vp_y = 0.0f, vp_w = (float)g_v.client_w, vp_h = (float)g_v.client_h;
    int has_vid = ((g_v.tex_is_yuv ? (g_v.video_y_srv && g_v.video_u_srv && g_v.video_v_srv) : (g_v.video_srv != NULL)) && g_v.tex_w > 0 && g_v.tex_h > 0 && g_v.client_w > 0 && g_v.client_h > 0);
    if (has_vid) {
        double src_ar = (double)g_v.tex_w / (double)g_v.tex_h;
        double dst_ar = (double)g_v.client_w / (double)g_v.client_h;
        if (dst_ar > src_ar) {
            vp_h = (float)g_v.client_h;
            vp_w = (float)(vp_h * src_ar);
            vp_x = ((float)g_v.client_w - vp_w) * 0.5f;
            vp_y = 0.0f;
        } else {
            vp_w = (float)g_v.client_w;
            vp_h = (float)(vp_w / src_ar);
            vp_x = 0.0f;
            vp_y = ((float)g_v.client_h - vp_h) * 0.5f;
        }
        g_v.vp_x = vp_x;
        g_v.vp_y = vp_y;
        g_v.vp_w = vp_w;
        g_v.vp_h = vp_h;
    }

    if (g_v.pop_anim_state != 2) {
        float target_r = calc_target_corner_radius(vp_w, vp_h);
        if (!g_v.resize_anim_active && g_v.morph_state == 0 && fabsf(g_v.corner_r_cur - target_r) > 0.25f) {
            vsync_pacer_update();
        }
        if (g_v.is_fullscreen || (g_v.hwnd && IsZoomed(g_v.hwnd))) {
            g_v.corner_r_cur = 0.0f;
        }
    }
    float use_r = g_v.corner_r_cur;
    if (use_r < 0.0f) use_r = 0.0f;
    float rim_a = (use_r > 0.5f) ? 0.16f : 0.0f;

    if (g_v.client_w > 0 && g_v.client_h > 0 && ((fa > 0.002f && has_vid) || g_v.morph_state != 0 || g_v.pop_anim_state == 2)) {
        float base_x = (fa > 0.002f && has_vid) ? vp_x : 0.0f;
        float base_y = (fa > 0.002f && has_vid) ? vp_y : 0.0f;
        float base_w = (fa > 0.002f && has_vid) ? vp_w : (float)g_v.client_w;
        float base_h = (fa > 0.002f && has_vid) ? vp_h : (float)g_v.client_h;
        float draw_w = base_w * pop_sc;
        float draw_h = base_h * pop_sc;
        if (draw_w < 2.0f) draw_w = 2.0f;
        if (draw_h < 2.0f) draw_h = 2.0f;
        D3D11_VIEWPORT vp;
        vp.TopLeftX = base_x + (base_w - draw_w) * 0.5f;
        vp.TopLeftY = base_y + (base_h - draw_h) * 0.5f;
        vp.Width    = draw_w;
        vp.Height   = draw_h;
        vp.MinDepth = 0.0f;
        vp.MaxDepth = 1.0f;
        float pass_mode = 2.0f;
        if (fa > 0.002f && has_vid) {
            if (g_v.tex_is_yuv) {
                if (g_v.tex_yuv_is_601) pass_mode = g_v.tex_yuv_full_range ? 6.0f : 5.0f;
                else                    pass_mode = g_v.tex_yuv_full_range ? 4.0f : 3.0f;
            } else {
                pass_mode = 0.0f;
            }
        }
        d3d_set_cb(fa, vp.Width, vp.Height, use_r * pop_sc, rim_a, pass_mode, pop_op);
        g_v.ctx->RSSetViewports(1, &vp);
        g_v.ctx->RSSetState(g_v.rast);
        g_v.ctx->IASetInputLayout(NULL);
        g_v.ctx->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
        g_v.ctx->VSSetShader(g_v.vs, NULL, 0);
        g_v.ctx->PSSetShader(g_v.ps, NULL, 0);
        if (has_vid) {
            if (g_v.tex_is_yuv) {
                ID3D11ShaderResourceView *srvs[3] = { g_v.video_y_srv, g_v.video_u_srv, g_v.video_v_srv };
                g_v.ctx->PSSetShaderResources(0, 3, srvs);
            } else {
                g_v.ctx->PSSetShaderResources(0, 1, &g_v.video_srv);
            }
        }
        g_v.ctx->PSSetSamplers(0, 1, &g_v.sampler);
        g_v.ctx->Draw(3, 0);
    }

    if (g_v.mode == MODE_URL_VIDEO && fa > 0.002f && g_v.morph_state == 0 && g_v.client_w > 0 && g_v.client_h > 0) {
        d3d_ensure_blend_premul();
        int want_w = g_v.client_w;
        int want_h = g_v.client_h;
        if (want_w > 1280) {
            want_h = (int)lround((double)want_h * (1280.0 / (double)want_w));
            want_w = 1280;
        }
        if (want_h > 960) {
            want_w = (int)lround((double)want_w * (960.0 / (double)want_h));
            want_h = 960;
        }
        if (want_w < 320) want_w = 320;
        if (want_h < 180) want_h = 180;

        if ((!g_v.hud_tex || g_v.hud_tex_w != want_w || g_v.hud_tex_h != want_h) && g_v.device) {
            safe_release(g_v.hud_srv);
            safe_release(g_v.hud_tex);
            free(g_v.hud_bgra);
            g_v.hud_bgra = NULL;
            g_v.hud_tex_w = 0;
            g_v.hud_tex_h = 0;

            D3D11_TEXTURE2D_DESC td;
            memset(&td, 0, sizeof(td));
            td.Width = (UINT)want_w;
            td.Height = (UINT)want_h;
            td.MipLevels = 1;
            td.ArraySize = 1;
            td.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
            td.SampleDesc.Count = 1;
            td.Usage = D3D11_USAGE_DYNAMIC;
            td.BindFlags = D3D11_BIND_SHADER_RESOURCE;
            td.CPUAccessFlags = D3D11_CPU_ACCESS_WRITE;
            if (SUCCEEDED(g_v.device->CreateTexture2D(&td, NULL, &g_v.hud_tex))) {
                if (SUCCEEDED(g_v.device->CreateShaderResourceView(g_v.hud_tex, NULL, &g_v.hud_srv))) {
                    g_v.hud_bgra = (uint8_t *)calloc((size_t)want_w * (size_t)want_h * 4, 1);
                    g_v.hud_tex_w = want_w;
                    g_v.hud_tex_h = want_h;
                    g_v.hud_force_redraw = 1;
                }
            }
        }
        if (g_v.hud_bgra && g_v.hud_tex && g_v.hud_srv && g_v.blend_premul && g_v.hud_tex_w > 0 && g_v.hud_tex_h > 0) {
            double now_h = splash_qpc_sec();
            float prev_ha = g_v.url_hud_alpha_last;
            float ha = prev_ha;
            if (g_v.hud_force_redraw || g_v.hud_last_render_s <= 0.0 ||
                ((url_player_hud_needs_tick() || prev_ha > 0.02f) && (now_h - g_v.hud_last_render_s) >= 0.0065)) {
                url_player_hud_set_viewport(g_v.hud_tex_w, g_v.hud_tex_h, g_v.is_fullscreen, g_v.cfg.always_on_top);
                ha = url_player_hud_render_bgra(g_v.hud_bgra, g_v.hud_tex_w, g_v.hud_tex_h);
                g_v.url_hud_alpha_last = ha;
                g_v.hud_last_render_s = now_h;
                g_v.hud_force_redraw = 0;
                if (ha > 0.005f) {
                    D3D11_MAPPED_SUBRESOURCE mapped;
                    if (SUCCEEDED(g_v.ctx->Map(g_v.hud_tex, 0, D3D11_MAP_WRITE_DISCARD, 0, &mapped))) {
                        int row_b = g_v.hud_tex_w * 4;
                        uint8_t *dst = (uint8_t *)mapped.pData;
                        for (int y = 0; y < g_v.hud_tex_h; y++) {
                            memcpy(dst + y * mapped.RowPitch, g_v.hud_bgra + y * row_b, (size_t)row_b);
                        }
                        g_v.ctx->Unmap(g_v.hud_tex, 0);
                    }
                } if (ha <= 0.02f && prev_ha > 0.02f && g_v.is_fullscreen && g_v.tracking_mouse && !g_v.drag_active) {
                    SetCursor(NULL);
                }
            }
            if (ha > 0.005f) {
                D3D11_VIEWPORT hvp = { 0.0f, 0.0f, (float)g_v.client_w, (float)g_v.client_h, 0.0f, 1.0f };
                float bf[4] = { 0.0f, 0.0f, 0.0f, 0.0f };
                d3d_set_cb(fa, (float)g_v.client_w, (float)g_v.client_h, 0.0f, 0.0f, 1.0f, pop_op);
                g_v.ctx->RSSetViewports(1, &hvp);
                g_v.ctx->OMSetBlendState(g_v.blend_premul, bf, 0xFFFFFFFF);
                g_v.ctx->VSSetShader(g_v.vs, NULL, 0);
                g_v.ctx->PSSetShader(g_v.ps, NULL, 0);
                g_v.ctx->PSSetSamplers(0, 1, &g_v.sampler);
                g_v.ctx->PSSetShaderResources(0, 1, &g_v.hud_srv);
                g_v.ctx->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
                g_v.ctx->Draw(3, 0);
                ID3D11ShaderResourceView *null_srv = NULL;
                g_v.ctx->PSSetShaderResources(0, 1, &null_srv);
                g_v.ctx->OMSetBlendState(NULL, bf, 0xFFFFFFFF);
            }
        }
    }

    /* Controles flotantes al hover (-, pantalla completa, X) para Mirroring y Musica */
    if (win_ctrl_enabled_for_mode() && g_v.win_ctrl_alpha > 0.005f && fa > 0.05f && g_v.client_w > 0 && g_v.client_h > 0) {
        d3d_ensure_blend_premul();
        int px, py, pw, ph;
        win_ctrl_get_rect(&px, &py, &pw, &ph);
        if ((!g_v.ctrl_tex || g_v.ctrl_tex_w != pw || g_v.ctrl_tex_h != ph) && g_v.device) {
            safe_release(g_v.ctrl_srv);
            safe_release(g_v.ctrl_tex);
            free(g_v.ctrl_bgra);
            g_v.ctrl_bgra = NULL;
            D3D11_TEXTURE2D_DESC td;
            memset(&td, 0, sizeof(td));
            td.Width = (UINT)pw;
            td.Height = (UINT)ph;
            td.MipLevels = 1;
            td.ArraySize = 1;
            td.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
            td.SampleDesc.Count = 1;
            td.Usage = D3D11_USAGE_DYNAMIC;
            td.BindFlags = D3D11_BIND_SHADER_RESOURCE;
            td.CPUAccessFlags = D3D11_CPU_ACCESS_WRITE;
            if (SUCCEEDED(g_v.device->CreateTexture2D(&td, NULL, &g_v.ctrl_tex))) {
                if (SUCCEEDED(g_v.device->CreateShaderResourceView(g_v.ctrl_tex, NULL, &g_v.ctrl_srv))) {
                    g_v.ctrl_bgra = (uint8_t *)calloc((size_t)pw * (size_t)ph * 4, 1);
                    g_v.ctrl_tex_w = pw;
                    g_v.ctrl_tex_h = ph;
                    g_v.ctrl_dirty = 1;
                }
            }
        }
        int fs_state = (g_v.is_fullscreen || (g_v.hwnd && IsZoomed(g_v.hwnd))) ? 1 : 0;
        int top_state = g_v.cfg.always_on_top ? 1 : 0;
        if (g_v.ctrl_bgra && g_v.ctrl_tex && g_v.ctrl_srv && g_v.blend_premul) {
            if (g_v.ctrl_dirty || g_v.ctrl_last_hover != g_v.win_ctrl_hover || g_v.ctrl_last_max != fs_state || g_v.ctrl_last_top != top_state) {
                win_ctrl_render_bgra(g_v.ctrl_bgra, pw, ph, g_v.win_ctrl_hover, fs_state, top_state);
                D3D11_MAPPED_SUBRESOURCE mapped;
                if (SUCCEEDED(g_v.ctx->Map(g_v.ctrl_tex, 0, D3D11_MAP_WRITE_DISCARD, 0, &mapped))) {
                    int row_b = pw * 4;
                    uint8_t *dst = (uint8_t *)mapped.pData;
                    for (int y = 0; y < ph; y++) {
                        memcpy(dst + y * mapped.RowPitch, g_v.ctrl_bgra + y * row_b, (size_t)row_b);
                    }
                    g_v.ctx->Unmap(g_v.ctrl_tex, 0);
                }
                g_v.ctrl_dirty = 0;
                g_v.ctrl_last_hover = g_v.win_ctrl_hover;
                g_v.ctrl_last_max = fs_state;
                g_v.ctrl_last_top = top_state;
            }
            D3D11_VIEWPORT cvp = { (float)px, (float)py, (float)pw, (float)ph, 0.0f, 1.0f };
            float bf[4] = { 0.0f, 0.0f, 0.0f, 0.0f };
            d3d_set_cb(g_v.win_ctrl_alpha * fa, (float)pw, (float)ph, 0.0f, 0.0f, 1.0f, 1.0f);
            g_v.ctx->RSSetViewports(1, &cvp);
            g_v.ctx->OMSetBlendState(g_v.blend_premul, bf, 0xFFFFFFFF);
            g_v.ctx->VSSetShader(g_v.vs, NULL, 0);
            g_v.ctx->PSSetShader(g_v.ps, NULL, 0);
            g_v.ctx->PSSetSamplers(0, 1, &g_v.sampler);
            g_v.ctx->PSSetShaderResources(0, 1, &g_v.ctrl_srv);
            g_v.ctx->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
            g_v.ctx->Draw(3, 0);
            ID3D11ShaderResourceView *null_srv = NULL;
            g_v.ctx->PSSetShaderResources(0, 1, &null_srv);
            g_v.ctx->OMSetBlendState(NULL, bf, 0xFFFFFFFF);
        }
    }

    HRESULT phr = g_v.swapchain->Present(g_v.dcomp_dev ? 0 : (g_v.cfg.vsync ? 1 : 0), 0);
    if (phr == DXGI_ERROR_DEVICE_REMOVED || phr == DXGI_ERROR_DEVICE_RESET) {
        fprintf(stderr, "[VIDEO] Dispositivo D3D11 perdido (0x%08lX); recreando contexto...\n", (unsigned long)phr);
        fflush(stderr);
        d3d_cleanup();
        if (g_v.hwnd && d3d_init(g_v.hwnd) == 0) {
            EnterCriticalSection(&g_v.frame_lock);
            g_v.frame_dirty = 1;
            LeaveCriticalSection(&g_v.frame_lock);
            g_v.hud_force_redraw = 1;
            g_v.ctrl_dirty = 1;
            if (g_v.mode == MODE_MUSIC) refresh_music_frame_locked();
            PostMessageW(g_v.hwnd, WM_APP_NEW_FRAME, 0, 0);
        }
        return;
    }
    if (show_after_present && g_v.hwnd) {
        ShowWindow(g_v.hwnd, SW_SHOW);
        apply_topmost(g_v.hwnd);
        SetForegroundWindow(g_v.hwnd);
    }
    update_power_awake_state(g_v.hwnd);
    if (g_v.mode == MODE_MUSIC && g_v.hwnd && IsWindowVisible(g_v.hwnd) && music_ui_play_anim_active()) {
        vsync_pacer_update();
    }
}

static void client_to_url_hud_coords(int mx, int my, float *out_ux, float *out_uy) {
    float cw = (float)(g_v.client_w > 0 ? g_v.client_w : 1);
    float ch = (float)(g_v.client_h > 0 ? g_v.client_h : 1);
    float hw = (float)(g_v.hud_tex_w > 0 ? g_v.hud_tex_w : URL_HUD_W);
    float hh = (float)(g_v.hud_tex_h > 0 ? g_v.hud_tex_h : URL_HUD_H);
    *out_ux = (float)mx * (hw / cw);
    *out_uy = (float)my * (hh / ch);
}

static void ensure_url_hud_timer(HWND hwnd) {
    if (!hwnd) return;
    int need = (g_v.mode == MODE_URL_VIDEO && url_player_hud_needs_tick()) ? 1 : 0;
    g_v.url_hud_timer_on = need;
    KillTimer(hwnd, TIMER_URL_HUD);
    vsync_pacer_update();
}

static int client_to_music_coords(int mx, int my, float *out_vx, float *out_vy) {
    if (g_v.vp_w <= 1.0f || g_v.vp_h <= 1.0f) return 0;
    float vx = ((float)mx - g_v.vp_x) * ((float)MUSIC_UI_W / g_v.vp_w);
    float vy = ((float)my - g_v.vp_y) * ((float)MUSIC_UI_H / g_v.vp_h);
    if (vx < 0.0f || vx > (float)MUSIC_UI_W || vy < 0.0f || vy > (float)MUSIC_UI_H) return 0;
    *out_vx = vx;
    *out_vy = vy;
    return 1;
}

static int query_cursor_hand_at_client(int mx, int my) {
    if (g_v.mode == MODE_URL_VIDEO) {
        if (g_v.drag_active) return 1;
        float ux = -1.0f, uy = -1.0f;
        client_to_url_hud_coords(mx, my, &ux, &uy);
        return (url_player_hud_hit_test(ux, uy) != URL_HUD_NONE) ? 1 : 0;
    }
    if (win_ctrl_enabled_for_mode() && (g_v.win_ctrl_alpha > 0.05f || g_v.win_ctrl_hover != 0) && win_ctrl_hit_test(mx, my) != 0) {
        return 1;
    }
    if (g_v.mode == MODE_MUSIC) {
        if (g_v.drag_active) return 1;
        float vx = -1.0f, vy = -1.0f;
        if (client_to_music_coords(mx, my, &vx, &vy)) {
            return (music_ui_hit_test(vx, vy) != 0) ? 1 : 0;
        }
    }
    return 0;
}

static void apply_hover_cursor(int hand) {
    int prev = g_v.hover_hand;
    g_v.hover_hand = hand ? 1 : 0;
    if (g_v.hover_hand != prev) {
        SetCursor(LoadCursorW(NULL, MAKEINTRESOURCEW(g_v.hover_hand ? 32649 : 32512)));
    }
}

static void update_music_timer(HWND hwnd) {
    if (!hwnd || g_v.mode != MODE_MUSIC) return;
    UINT want = (UINT)music_ui_recommended_tick_ms();
    if (want <= 30 || music_ui_play_anim_active()) {
        if (g_v.music_timer_ms != 0) {
            KillTimer(hwnd, TIMER_MUSIC_TICK);
            g_v.music_timer_ms = 0;
        }
        vsync_pacer_update();
    } else if (g_v.music_timer_ms != want) {
        g_v.music_timer_ms = want;
        SetTimer(hwnd, TIMER_MUSIC_TICK, want, NULL);
        vsync_pacer_update();
    }
}

static void save_offset_from_ui(void) {
    int ms = music_ui_get_lyrics_offset_ms();
    if (g_v.cfg.lyrics_offset_ms != ms) {
        g_v.cfg.lyrics_offset_ms = ms;
        if (g_v.on_cfg_change) g_v.on_cfg_change(&g_v.cfg);
    }
}

static void handle_music_down(HWND hwnd, int mx, int my) {
    float vx = 0.0f, vy = 0.0f;
    if (!client_to_music_coords(mx, my, &vx, &vy)) return;
    int vol_ch = 0;
    int act = music_ui_on_mouse_down(vx, vy, &vol_ch);
    if (vol_ch) {
        audio_set_volume_linear(music_ui_get_volume_frac());
    }
    if (act == MUSIC_ACT_OFFSET_PILL || act == MUSIC_ACT_VOLUME) {
        g_v.drag_active = 1;
        SetCapture(hwnd);
        refresh_music_frame_locked();
        d3d_render();
        update_music_timer(hwnd);
    }
}

static void handle_music_up(HWND hwnd, int mx, int my) {
    if (g_v.drag_active) {
        g_v.drag_active = 0;
        if (GetCapture() == hwnd) ReleaseCapture();
    }

    float vx = 0.0f, vy = 0.0f;
    client_to_music_coords(mx, my, &vx, &vy);
    int offset_changed = 0;
    int vol_steps = 0;
    int act = music_ui_on_mouse_up(vx, vy, &offset_changed, &vol_steps);

    if (act == MUSIC_ACT_PREV) {
        refresh_music_frame_locked();
        d3d_render();
        update_music_timer(hwnd);
        dacp_send_command_async("previtem");
    } else if (act == MUSIC_ACT_PLAYPAUSE) {
        music_ui_toggle_play_optimistic();
        refresh_music_frame_locked();
        d3d_render();
        update_music_timer(hwnd);
        dacp_send_command_async("playpause");
    } else if (act == MUSIC_ACT_NEXT) {
        refresh_music_frame_locked();
        d3d_render();
        update_music_timer(hwnd);
        dacp_send_command_async("nextitem");
    } else if (act == MUSIC_ACT_VOLUME) {
        float vf = music_ui_get_volume_frac();
        audio_set_volume_linear(vf);
        int pct = (int)lround(vf * 100.0f);
        if (g_v.cfg.volume_pct != pct) { g_v.cfg.volume_pct = pct; if (g_v.on_cfg_change) g_v.on_cfg_change(&g_v.cfg); }
        if (vol_steps != 0) dacp_set_pending_volume_steps(vol_steps);
        refresh_music_frame_locked();
        d3d_render();
        update_music_timer(hwnd);
    } else if (act == MUSIC_ACT_OFFSET_PILL) {
        if (offset_changed) save_offset_from_ui();
        refresh_music_frame_locked();
        d3d_render();
        update_music_timer(hwnd);
    } else if (act == MUSIC_ACT_LYRICS || act == MUSIC_ACT_QUEUE) {
        refresh_music_frame_locked();
        d3d_render();
        update_music_timer(hwnd);
    }
}

static void show_context_menu(HWND hwnd, int from_tray) {
    HMENU menu = CreatePopupMenu();
    HMENU sub_q = CreatePopupMenu();
    HMENU sub_fps = CreatePopupMenu();

    char hdr_utf8[160];
    snprintf(hdr_utf8, sizeof(hdr_utf8), "AirPlay  -  %s", g_v.title);
    wchar_t w_hdr[160];
    MultiByteToWideChar(CP_UTF8, 0, hdr_utf8, -1, w_hdr, 160);
    AppendMenuW(menu, MF_STRING | MF_DISABLED | MF_GRAYED, MENU_STATUS_HEADER, w_hdr);
    AppendMenuW(menu, MF_SEPARATOR, 0, NULL);

    if (from_tray && g_v.mode != MODE_IDLE) {
        AppendMenuW(menu, MF_STRING, MENU_SHOW_WINDOW, L"Mostrar ventana");
        AppendMenuW(menu, MF_SEPARATOR, 0, NULL);
    }

    AppendMenuW(sub_q, MF_STRING | (strcmp(g_v.cfg.preset, "low") == 0 ? MF_CHECKED : 0), MENU_PRESET_LOW, L"Baja (720p)");
    AppendMenuW(sub_q, MF_STRING | (strcmp(g_v.cfg.preset, "balanced") == 0 ? MF_CHECKED : 0), MENU_PRESET_BALANCED, L"Equilibrada (1080p)");
    AppendMenuW(sub_q, MF_STRING | (strcmp(g_v.cfg.preset, "high") == 0 ? MF_CHECKED : 0), MENU_PRESET_HIGH, L"Alta (1440p)");
    AppendMenuW(sub_q, MF_STRING | (strcmp(g_v.cfg.preset, "ultra") == 0 ? MF_CHECKED : 0), MENU_PRESET_ULTRA, L"Ultra (4K)");

    AppendMenuW(sub_fps, MF_STRING | (g_v.cfg.fps <= 30 ? MF_CHECKED : 0), MENU_FPS_30, L"30 FPS");
    AppendMenuW(sub_fps, MF_STRING | (g_v.cfg.fps > 30 ? MF_CHECKED : 0), MENU_FPS_60, L"60 FPS");

    AppendMenuW(menu, MF_POPUP, (UINT_PTR)sub_q, L"Calidad (al reconectar)");
    AppendMenuW(menu, MF_POPUP, (UINT_PTR)sub_fps, L"Cuadros por segundo (al reconectar)");
    AppendMenuW(menu, MF_SEPARATOR, 0, NULL);
    AppendMenuW(menu, MF_STRING | (g_v.cfg.vsync ? MF_CHECKED : 0), MENU_TOGGLE_VSYNC, L"VSync (evitar tearing)");
    AppendMenuW(menu, MF_STRING | (g_v.cfg.lock_aspect ? MF_CHECKED : 0), MENU_TOGGLE_ASPECT, L"Mantener relaci\u00F3n de aspecto");
    AppendMenuW(menu, MF_STRING | (g_v.cfg.always_on_top ? MF_CHECKED : 0), MENU_TOGGLE_TOPMOST, L"Siempre visible (Always on Top)");
    if (!from_tray) {
        AppendMenuW(menu, MF_STRING | (g_v.is_fullscreen ? MF_CHECKED : 0), MENU_FULLSCREEN, L"Pantalla completa (F)");
    }
    AppendMenuW(menu, MF_SEPARATOR, 0, NULL);
    AppendMenuW(menu, MF_STRING, MENU_OPEN_CFG, L"Abrir airplay.cfg");
    AppendMenuW(menu, MF_STRING, MENU_EXIT_APP, L"Salir");

    POINT pt;
    GetCursorPos(&pt);
    if (from_tray) SetForegroundWindow(hwnd);
    UINT cmd = (UINT)TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, pt.x, pt.y, 0, hwnd, NULL);
    if (from_tray) PostMessageW(hwnd, WM_NULL, 0, 0);
    DestroyMenu(menu);

    int cfg_changed = 0;
    switch (cmd) {
        case MENU_SHOW_WINDOW:
            if (g_v.mode != MODE_IDLE) {
                ShowWindow(hwnd, SW_SHOWNORMAL);
                SetForegroundWindow(hwnd);
            }
            break;
        case MENU_PRESET_LOW:      snprintf(g_v.cfg.preset, sizeof(g_v.cfg.preset), "low");      g_v.cfg.width = 0; g_v.cfg.height = 0; cfg_changed = 1; break;
        case MENU_PRESET_BALANCED: snprintf(g_v.cfg.preset, sizeof(g_v.cfg.preset), "balanced"); g_v.cfg.width = 0; g_v.cfg.height = 0; cfg_changed = 1; break;
        case MENU_PRESET_HIGH:     snprintf(g_v.cfg.preset, sizeof(g_v.cfg.preset), "high");     g_v.cfg.width = 0; g_v.cfg.height = 0; cfg_changed = 1; break;
        case MENU_PRESET_ULTRA:    snprintf(g_v.cfg.preset, sizeof(g_v.cfg.preset), "ultra");    g_v.cfg.width = 0; g_v.cfg.height = 0; cfg_changed = 1; break;
        case MENU_FPS_30:          g_v.cfg.fps = 30; cfg_changed = 1; break;
        case MENU_FPS_60:          g_v.cfg.fps = 60; cfg_changed = 1; break;
        case MENU_TOGGLE_VSYNC:    g_v.cfg.vsync = !g_v.cfg.vsync; cfg_changed = 1; break;
        case MENU_TOGGLE_ASPECT:   g_v.cfg.lock_aspect = !g_v.cfg.lock_aspect; cfg_changed = 1; break;
        case MENU_TOGGLE_TOPMOST:  g_v.cfg.always_on_top = !g_v.cfg.always_on_top; apply_topmost(hwnd); cfg_changed = 1; break;
        case MENU_FULLSCREEN:      toggle_fullscreen(hwnd); break;
        case MENU_OPEN_CFG:
            if (g_v.cfg_path[0]) {
                ShellExecuteA(NULL, "open", g_v.cfg_path, NULL, NULL, SW_SHOWNORMAL);
            }
            break;
        case MENU_EXIT_APP:
            if (g_v.on_exit_req) g_v.on_exit_req();
            break;
        default: break;
    }

    if (cfg_changed && g_v.on_cfg_change) {
        g_v.on_cfg_change(&g_v.cfg);
    }
}

static LRESULT CALLBACK wnd_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    if (g_v.msg_taskbar_created != 0 && msg == g_v.msg_taskbar_created) {
        g_v.tray_added = 0;
        tray_add(hwnd);
        return 0;
    }

    switch (msg) {
        case WM_APP_TRAY: {
            UINT ev = LOWORD(lp);
            if (ev == WM_RBUTTONUP || ev == WM_CONTEXTMENU) {
                show_context_menu(hwnd, 1);
            } else if (ev == WM_LBUTTONUP || ev == WM_LBUTTONDBLCLK) {
                if (g_v.mode != MODE_IDLE) {
                    ShowWindow(hwnd, SW_SHOWNORMAL);
                    SetForegroundWindow(hwnd);
                }
            }
            return 0;
        }

        case WM_APP_NEW_FRAME:
            InterlockedExchange(&g_v.frame_msg_pending, 0);
            if (g_v.pop_anim_state == 2) return 0;
            splash_tick_if_active(hwnd);
            if (g_v.mode == MODE_VIDEO || g_v.mode == MODE_URL_VIDEO) {
                /* new_frame_cancel_morph */
                InterlockedExchange(&g_v.url_stop_pending, 0);
                if (g_v.morph_state != 0) {
                    morph_cancel_now(hwnd);
                    g_v.fade_alpha = 1.0f;
                }
                KillTimer(hwnd, TIMER_MUSIC_TICK);
                g_v.music_timer_ms = 0;
            }
            d3d_render();
            return 0;

        case WM_APP_MUSIC_REDRAW:
            if (g_v.splash_state != 0 || url_player_is_active()) return 0;
            if (g_v.url_stop_pending || g_v.morph_state == 1 || g_v.morph_state == 2) {
                g_v.morph_to_music = 1;
                return 0;
            }
            if (g_v.morph_state == 4) {
                g_v.morph_to_music = 1;
                GetWindowRect(hwnd, &g_v.morph_from_rc);
                calc_content_window_rect(hwnd, MUSIC_UI_W, MUSIC_UI_H, 1, &g_v.morph_to_rc);
                g_v.morph_state = 2;
                g_v.morph_start_s = splash_qpc_sec();
                return 0;
            }
            if (g_v.mode == MODE_MUSIC) {
                if (!g_v.music_shown_this_session && !IsWindowVisible(hwnd)) {
                    int hm = 0, ha = 0;
                    music_ui_has_content(&hm, &ha);
                    if (hm) InterlockedExchange(&g_v.music_has_meta, 1);
                    if (ha) InterlockedExchange(&g_v.music_has_art, 1);
                    ULONGLONG now_ms = GetTickCount64();
                    if (g_v.music_show_deadline_ms == 0) {
                        g_v.music_show_deadline_ms = now_ms + 750;
                    }
                    if (g_v.music_has_meta && !g_v.music_meta_seen_ui) {
                        g_v.music_meta_seen_ui = 1;
                        ULONGLONG cap = now_ms + 380;
                        if (cap < g_v.music_show_deadline_ms) g_v.music_show_deadline_ms = cap;
                    }
                }
                music_ui_set_playing_state(audio_is_playing_recent(), 0);
                refresh_music_frame_locked();
                d3d_render();
                update_music_timer(hwnd);
            }
            return 0;

        case WM_APP_APPLY_TOPMOST:
            apply_topmost(hwnd);
            return 0;

        case WM_APP_URL_REDRAW:
            if (g_v.mode == MODE_URL_VIDEO) {
                d3d_render();
                ensure_url_hud_timer(hwnd);
            }
            return 0;

        case WM_ENTERSIZEMOVE:
            g_v.user_sized_in_move = 0;
            resize_anim_cancel(hwnd);
            break;

        case WM_TIMER:
            if (wp == TIMER_MORPH_ANIM) {
                morph_on_timer(hwnd);
            } else if (wp == TIMER_RESIZE_ANIM) {
                resize_anim_on_timer(hwnd);
            } else if (wp == TIMER_MUSIC_TICK && g_v.mode == MODE_MUSIC && IsWindowVisible(hwnd) && g_v.morph_state == 0) {
                music_ui_set_playing_state(audio_is_playing_recent(), 0);
                refresh_music_frame_locked();
                d3d_render();
                update_music_timer(hwnd);
            } else if (wp == TIMER_URL_HUD && g_v.mode == MODE_URL_VIDEO && IsWindowVisible(hwnd)) {
                d3d_render();
                ensure_url_hud_timer(hwnd);
            } else if (wp == TIMER_MUSIC_SHOW && g_v.mode == MODE_MUSIC && !IsWindowVisible(hwnd)) {
                if ((g_v.music_has_meta && g_v.music_has_art) ||
                    (g_v.music_show_deadline_ms != 0 && GetTickCount64() >= g_v.music_show_deadline_ms)) {
                    KillTimer(hwnd, TIMER_MUSIC_SHOW);
                    music_ui_set_playing_state(audio_is_playing_recent(), 0);
                    refresh_music_frame_locked();
                    d3d_render();
                    update_music_timer(hwnd);
                }
            } else if (wp == TIMER_SPLASH_ANIM) {
                splash_on_timer(hwnd);
            } else if (wp == TIMER_MUSIC_PP_ANIM) {
                if (g_v.mode == MODE_MUSIC && IsWindowVisible(hwnd) && music_ui_play_anim_active()) {
                    refresh_music_frame_locked();
                    d3d_render();
                } else {
                    KillTimer(hwnd, TIMER_MUSIC_PP_ANIM);
                }
            }
            return 0;

        case WM_APP_CONNECTING:
            if (g_v.pop_anim_state == 2) win_pop_finish_close_now(hwnd);
            resize_anim_cancel(hwnd);
            InterlockedExchange(&g_v.url_stop_pending, 0);
            g_v.morph_to_music = 0;
            g_v.music_shown_this_session = 0;
            g_v.music_show_deadline_ms = 0;
            splash_show_loading(hwnd);
            return 0;

        case WM_APP_URL_STOP_MORPH:
            InterlockedExchange(&g_v.url_stop_pending, 0);
            KillTimer(hwnd, TIMER_URL_HUD);
            g_v.url_hud_timer_on = 0;
            g_v.hover_hand = 0;
            g_v.drag_active = 0;
            if (url_player_is_active() || g_v.mode == MODE_VIDEO) return 0;
            if (g_v.splash_state != 0) {
                if (g_v.morph_to_music) {
                    g_v.morph_to_music = 0;
                    InterlockedExchange(&g_v.mode, MODE_MUSIC);
                    g_v.music_shown_this_session = 1;
                    g_v.fade_alpha = 1.0f;
                    refresh_music_frame_locked();
                    RECT mrc;
                    if (calc_content_window_rect(hwnd, MUSIC_UI_W, MUSIC_UI_H, 1, &mrc)) {
                        SetWindowPos(hwnd, NULL, mrc.left, mrc.top, mrc.right - mrc.left, mrc.bottom - mrc.top, SWP_NOZORDER | SWP_NOACTIVATE);
                    }
                    splash_begin_expand(hwnd);
                    update_music_timer(hwnd);
                } else {
                    g_v.music_shown_this_session = 0;
                    g_v.music_show_deadline_ms = 0;
                    splash_begin_close(hwnd);
                }
                return 0;
            }
            if (IsWindowVisible(hwnd)) {
                g_v.morph_state = 1;
                g_v.morph_start_s = splash_qpc_sec();
                g_v.fade_alpha = 1.0f;
                splash_set_hi_timer(1);
                vsync_pacer_update();
            } else {
                g_v.music_shown_this_session = 0;
                g_v.music_show_deadline_ms = 0;
                safe_release(g_v.video_srv);
                safe_release(g_v.video_tex);
                g_v.tex_w = 0;
                g_v.tex_h = 0;
            }
            return 0;

        case WM_APP_HIDE:
            g_v.smtc_music_play_override = -1;
            smtc_sync_ui(SMTC_MODE_OFF, 0);
            InterlockedExchange(&g_v.url_stop_pending, 0);
            morph_cancel_now(hwnd);
            resize_anim_cancel(hwnd);
            KillTimer(hwnd, TIMER_MUSIC_TICK);
            KillTimer(hwnd, TIMER_URL_HUD);
            KillTimer(hwnd, TIMER_MUSIC_SHOW);
            KillTimer(hwnd, TIMER_MUSIC_PP_ANIM);
            InterlockedExchange(&g_v.music_has_meta, 0);
            InterlockedExchange(&g_v.music_has_art, 0);
            g_v.music_meta_seen_ui = 0;
            g_v.music_shown_this_session = 0;
            g_v.music_show_deadline_ms = 0;
            g_v.url_hud_timer_on = 0;
            g_v.music_timer_ms = 0;
            g_v.hover_hand = 0;
            g_v.drag_active = 0;
            g_v.win_drag_pending = 0;
            if (g_v.splash_state != 0) {
                splash_begin_close(hwnd);
            }
            if (IsWindowVisible(hwnd)) {
                if (g_v.pop_anim_state == 2) {
                    g_v.pop_hide_cleanup = 1;
                } else {
                    win_pop_begin_close(hwnd, 1);
                }
            } else {
                if (g_v.is_fullscreen) { toggle_fullscreen(hwnd); ShowWindow(hwnd, SW_HIDE); }
                safe_release(g_v.video_srv);
                safe_release(g_v.video_tex);
                g_v.tex_w = 0;
                g_v.tex_h = 0;
            }
            return 0;

        case WM_APP_QUIT:
            morph_cancel_now(hwnd);
            splash_hide_now(hwnd);
            KillTimer(hwnd, TIMER_MUSIC_TICK);
            KillTimer(hwnd, TIMER_URL_HUD);
            KillTimer(hwnd, TIMER_MUSIC_SHOW);
            KillTimer(hwnd, TIMER_MUSIC_PP_ANIM);
            g_v.url_hud_timer_on = 0;
            DestroyWindow(hwnd);
            return 0;

        case WM_APP_SMTC_SYNC:
            sync_smtc_state();
            return 0;

        case WM_APP_SMTC_CMD:
            handle_smtc_command(hwnd, (int)wp);
            return 0;

        case WM_APPCOMMAND:
            if (!smtc_is_ready() && (g_v.mode == MODE_MUSIC || g_v.mode == MODE_URL_VIDEO)) {
                UINT ac = GET_APPCOMMAND_LPARAM(lp);
                int cmd = 0;
                if (ac == APPCOMMAND_MEDIA_PLAY_PAUSE) cmd = SMTC_CMD_TOGGLE;
                else if (ac == APPCOMMAND_MEDIA_PLAY) cmd = SMTC_CMD_PLAY;
                else if (ac == APPCOMMAND_MEDIA_PAUSE) cmd = SMTC_CMD_PAUSE;
                else if (ac == APPCOMMAND_MEDIA_NEXTTRACK) cmd = SMTC_CMD_NEXT;
                else if (ac == APPCOMMAND_MEDIA_PREVIOUSTRACK) cmd = SMTC_CMD_PREV;
                else if (ac == APPCOMMAND_MEDIA_STOP) cmd = SMTC_CMD_STOP;
                if (cmd != 0) {
                    handle_smtc_command(hwnd, cmd);
                    return TRUE;
                }
            }
            break;

        case WM_POWERBROADCAST:
            if (wp == PBT_APMRESUMEAUTOMATIC || wp == PBT_APMRESUMESUSPEND) {
                InterlockedExchange(&g_v.power_resume_pending, 1);
            }
            return TRUE;

        case WM_DISPLAYCHANGE:
            if (IsWindowVisible(hwnd) && !g_v.is_fullscreen && !IsZoomed(hwnd) && !IsIconic(hwnd)) {
                RECT wrc;
                if (GetWindowRect(hwnd, &wrc)) {
                    HMONITOR mon = MonitorFromRect(&wrc, MONITOR_DEFAULTTONEAREST);
                    MONITORINFO mi;
                    mi.cbSize = sizeof(mi);
                    if (mon && GetMonitorInfoW(mon, &mi)) {
                        int ww = wrc.right - wrc.left;
                        int wh = wrc.bottom - wrc.top;
                        int nx = wrc.left, ny = wrc.top;
                        if (nx + ww > mi.rcWork.right)  nx = mi.rcWork.right - ww;
                        if (ny + wh > mi.rcWork.bottom) ny = mi.rcWork.bottom - wh;
                        if (nx < mi.rcWork.left) nx = mi.rcWork.left;
                        if (ny < mi.rcWork.top)  ny = mi.rcWork.top;
                        if (nx != wrc.left || ny != wrc.top) {
                            SetWindowPos(hwnd, NULL, nx, ny, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
                        }
                    }
                }
            }
            return 0;

        case WM_SIZING:
            g_v.user_sized_in_move = 1;
            enforce_aspect_ratio_on_sizing(hwnd, wp, (RECT *)lp);
            return TRUE;

        case WM_EXITSIZEMOVE:
            if (!g_v.is_fullscreen && !IsZoomed(hwnd) && !IsIconic(hwnd) && g_v.morph_state == 0) {
                RECT wrc;
                if (GetWindowRect(hwnd, &wrc)) {
                    int changed = 0;
                    int cx = (wrc.left + wrc.right) / 2;
                    int cy = (wrc.top + wrc.bottom) / 2;
                    if (cx != g_v.cfg.win_cx || cy != g_v.cfg.win_cy) {
                        g_v.cfg.win_cx = cx;
                        g_v.cfg.win_cy = cy;
                        changed = 1;
                    }
                    if (g_v.user_sized_in_move) {
                        RECT crc;
                        if (GetClientRect(hwnd, &crc)) {
                            int cw = crc.right - crc.left;
                            int ch = crc.bottom - crc.top;
                            if (g_v.mode == MODE_VIDEO) {
                                int ls = (cw > ch) ? cw : ch;
                                if (ls >= 320 && ls != g_v.cfg.mirror_win_long) {
                                    g_v.cfg.mirror_win_long = ls;
                                    changed = 1;
                                }
                            } else if (g_v.mode == MODE_URL_VIDEO) {
                                if (cw >= 320 && cw != g_v.cfg.url_win_w) {
                                    g_v.cfg.url_win_w = cw;
                                    changed = 1;
                                }
                            } else if (g_v.mode == MODE_MUSIC) {
                                if (ch >= 360 && ch != g_v.cfg.music_win_h) {
                                    g_v.cfg.music_win_h = ch;
                                    changed = 1;
                                }
                            }
                        }
                    }
                    if (changed && g_v.on_cfg_change) g_v.on_cfg_change(&g_v.cfg);
                }
            }
            g_v.user_sized_in_move = 0;
            return 0;

        case WM_NCCALCSIZE:
            if (wp) return 0;
            break;

        case WM_GETMINMAXINFO: {
            MINMAXINFO *mmi = (MINMAXINFO *)lp;
            HMONITOR mon = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
            MONITORINFO mi;
            mi.cbSize = sizeof(mi);
            if (mon && GetMonitorInfoW(mon, &mi)) {
                mmi->ptMaxPosition.x = mi.rcWork.left - mi.rcMonitor.left;
                mmi->ptMaxPosition.y = mi.rcWork.top - mi.rcMonitor.top;
                mmi->ptMaxSize.x = mi.rcWork.right - mi.rcWork.left;
                mmi->ptMaxSize.y = mi.rcWork.bottom - mi.rcWork.top;
            }
            return 0;
        }

        case WM_NCHITTEST: {
            if (!g_v.is_fullscreen && !IsZoomed(hwnd)) {
                POINT pt = { (int)(short)LOWORD(lp), (int)(short)HIWORD(lp) };
                RECT wrc;
                if (GetWindowRect(hwnd, &wrc)) {
                    const int b = 7;
                    int l = (pt.x < wrc.left + b);
                    int r = (pt.x >= wrc.right - b);
                    int t = (pt.y < wrc.top + b);
                    int bt = (pt.y >= wrc.bottom - b);
                    if (t && l) return HTTOPLEFT;
                    if (t && r) return HTTOPRIGHT;
                    if (bt && l) return HTBOTTOMLEFT;
                    if (bt && r) return HTBOTTOMRIGHT;
                    if (l) return HTLEFT;
                    if (r) return HTRIGHT;
                    if (t) return HTTOP;
                    if (bt) return HTBOTTOM;
                }
            }
            return HTCLIENT;
        }

        case WM_APP_VSYNC: {
            InterlockedExchange(&g_v.vsync_msg_pending, 0);
            double now = splash_qpc_sec();
            double dt = (g_v.vsync_last_s > 0.0) ? (now - g_v.vsync_last_s) : 0.007;
            if (dt < 0.001) dt = 0.001;
            if (dt > 0.05) dt = 0.05;
            g_v.vsync_last_s = now;

            if (g_v.splash_state != 0) splash_on_timer(hwnd);
            if (g_v.morph_state != 0) morph_on_timer(hwnd);
            if (g_v.resize_anim_active) resize_anim_on_timer(hwnd);

            int need_render = 0;
            if (g_v.pop_anim_state != 0) {
                if (win_pop_on_vsync(hwnd, now)) need_render = 1;
            }

            /* Transicion suave del radio de esquinas a 144 fps */
            if (IsWindowVisible(hwnd) && g_v.pop_anim_state != 2 && g_v.client_w > 0 && g_v.client_h > 0) {
                float target_r = calc_target_corner_radius(
                    g_v.vp_w > 1.0f ? g_v.vp_w : (float)g_v.client_w,
                    g_v.vp_h > 1.0f ? g_v.vp_h : (float)g_v.client_h
                );
                if (fabsf(g_v.corner_r_cur - target_r) > 0.25f) {
                    float k = 1.0f - expf((float)(-18.0 * dt));
                    g_v.corner_r_cur += (target_r - g_v.corner_r_cur) * k;
                    if (fabsf(g_v.corner_r_cur - target_r) <= 0.25f) g_v.corner_r_cur = target_r;
                    need_render = 1;
                } else {
                    g_v.corner_r_cur = target_r;
                }
            }

            /* Fade suave a 144 fps de controles flotantes (-, pantalla completa, X) */
            if (IsWindowVisible(hwnd) && win_ctrl_enabled_for_mode()) {
                int want_show = win_ctrl_want_visible(now);
                float tgt = want_show ? 1.0f : 0.0f;
                if (fabsf(g_v.win_ctrl_alpha - tgt) > 0.004f) {
                    float spd = want_show ? 16.0f : 9.0f;
                    float k = 1.0f - expf((float)(-spd * dt));
                    g_v.win_ctrl_alpha += (tgt - g_v.win_ctrl_alpha) * k;
                    if (fabsf(g_v.win_ctrl_alpha - tgt) <= 0.004f) g_v.win_ctrl_alpha = tgt;
                    need_render = 1;
                }
            } else if (g_v.win_ctrl_alpha > 0.0f) {
                g_v.win_ctrl_alpha = 0.0f;
                g_v.win_ctrl_hover = 0;
                g_v.win_ctrl_near_corner = 0;
                need_render = 1;
            }

            if (IsWindowVisible(hwnd) && g_v.morph_state == 0) {
                if (g_v.mode == MODE_URL_VIDEO && url_player_hud_needs_tick()) {
                    need_render = 1;
                } else if (g_v.mode == MODE_MUSIC && (music_ui_play_anim_active() || music_ui_recommended_tick_ms() <= 30)) {
                    music_ui_set_playing_state(audio_is_playing_recent(), 0);
                    refresh_music_frame_locked();
                    need_render = 1;
                    update_music_timer(hwnd);
                }
            }

            if (need_render) d3d_render();
            vsync_pacer_update();
            return 0;
        }

        case WM_SIZE:
            if (wp != SIZE_MINIMIZED && g_v.swapchain) {
                int w = LOWORD(lp);
                int h = HIWORD(lp);
                if (w > 0 && h > 0) {
                    g_v.client_w = w;
                    g_v.client_h = h;
                    safe_release(g_v.rtv);
                    if (SUCCEEDED(g_v.swapchain->ResizeBuffers(0, (UINT)w, (UINT)h, DXGI_FORMAT_UNKNOWN, 0))) {
                        d3d_create_rtv();
                        if (g_v.dcomp_dev) g_v.dcomp_dev->Commit();
                        d3d_render();
                    }
                }
            }
            return 0;

        case WM_PAINT: {
            PAINTSTRUCT ps;
            BeginPaint(hwnd, &ps);
            d3d_render();
            EndPaint(hwnd, &ps);
            return 0;
        }

        case WM_ERASEBKGND:
            return 1;

        case WM_MOUSEMOVE: {
            int mx = (int)(short)LOWORD(lp);
            int my = (int)(short)HIWORD(lp);
            if (!g_v.tracking_mouse) {
                TRACKMOUSEEVENT tme;
                tme.cbSize = sizeof(tme);
                tme.dwFlags = TME_LEAVE;
                tme.hwndTrack = hwnd;
                tme.dwHoverTime = 0;
                if (TrackMouseEvent(&tme)) g_v.tracking_mouse = 1;
            }
            if (g_v.win_drag_pending) {
                if ((wp & MK_LBUTTON) == 0) {
                    g_v.win_drag_pending = 0;
                } else if (abs(mx - g_v.win_drag_x) > 4 || abs(my - g_v.win_drag_y) > 4) {
                    g_v.win_drag_pending = 0;
                    if (!g_v.is_fullscreen && !IsZoomed(hwnd)) {
                        resize_anim_cancel(hwnd);
                        ReleaseCapture();
                        SendMessageW(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
                        return 0;
                    }
                }
            }
            int ctrl_hover_changed = 0;
            if (win_ctrl_enabled_for_mode()) {
                if (g_v.mode == MODE_MUSIC) {
                    g_v.win_ctrl_near_corner = win_ctrl_in_proximity(mx, my);
                    if (g_v.win_ctrl_near_corner) g_v.win_ctrl_last_move_s = splash_qpc_sec();
                } else {
                    g_v.win_ctrl_near_corner = 1;
                    g_v.win_ctrl_last_move_s = splash_qpc_sec();
                }
                int ch = (g_v.mode == MODE_VIDEO || g_v.win_ctrl_near_corner || g_v.win_ctrl_alpha > 0.05f) ? win_ctrl_hit_test(mx, my) : 0;
                if (ch != g_v.win_ctrl_hover) {
                    g_v.win_ctrl_hover = ch;
                    g_v.ctrl_dirty = 1;
                    ctrl_hover_changed = 1;
                }
                vsync_pacer_update();
            }
            if (g_v.mode == MODE_VIDEO) {
                apply_hover_cursor(g_v.win_ctrl_hover != 0);
                if (ctrl_hover_changed && g_v.win_ctrl_alpha > 0.01f) d3d_render();
                return 0;
            }
            if (g_v.mode == MODE_URL_VIDEO) {
                if (!g_v.drag_active && mx == g_v.last_url_mx && my == g_v.last_url_my) {
                    return 0;
                }
                g_v.last_url_mx = mx;
                g_v.last_url_my = my;
                float ux = -1.0f, uy = -1.0f;
                client_to_url_hud_coords(mx, my, &ux, &uy);
                int st = url_player_hud_on_mouse_move(ux, uy);
                g_v.hud_force_redraw = 1;
                int was_hidden = (g_v.url_hud_alpha_last <= 0.02f);
                apply_hover_cursor(st == 2 || st == 3);
                if (was_hidden) {
                    SetCursor(LoadCursorW(NULL, MAKEINTRESOURCEW(g_v.hover_hand ? 32649 : 32512)));
                }
                ensure_url_hud_timer(hwnd);
                if (st == 1 || st == 2) d3d_render();
                return 0;
            }
            if (g_v.mode == MODE_MUSIC) {
                float vx = -1.0f, vy = -1.0f;
                client_to_music_coords(mx, my, &vx, &vy);
                int vol_ch = 0;
                int st = music_ui_on_mouse_move(vx, vy, &vol_ch);
                if (vol_ch) {
                    audio_set_volume_linear(music_ui_get_volume_frac());
                }
                apply_hover_cursor(g_v.win_ctrl_hover != 0 || st == 2 || st == 3);
                if (st == 1 || st == 2 || (ctrl_hover_changed && g_v.win_ctrl_alpha > 0.01f)) {
                    if (st == 1 || st == 2) refresh_music_frame_locked();
                    d3d_render();
                    if (st == 1 || st == 2) update_music_timer(hwnd);
                }
            }
            return 0;
        }

        case WM_MOUSELEAVE:
            g_v.tracking_mouse = 0;
            g_v.hover_hand = 0;
            g_v.win_drag_pending = 0;
            g_v.win_ctrl_near_corner = 0;
            if (g_v.win_ctrl_hover != 0) {
                g_v.win_ctrl_hover = 0;
                g_v.ctrl_dirty = 1;
                if (g_v.win_ctrl_alpha > 0.01f) d3d_render();
            }
            vsync_pacer_update();
            if (g_v.mode == MODE_URL_VIDEO) {
                url_player_hud_on_mouse_leave();
                d3d_render();
                ensure_url_hud_timer(hwnd);
                return 0;
            }
            if (g_v.mode == MODE_MUSIC && !g_v.drag_active) {
                music_ui_on_mouse_leave();
                refresh_music_frame_locked();
                d3d_render();
                update_music_timer(hwnd);
            }
            return 0;

        case WM_SETCURSOR:
            if (LOWORD(lp) == HTCLIENT && (g_v.mode == MODE_VIDEO || g_v.mode == MODE_MUSIC || g_v.mode == MODE_URL_VIDEO)) {
                if (g_v.mode == MODE_URL_VIDEO && g_v.is_fullscreen && g_v.url_hud_alpha_last <= 0.02f && !g_v.drag_active) {
                    SetCursor(NULL);
                    return TRUE;
                }
                POINT pt;
                if (GetCursorPos(&pt) && ScreenToClient(hwnd, &pt)) {
                    g_v.hover_hand = query_cursor_hand_at_client(pt.x, pt.y);
                }
                SetCursor(LoadCursorW(NULL, MAKEINTRESOURCEW(g_v.hover_hand ? 32649 : 32512)));
                return TRUE;
            }
            break;

        case WM_LBUTTONDOWN: {
            int mx = (int)(short)LOWORD(lp);
            int my = (int)(short)HIWORD(lp);
            if (win_ctrl_enabled_for_mode() && g_v.win_ctrl_alpha > 0.08f) {
                int ch = win_ctrl_hit_test(mx, my);
                if (ch == 1) {
                    ShowWindow(hwnd, SW_MINIMIZE);
                    return 0;
                } else if (ch == 2) {
                    toggle_fullscreen(hwnd);
                    g_v.ctrl_dirty = 1;
                    return 0;
                } else if (ch == 3) {
                    PostMessageW(hwnd, WM_CLOSE, 0, 0);
                    return 0;
                } else if (ch == 4) {
                    g_v.cfg.always_on_top = g_v.cfg.always_on_top ? 0 : 1;
                    apply_topmost(hwnd);
                    if (g_v.on_cfg_change) g_v.on_cfg_change(&g_v.cfg);
                    g_v.ctrl_dirty = 1;
                    d3d_render();
                    return 0;
                }
            }
            if (g_v.mode == MODE_VIDEO) {
                g_v.win_drag_pending = 1;
                g_v.win_drag_x = mx;
                g_v.win_drag_y = my;
                return 0;
            }
            if (g_v.mode == MODE_URL_VIDEO) {
                g_v.hud_force_redraw = 1;
                float ux = -1.0f, uy = -1.0f;
                client_to_url_hud_coords(mx, my, &ux, &uy);
                int hit = url_player_hud_on_mouse_down(ux, uy);
                if (hit == URL_HUD_BAR || hit == URL_HUD_VOL_BAR) {
                    g_v.drag_active = 1;
                    SetCapture(hwnd);
                } else if (hit == URL_HUD_NONE) {
                    g_v.win_drag_pending = 1;
                    g_v.win_drag_x = mx;
                    g_v.win_drag_y = my;
                }
                d3d_render();
                ensure_url_hud_timer(hwnd);
                return 0;
            }
            if (g_v.mode == MODE_MUSIC) {
                float vx = -1.0f, vy = -1.0f;
                int mhit = 0;
                if (client_to_music_coords(mx, my, &vx, &vy)) {
                    mhit = music_ui_hit_test(vx, vy);
                }
                handle_music_down(hwnd, mx, my);
                if (!g_v.drag_active && mhit == 0) {
                    g_v.win_drag_pending = 1;
                    g_v.win_drag_x = mx;
                    g_v.win_drag_y = my;
                }
            }
            return 0;
        }

        case WM_LBUTTONUP:
            g_v.win_drag_pending = 0;
            if (g_v.mode == MODE_URL_VIDEO) {
                g_v.hud_force_redraw = 1;
                if (g_v.drag_active) {
                    g_v.drag_active = 0;
                    if (GetCapture() == hwnd) ReleaseCapture();
                }
                float ux = -1.0f, uy = -1.0f;
                client_to_url_hud_coords((int)(short)LOWORD(lp), (int)(short)HIWORD(lp), &ux, &uy);
                int act = url_player_hud_on_mouse_up(ux, uy);
                if (act == URL_HUD_CLOSE) {
                    PostMessageW(hwnd, WM_CLOSE, 0, 0);
                    return 0;
                } else if (act == URL_HUD_FULLSCREEN) {
                    toggle_fullscreen(hwnd);
                } else if (act == URL_HUD_TOPMOST) {
                    g_v.cfg.always_on_top = g_v.cfg.always_on_top ? 0 : 1;
                    apply_topmost(hwnd);
                    if (g_v.on_cfg_change) g_v.on_cfg_change(&g_v.cfg);
                } else if (act == URL_HUD_VOL_BAR || act == URL_HUD_MUTE) {
                    float vf = audio_get_volume_linear();
                    int pct = (int)lround(vf * 100.0f);
                    if (pct < 0) pct = 0;
                    if (pct > 100) pct = 100;
                    if (g_v.cfg.volume_pct != pct) {
                        g_v.cfg.volume_pct = pct;
                        if (g_v.on_cfg_change) g_v.on_cfg_change(&g_v.cfg);
                    }
                    music_ui_set_local_volume_frac(vf);
                    int cur_s = (int)lround(music_ui_get_iphone_vol_frac() * 16.0f);
                    int tgt_s = (int)lround(vf * 16.0f);
                    int steps = tgt_s - cur_s;
                    if (tgt_s == 0 && cur_s > 0) steps -= 1;
                    if (tgt_s == 16 && cur_s < 16) steps += 1;
                    if (steps != 0) dacp_set_pending_volume_steps(steps);
                }
                d3d_render();
                ensure_url_hud_timer(hwnd);
                return 0;
            }
            if (g_v.mode == MODE_MUSIC) {
                handle_music_up(hwnd, (int)(short)LOWORD(lp), (int)(short)HIWORD(lp));
            }
            return 0;

        case WM_CAPTURECHANGED:
            g_v.drag_active = 0;
            g_v.win_drag_pending = 0;
            return 0;

        case WM_LBUTTONDBLCLK:
            if (g_v.mode == MODE_URL_VIDEO) {
                float ux = -1.0f, uy = -1.0f;
                client_to_url_hud_coords((int)(short)LOWORD(lp), (int)(short)HIWORD(lp), &ux, &uy);
                if (url_player_hud_hit_test(ux, uy) != URL_HUD_NONE) {
                    url_player_hud_on_mouse_down(ux, uy);
                    return 0;
                }
            }
            if (g_v.mode == MODE_MUSIC) {
                int mx = (int)(short)LOWORD(lp);
                int my = (int)(short)HIWORD(lp);
                float vx = -1.0f, vy = -1.0f;
                if (client_to_music_coords(mx, my, &vx, &vy) && music_ui_hit_test(vx, vy) != MUSIC_ACT_NONE) {
                    handle_music_down(hwnd, mx, my);
                    return 0;
                }
            }
            toggle_fullscreen(hwnd);
            return 0;

        case WM_MOUSEWHEEL:
            if (g_v.mode == MODE_URL_VIDEO) {
                int delta = (int)(short)HIWORD(wp);
                if (delta != 0) {
                    float vf = audio_get_volume_linear() + (delta > 0 ? (1.0f / 16.0f) : -(1.0f / 16.0f));
                    if (vf < 0.0f) vf = 0.0f;
                    if (vf > 1.0f) vf = 1.0f;
                    audio_set_volume_linear(vf);
                    int pct = (int)lround(vf * 100.0f);
                    if (g_v.cfg.volume_pct != pct) {
                        g_v.cfg.volume_pct = pct;
                        if (g_v.on_cfg_change) g_v.on_cfg_change(&g_v.cfg);
                    }
                    music_ui_set_local_volume_frac(vf);
                    int cur_s = (int)lround(music_ui_get_iphone_vol_frac() * 16.0f);
                    int tgt_s = (int)lround(vf * 16.0f);
                    int steps = tgt_s - cur_s;
                    if (steps != 0) dacp_set_pending_volume_steps(steps);
                    url_player_hud_wake();
                    d3d_render();
                    ensure_url_hud_timer(hwnd);
                }
                return 0;
            }
            if (g_v.mode == MODE_MUSIC) {
                POINT pt = { (int)(short)LOWORD(lp), (int)(short)HIWORD(lp) };
                ScreenToClient(hwnd, &pt);
                float vx = -1.0f, vy = -1.0f;
                client_to_music_coords(pt.x, pt.y, &vx, &vy);
                int offset_changed = 0;
                int vol_steps = 0;
                music_ui_on_scroll(vx, vy, (int)(short)HIWORD(wp), &offset_changed, &vol_steps);
                if (offset_changed) save_offset_from_ui();
                if (vol_steps != 0) {
                    float vf = music_ui_get_volume_frac();
                    audio_set_volume_linear(vf);
                    int pct = (int)lround(vf * 100.0f);
                    if (g_v.cfg.volume_pct != pct) { g_v.cfg.volume_pct = pct; if (g_v.on_cfg_change) g_v.on_cfg_change(&g_v.cfg); }
                    dacp_set_pending_volume_steps(vol_steps);
                }
                refresh_music_frame_locked();
                d3d_render();
                update_music_timer(hwnd);
            }
            return 0;

        case WM_RBUTTONUP:
            show_context_menu(hwnd, 0);
            return 0;

        case WM_KEYDOWN:
            if (wp == 'C' && (GetKeyState(VK_CONTROL) & 0x8000)) {
                copy_clean_frame_to_clipboard(hwnd);
                return 0;
            } else if ((wp == '0' || wp == VK_NUMPAD0) && (GetKeyState(VK_CONTROL) & 0x8000)) {
                int reset_ok = 0;
                if (g_v.mode == MODE_VIDEO && g_v.cfg.mirror_win_long != 0) {
                    g_v.cfg.mirror_win_long = 0; reset_ok = 1;
                } else if (g_v.mode == MODE_URL_VIDEO && g_v.cfg.url_win_w != 0) {
                    g_v.cfg.url_win_w = 0; reset_ok = 1;
                } else if (g_v.mode == MODE_MUSIC && g_v.cfg.music_win_h != 0) {
                    g_v.cfg.music_win_h = 0; reset_ok = 1;
                }
                if (reset_ok) {
                    if (g_v.on_cfg_change) g_v.on_cfg_change(&g_v.cfg);
                    if (g_v.tex_w > 0 && g_v.tex_h > 0) {
                        resize_window_to_content(hwnd, g_v.tex_w, g_v.tex_h, g_v.mode == MODE_MUSIC ? 1 : 0);
                    }
                }
                return 0;
            } else if (wp == 'F' || wp == VK_F11) {
                toggle_fullscreen(hwnd);
            } else if (wp == VK_ESCAPE && g_v.is_fullscreen) {
                toggle_fullscreen(hwnd);
            } else if (g_v.mode == MODE_URL_VIDEO) {
                if (wp == VK_SPACE) {
                    url_player_toggle_pause();
                    d3d_render();
                    ensure_url_hud_timer(hwnd);
                } else if (wp == VK_RIGHT) {
                    url_player_seek_relative(10.0);
                    d3d_render();
                    ensure_url_hud_timer(hwnd);
                } else if (wp == VK_LEFT) {
                    url_player_seek_relative(-10.0);
                    d3d_render();
                    ensure_url_hud_timer(hwnd);
                } else if (wp == 'S') {
                    url_player_toggle_subtitles();
                    g_v.hud_force_redraw = 1;
                    d3d_render();
                    ensure_url_hud_timer(hwnd);
                }
            } else if (g_v.mode == MODE_MUSIC) {
                if (wp == VK_SPACE) {
                    music_ui_toggle_play_optimistic();
                    refresh_music_frame_locked();
                    d3d_render();
                    update_music_timer(hwnd);
                    dacp_send_command_async("playpause");
                } else if (wp == VK_LEFT) {
                    music_ui_trigger_skip_anim(-1);
                    refresh_music_frame_locked();
                    d3d_render();
                    update_music_timer(hwnd);
                    dacp_send_command_async("previtem");
                } else if (wp == VK_RIGHT) {
                    music_ui_trigger_skip_anim(1);
                    refresh_music_frame_locked();
                    d3d_render();
                    update_music_timer(hwnd);
                    dacp_send_command_async("nextitem");
                } else if (wp == 'L') {
                    music_ui_toggle_lyrics();
                    refresh_music_frame_locked();
                    d3d_render();
                    update_music_timer(hwnd);
                } else if (wp == 'Q') {
                    music_ui_toggle_queue();
                    refresh_music_frame_locked();
                    d3d_render();
                    update_music_timer(hwnd);
                } else if (wp == VK_OEM_6 || wp == VK_UP) {
                    music_ui_nudge_offset_ms(100);
                    save_offset_from_ui();
                    refresh_music_frame_locked();
                    d3d_render();
                    update_music_timer(hwnd);
                } else if (wp == VK_OEM_4 || wp == VK_DOWN) {
                    music_ui_nudge_offset_ms(-100);
                    save_offset_from_ui();
                    refresh_music_frame_locked();
                    d3d_render();
                    update_music_timer(hwnd);
                }
            }
            return 0;

        case WM_CLOSE: {
            int was_active = (g_v.mode != MODE_IDLE || g_v.splash_state != 0 || g_v.morph_state != 0);
            g_v.smtc_music_play_override = -1;
            smtc_sync_ui(SMTC_MODE_OFF, 0);
            InterlockedExchange(&g_v.url_stop_pending, 0);
            InterlockedExchange(&g_v.mode, MODE_IDLE);
            morph_cancel_now(hwnd);
            resize_anim_cancel(hwnd);
            KillTimer(hwnd, TIMER_MUSIC_TICK);
            KillTimer(hwnd, TIMER_URL_HUD);
            KillTimer(hwnd, TIMER_MUSIC_SHOW);
            KillTimer(hwnd, TIMER_MUSIC_PP_ANIM);
            g_v.url_hud_timer_on = 0;
            g_v.music_timer_ms = 0;
            g_v.drag_active = 0;
            g_v.win_drag_pending = 0;
            g_v.hover_hand = 0;
            if (g_v.splash_state != 0) {
                splash_begin_close(hwnd);
            }
            if (IsWindowVisible(hwnd)) {
                win_pop_begin_close(hwnd, 1);
            } else if (g_v.is_fullscreen) {
                toggle_fullscreen(hwnd);
                ShowWindow(hwnd, SW_HIDE);
            }
            if (was_active && g_v.on_session_close_req) {
                g_v.on_session_close_req();
            }
            return 0;
        }

        case WM_DESTROY:
            SetThreadExecutionState(ES_CONTINUOUS);
            g_v.power_awake_mode = 0;
            smtc_destroy();
            vsync_pacer_stop();
            splash_hide_now(hwnd);
            splash_free_resources();
            if (g_v.splash_hwnd) { DestroyWindow(g_v.splash_hwnd); g_v.splash_hwnd = NULL; }
            tray_remove();
            PostQuitMessage(0);
            return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

extern "C" int video_consume_power_resume(void) {
    return InterlockedExchange(&g_v.power_resume_pending, 0) ? 1 : 0;
}

static DWORD WINAPI ui_thread_proc(LPVOID arg) {
    (void)arg;
    smtc_preinit_process_aumid();
    HINSTANCE hinst = GetModuleHandleW(NULL);
    g_v.msg_taskbar_created = RegisterWindowMessageW(L"TaskbarCreated");

    g_v.hicon_big   = (HICON)LoadImageW(hinst, MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON, 32, 32, LR_DEFAULTCOLOR);
    g_v.hicon_small = (HICON)LoadImageW(hinst, MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON, 16, 16, LR_DEFAULTCOLOR);

    WNDCLASSEXW wc;
    memset(&wc, 0, sizeof(wc));
    wc.cbSize = sizeof(wc);
    wc.style = CS_HREDRAW | CS_VREDRAW | CS_DBLCLKS;
    wc.lpfnWndProc = wnd_proc;
    wc.hInstance = hinst;
    wc.hIcon = g_v.hicon_big;
    wc.hIconSm = g_v.hicon_small;
    wc.hCursor = LoadCursorW(NULL, MAKEINTRESOURCEW(32512));
    wc.hbrBackground = (HBRUSH)GetStockObject(BLACK_BRUSH);
    wc.lpszClassName = L"AirPlayD3D11Window";
    RegisterClassExW(&wc);

    wchar_t wtitle[160];
    MultiByteToWideChar(CP_UTF8, 0, g_v.title, -1, wtitle, 160);

    Gdiplus::GdiplusStartupInput gdip_in;
    Gdiplus::GdiplusStartup(&g_v.gdip_tok, &gdip_in, NULL);

    WNDCLASSEXW swc;
    memset(&swc, 0, sizeof(swc));
    swc.cbSize = sizeof(swc);
    swc.lpfnWndProc = splash_wnd_proc;
    swc.hInstance = hinst;
    swc.lpszClassName = L"AirPlaySplashSquircle";
    RegisterClassExW(&swc);

    splash_build_icon_cache(hinst);
    g_v.splash_hwnd = CreateWindowExW(
        WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_NOACTIVATE,
        L"AirPlaySplashSquircle",
        L"",
        WS_POPUP,
        0, 0, 240, 240,
        NULL, NULL, hinst, NULL
    );

    HWND hwnd = CreateWindowExW(
        WS_EX_NOREDIRECTIONBITMAP,
        L"AirPlayD3D11Window",
        wtitle,
        WS_POPUP | WS_THICKFRAME | WS_MINIMIZEBOX | WS_MAXIMIZEBOX | WS_SYSMENU,
        CW_USEDEFAULT, CW_USEDEFAULT, 360, 780,
        NULL, NULL, hinst, NULL
    );

    if (hwnd) {
        if (g_v.hicon_big)   SendMessageW(hwnd, WM_SETICON, ICON_BIG, (LPARAM)g_v.hicon_big);
        if (g_v.hicon_small) SendMessageW(hwnd, WM_SETICON, ICON_SMALL, (LPARAM)g_v.hicon_small);
        BOOL dark = TRUE;
        DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, &dark, sizeof(dark));
        DWORD no_round = 1; /* DWMWCP_DONOTROUND */
        DwmSetWindowAttribute(hwnd, 33 /* DWMWA_WINDOW_CORNER_PREFERENCE */, &no_round, sizeof(no_round));
        COLORREF no_border = 0xFFFFFFFE; /* DWMWA_COLOR_NONE */
        DwmSetWindowAttribute(hwnd, 34 /* DWMWA_BORDER_COLOR */, &no_border, sizeof(no_border));
        apply_topmost(hwnd);
        if (d3d_init(hwnd) != 0) {
            fprintf(stderr, "[VIDEO] Error al inicializar Direct3D 11.\n");
            DestroyWindow(hwnd);
            hwnd = NULL;
        } else {
            vsync_pacer_start();
            smtc_init(hwnd, WM_APP_SMTC_CMD);
            tray_add(hwnd);
        }
    }

    g_v.hwnd = hwnd;
    SetEvent(g_v.ui_ready_ev);
    if (!hwnd) return 1;

    MSG msg;
    for (;;) {
        while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) {
            if (msg.message == WM_QUIT) goto ui_msg_loop_end;
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        if (g_v.vsync_tick_ev) {
            DWORD wr = MsgWaitForMultipleObjects(1, &g_v.vsync_tick_ev, FALSE, INFINITE, QS_ALLINPUT);
            if (wr == WAIT_OBJECT_0) {
                while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) {
                    if (msg.message == WM_QUIT) goto ui_msg_loop_end;
                    TranslateMessage(&msg);
                    DispatchMessageW(&msg);
                }
                if (g_v.hwnd) SendMessageW(g_v.hwnd, WM_APP_VSYNC, 0, 0);
            }
        } else {
            if (GetMessageW(&msg, NULL, 0, 0) <= 0) break;
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
ui_msg_loop_end:;

    d3d_cleanup();
    if (g_v.hicon_big)   { DestroyIcon(g_v.hicon_big);   g_v.hicon_big = NULL; }
    if (g_v.hicon_small) { DestroyIcon(g_v.hicon_small); g_v.hicon_small = NULL; }
    g_v.hwnd = NULL;
    return 0;
}

extern "C" int video_init(const char *window_title, const char *cfg_path, const AirPlayConfig *initial_cfg,
                          VideoConfigChangedCb on_cfg_change, VideoExitRequestedCb on_exit_req) {
    memset(&g_v, 0, sizeof(g_v));
    InitializeCriticalSection(&g_v.dec_lock);
    InitializeCriticalSection(&g_v.frame_lock);
    g_v.locks_ready = 1;
    g_v.on_cfg_change = on_cfg_change;
    g_v.on_exit_req = on_exit_req;
    if (initial_cfg) g_v.cfg = *initial_cfg;
    else config_defaults(&g_v.cfg);
    if (cfg_path) snprintf(g_v.cfg_path, sizeof(g_v.cfg_path), "%s", cfg_path);

    av_log_set_level(AV_LOG_FATAL);
    snprintf(g_v.title, sizeof(g_v.title), "%s", window_title ? window_title : "AirPlay");
    music_ui_init(g_v.title, on_music_redraw_from_lyrics);
    music_ui_set_lyrics_offset_ms(g_v.cfg.lyrics_offset_ms);

    const AVCodec *codec = avcodec_find_decoder(AV_CODEC_ID_H264);
    if (!codec) {
        fprintf(stderr, "[VIDEO] No se encontro decodificador H.264 en FFmpeg.\n");
        return -1;
    }

    g_v.codec_ctx = avcodec_alloc_context3(codec);
    if (!g_v.codec_ctx) return -1;
    g_v.codec_ctx->thread_count = 4;
    g_v.codec_ctx->thread_type = FF_THREAD_SLICE;
    g_v.codec_ctx->flags |= AV_CODEC_FLAG_LOW_DELAY;
    g_v.codec_ctx->flags2 |= AV_CODEC_FLAG2_FAST;

    if (avcodec_open2(g_v.codec_ctx, codec, NULL) < 0) {
        fprintf(stderr, "[VIDEO] No se pudo abrir decodificador H.264.\n");
        return -1;
    }

    g_v.av_frame = av_frame_alloc();
    g_v.av_pkt = av_packet_alloc();
    if (!g_v.av_frame || !g_v.av_pkt) return -1;

    g_v.ui_ready_ev = CreateEventW(NULL, TRUE, FALSE, NULL);
    g_v.ui_thread = CreateThread(NULL, 0, ui_thread_proc, NULL, 0, NULL);
    if (!g_v.ui_thread) return -1;

    WaitForSingleObject(g_v.ui_ready_ev, 5000);
    return g_v.hwnd ? 0 : -1;
}

extern "C" void video_set_session_close_cb(VideoSessionCloseCb cb) {
    g_v.on_session_close_req = cb;
}

extern "C" void video_apply_config(const AirPlayConfig *cfg) {
    if (!cfg) return;
    g_v.cfg = *cfg;
    music_ui_set_lyrics_offset_ms(g_v.cfg.lyrics_offset_ms);
    if (g_v.hwnd) {
        PostMessageW(g_v.hwnd, WM_APP_APPLY_TOPMOST, 0, 0);
    }
}

static void video_drain_frames_locked(void) {
    while (avcodec_receive_frame(g_v.codec_ctx, g_v.av_frame) == 0) {
        int w = g_v.av_frame->width;
        int h = g_v.av_frame->height;
        if (w <= 0 || h <= 0) continue;

        AVPixelFormat src_fmt = (AVPixelFormat)g_v.av_frame->format;
        int src_range = (g_v.av_frame->color_range == AVCOL_RANGE_JPEG) ? 1 : 0;
        if (src_fmt == AV_PIX_FMT_YUVJ420P) { src_fmt = AV_PIX_FMT_YUV420P; src_range = 1; }
        else if (src_fmt == AV_PIX_FMT_YUVJ422P) { src_fmt = AV_PIX_FMT_YUV422P; src_range = 1; }
        else if (src_fmt == AV_PIX_FMT_YUVJ444P) { src_fmt = AV_PIX_FMT_YUV444P; src_range = 1; }

        int cs = SWS_CS_ITU709;
        if (g_v.av_frame->colorspace == AVCOL_SPC_BT470BG ||
            g_v.av_frame->colorspace == AVCOL_SPC_SMPTE170M) {
            cs = SWS_CS_ITU601;
        }

        if (src_fmt == AV_PIX_FMT_YUV420P && (w & 1) == 0 && (h & 1) == 0 &&
            g_v.av_frame->data[0] && g_v.av_frame->data[1] && g_v.av_frame->data[2]) {
            int cw = w / 2, ch = h / 2;
            EnterCriticalSection(&g_v.frame_lock);
            if (w != g_v.yuv_w || h != g_v.yuv_h || !g_v.yuv_y_buf) {
                free(g_v.yuv_y_buf); free(g_v.yuv_u_buf); free(g_v.yuv_v_buf);
                g_v.yuv_y_buf = (uint8_t *)malloc((size_t)w * (size_t)h);
                g_v.yuv_u_buf = (uint8_t *)malloc((size_t)cw * (size_t)ch);
                g_v.yuv_v_buf = (uint8_t *)malloc((size_t)cw * (size_t)ch);
                g_v.yuv_w = w; g_v.yuv_h = h;
            }
            if (g_v.yuv_y_buf && g_v.yuv_u_buf && g_v.yuv_v_buf) {
                for (int y = 0; y < h; y++) {
                    memcpy(g_v.yuv_y_buf + (size_t)y * (size_t)w,
                           g_v.av_frame->data[0] + (size_t)y * (size_t)g_v.av_frame->linesize[0], (size_t)w);
                }
                for (int y = 0; y < ch; y++) {
                    memcpy(g_v.yuv_u_buf + (size_t)y * (size_t)cw,
                           g_v.av_frame->data[1] + (size_t)y * (size_t)g_v.av_frame->linesize[1], (size_t)cw);
                    memcpy(g_v.yuv_v_buf + (size_t)y * (size_t)cw,
                           g_v.av_frame->data[2] + (size_t)y * (size_t)g_v.av_frame->linesize[2], (size_t)cw);
                }
                g_v.yuv_full_range = src_range;
                g_v.yuv_is_601 = (cs == SWS_CS_ITU601) ? 1 : 0;
                g_v.frame_is_yuv = 1;
                g_v.frame_dirty = 1;
            }
            LeaveCriticalSection(&g_v.frame_lock);
            if (InterlockedCompareExchange(&g_v.frame_msg_pending, 1, 0) == 0) {
                PostMessageW(g_v.hwnd, WM_APP_NEW_FRAME, 0, 0);
            }
            continue;
        }

        if (!g_v.sws_ctx || g_v.sws_w != w || g_v.sws_h != h ||
            g_v.sws_fmt != (int)src_fmt || g_v.sws_range != src_range || g_v.sws_cs != cs) {
            g_v.sws_ctx = sws_getCachedContext(
                g_v.sws_ctx,
                w, h, src_fmt,
                w, h, AV_PIX_FMT_BGRA,
                SWS_FAST_BILINEAR, NULL, NULL, NULL
            );
            if (g_v.sws_ctx) {
                const int *inv_table = sws_getCoefficients(cs);
                const int *dst_table = sws_getCoefficients(SWS_CS_ITU709);
                sws_setColorspaceDetails(g_v.sws_ctx, inv_table, src_range, dst_table, 1, 0, 1 << 16, 1 << 16);
                g_v.sws_w = w;
                g_v.sws_h = h;
                g_v.sws_fmt = (int)src_fmt;
                g_v.sws_range = src_range;
                g_v.sws_cs = cs;
            }
        }
        if (!g_v.sws_ctx) continue;

        EnterCriticalSection(&g_v.frame_lock);
        if (w != g_v.bgra_w || h != g_v.bgra_h || !g_v.bgra_buf) {
            free(g_v.bgra_buf);
            g_v.bgra_stride = w * 4;
            g_v.bgra_buf = (uint8_t *)malloc((size_t)g_v.bgra_stride * (size_t)h);
            g_v.bgra_w = w;
            g_v.bgra_h = h;
        }
        if (g_v.bgra_buf) {
            uint8_t *dst_planes[1] = { g_v.bgra_buf };
            int dst_lines[1] = { g_v.bgra_stride };
            sws_scale(
                g_v.sws_ctx,
                g_v.av_frame->data, g_v.av_frame->linesize,
                0, h,
                dst_planes, dst_lines
            );
            g_v.frame_is_yuv = 0;
            g_v.frame_dirty = 1;
        }
        LeaveCriticalSection(&g_v.frame_lock);

        if (InterlockedCompareExchange(&g_v.frame_msg_pending, 1, 0) == 0) {
            PostMessageW(g_v.hwnd, WM_APP_NEW_FRAME, 0, 0);
        }
    }
}

extern "C" int video_set_codec_mode(int is_hevc) {
    int want = is_hevc ? 1 : 0;
    if (!g_v.locks_ready) return -1;
    EnterCriticalSection(&g_v.dec_lock);
    if (g_v.codec_ctx && g_v.cur_codec_is_hevc == want) {
        LeaveCriticalSection(&g_v.dec_lock);
        return 0;
    }
    const AVCodec *codec = avcodec_find_decoder(want ? AV_CODEC_ID_HEVC : AV_CODEC_ID_H264);
    if (!codec) {
        fprintf(stderr, "[VIDEO] Decodificador %s no disponible en FFmpeg.\n", want ? "HEVC/H.265" : "H.264");
        fflush(stderr);
        LeaveCriticalSection(&g_v.dec_lock);
        return -1;
    }
    AVCodecContext *nctx = avcodec_alloc_context3(codec);
    if (!nctx) {
        LeaveCriticalSection(&g_v.dec_lock);
        return -1;
    }
    nctx->thread_count = 4;
    nctx->thread_type = FF_THREAD_SLICE;
    nctx->flags |= AV_CODEC_FLAG_LOW_DELAY;
    nctx->flags2 |= AV_CODEC_FLAG2_FAST;
    if (avcodec_open2(nctx, codec, NULL) < 0) {
        avcodec_free_context(&nctx);
        LeaveCriticalSection(&g_v.dec_lock);
        return -1;
    }
    if (g_v.codec_ctx) avcodec_free_context(&g_v.codec_ctx);
    g_v.codec_ctx = nctx;
    g_v.cur_codec_is_hevc = want;
    printf("[VIDEO] Decodificador de Mirroring activo: %s\n", want ? "H.265 / HEVC" : "H.264 / AVC");
    fflush(stdout);
    LeaveCriticalSection(&g_v.dec_lock);
    return 0;
}

extern "C" void video_feed_yuv420_url(const uint8_t *y, int y_ls, const uint8_t *u, int u_ls, const uint8_t *v, int v_ls,
                                      int w, int h, int full_range, int is_601) {
    if (!y || !u || !v || w <= 0 || h <= 0 || (w & 1) || (h & 1) || !g_v.hwnd) return;
    InterlockedExchange(&g_v.mode, MODE_URL_VIDEO);
    int cw = w / 2, ch = h / 2;
    EnterCriticalSection(&g_v.frame_lock);
    if (w != g_v.yuv_w || h != g_v.yuv_h || !g_v.yuv_y_buf) {
        free(g_v.yuv_y_buf); free(g_v.yuv_u_buf); free(g_v.yuv_v_buf);
        g_v.yuv_y_buf = (uint8_t *)malloc((size_t)w * (size_t)h);
        g_v.yuv_u_buf = (uint8_t *)malloc((size_t)cw * (size_t)ch);
        g_v.yuv_v_buf = (uint8_t *)malloc((size_t)cw * (size_t)ch);
        g_v.yuv_w = w; g_v.yuv_h = h;
    }
    if (g_v.yuv_y_buf && g_v.yuv_u_buf && g_v.yuv_v_buf) {
        for (int row = 0; row < h; row++) {
            memcpy(g_v.yuv_y_buf + (size_t)row * (size_t)w, y + (size_t)row * (size_t)y_ls, (size_t)w);
        }
        for (int row = 0; row < ch; row++) {
            memcpy(g_v.yuv_u_buf + (size_t)row * (size_t)cw, u + (size_t)row * (size_t)u_ls, (size_t)cw);
            memcpy(g_v.yuv_v_buf + (size_t)row * (size_t)cw, v + (size_t)row * (size_t)v_ls, (size_t)cw);
        }
        g_v.yuv_full_range = full_range ? 1 : 0;
        g_v.yuv_is_601 = is_601 ? 1 : 0;
        g_v.frame_is_yuv = 1;
        g_v.frame_dirty = 1;
    }
    LeaveCriticalSection(&g_v.frame_lock);
    if (InterlockedCompareExchange(&g_v.frame_msg_pending, 1, 0) == 0) {
        PostMessageW(g_v.hwnd, WM_APP_NEW_FRAME, 0, 0);
    }
}

extern "C" void video_feed_h264(const uint8_t *data, int len) {
    if (!data || len <= 0 || !g_v.codec_ctx || !g_v.hwnd) return;
    InterlockedExchange(&g_v.mode, MODE_VIDEO);

    EnterCriticalSection(&g_v.dec_lock);
    if (av_new_packet(g_v.av_pkt, len) == 0) {
        memcpy(g_v.av_pkt->data, data, (size_t)len);
        int ret = avcodec_send_packet(g_v.codec_ctx, g_v.av_pkt);
        if (ret == AVERROR(EAGAIN)) {
            video_drain_frames_locked();
            ret = avcodec_send_packet(g_v.codec_ctx, g_v.av_pkt);
        }
        if (ret == 0) {
            video_drain_frames_locked();
        }
        av_packet_unref(g_v.av_pkt);
    }
    LeaveCriticalSection(&g_v.dec_lock);
}

extern "C" void video_feed_bgra_url(const uint8_t *bgra, int w, int h, int stride) {
    if (!bgra || w <= 0 || h <= 0 || !g_v.hwnd) return;
    InterlockedExchange(&g_v.mode, MODE_URL_VIDEO);

    EnterCriticalSection(&g_v.frame_lock);
    if (w != g_v.bgra_w || h != g_v.bgra_h || !g_v.bgra_buf) {
        free(g_v.bgra_buf);
        g_v.bgra_stride = w * 4;
        g_v.bgra_buf = (uint8_t *)malloc((size_t)g_v.bgra_stride * (size_t)h);
        g_v.bgra_w = w;
        g_v.bgra_h = h;
    }
    if (g_v.bgra_buf) {
        int row_b = w * 4;
        for (int y = 0; y < h; y++) {
            memcpy(g_v.bgra_buf + y * g_v.bgra_stride, bgra + y * stride, (size_t)row_b);
        }
        g_v.frame_is_yuv = 0;
        g_v.frame_dirty = 1;
    }
    LeaveCriticalSection(&g_v.frame_lock);

    if (InterlockedCompareExchange(&g_v.frame_msg_pending, 1, 0) == 0) {
        PostMessageW(g_v.hwnd, WM_APP_NEW_FRAME, 0, 0);
    }
}

extern "C" void video_on_url_started(void) {
    if (!g_v.hwnd) return;
    InterlockedExchange(&g_v.mode, MODE_URL_VIDEO);
    PostMessageW(g_v.hwnd, WM_APP_URL_REDRAW, 0, 0);
}

extern "C" void video_on_url_stopped(void) {
    if (!g_v.hwnd) return;
    InterlockedExchange(&g_v.url_stop_pending, 1);
    if (InterlockedCompareExchange(&g_v.mode, MODE_IDLE, MODE_URL_VIDEO) == MODE_URL_VIDEO) {
        PostMessageW(g_v.hwnd, WM_APP_URL_STOP_MORPH, 0, 0);
    } else {
        InterlockedExchange(&g_v.url_stop_pending, 0);
    }
}

extern "C" void video_notify_audio_active(void) {
    if (!g_v.hwnd) return;
    if (g_v.mode == MODE_URL_VIDEO || g_v.url_stop_pending || g_v.morph_state != 0) {
        g_v.morph_to_music = 1;
        if (g_v.morph_state == 4) {
            PostMessageW(g_v.hwnd, WM_APP_MUSIC_REDRAW, 0, 0);
        }
        return;
    }
    if (InterlockedCompareExchange(&g_v.mode, MODE_MUSIC, MODE_IDLE) == MODE_IDLE) {
        PostMessageW(g_v.hwnd, WM_APP_MUSIC_REDRAW, 0, 0);
    }
}

extern "C" int video_on_music_metadata(const char *title, const char *artist, const char *album) {
    int changed = music_ui_set_metadata(title, artist, album);
    smtc_set_music_metadata(title, artist, album);
    if ((title && title[0]) || (artist && artist[0])) InterlockedExchange(&g_v.music_has_meta, 1);
    if (!g_v.hwnd) return changed;
    if (g_v.mode == MODE_URL_VIDEO || g_v.url_stop_pending || g_v.morph_state != 0) {
        return changed;
    }
    if (g_v.mode == MODE_MUSIC) {
        if (changed) PostMessageW(g_v.hwnd, WM_APP_MUSIC_REDRAW, 0, 0);
        PostMessageW(g_v.hwnd, WM_APP_SMTC_SYNC, 0, 0);
    }
    return changed;
}

extern "C" void video_on_connecting(void) {
    if (g_v.hwnd) {
        InterlockedExchange(&g_v.mode, MODE_URL_VIDEO);
        PostMessageW(g_v.hwnd, WM_APP_CONNECTING, 0, 0);
    }
}
extern "C" void video_on_music_coverart(const uint8_t *bytes, int len) {
    music_ui_set_coverart(bytes, len);
    smtc_set_music_coverart(bytes, len);
    if (bytes && len > 0) InterlockedExchange(&g_v.music_has_art, 1);
    if (!g_v.hwnd) return;
    if (g_v.mode == MODE_URL_VIDEO || g_v.url_stop_pending || g_v.morph_state != 0) {
        return;
    }
    if (g_v.mode == MODE_MUSIC) {
        PostMessageW(g_v.hwnd, WM_APP_MUSIC_REDRAW, 0, 0);
        PostMessageW(g_v.hwnd, WM_APP_SMTC_SYNC, 0, 0);
    }
}

extern "C" void video_on_music_progress(uint32_t start, uint32_t curr, uint32_t end) {
    music_ui_set_progress(start, curr, end);
    if (!g_v.hwnd) return;
    if (g_v.mode == MODE_MUSIC) {
        PostMessageW(g_v.hwnd, WM_APP_MUSIC_REDRAW, 0, 0);
    }
}

extern "C" void video_on_music_volume(float frac) {
    music_ui_set_volume_frac(frac);
    if (g_v.hwnd && g_v.mode == MODE_MUSIC) {
        PostMessageW(g_v.hwnd, WM_APP_MUSIC_REDRAW, 0, 0);
    }
}

extern "C" void video_on_music_volume_local(float frac) {
    music_ui_set_local_volume_frac(frac);
    if (g_v.hwnd && g_v.mode == MODE_MUSIC) {
        PostMessageW(g_v.hwnd, WM_APP_MUSIC_REDRAW, 0, 0);
    }
}

extern "C" void video_on_iphone_volume_report(float frac) {
    music_ui_report_iphone_volume(frac);
}

extern "C" int video_is_idle(void) {
    return (g_v.mode == MODE_IDLE && !g_v.url_stop_pending && g_v.morph_state == 0) ? 1 : 0;
}

extern "C" int video_wants_music_wakeup(void) {
    return (g_v.mode == MODE_IDLE || g_v.url_stop_pending || g_v.morph_state == 1 || g_v.morph_state == 4) ? 1 : 0;
}

extern "C" void video_on_music_paused(void) {
    music_ui_set_playing_state(0, 0);
    g_v.smtc_music_play_override = 0;
    g_v.smtc_override_until_ms = GetTickCount64() + 1200;
    if (g_v.hwnd && g_v.mode == MODE_MUSIC) {
        PostMessageW(g_v.hwnd, WM_APP_MUSIC_REDRAW, 0, 0);
        PostMessageW(g_v.hwnd, WM_APP_SMTC_SYNC, 0, 0);
    }
}

extern "C" void video_on_music_resumed(void) {
    music_ui_set_playing_state(1, 0);
    g_v.smtc_music_play_override = 1;
    g_v.smtc_override_until_ms = GetTickCount64() + 1200;
    if (!g_v.hwnd) return;
    if (g_v.mode == MODE_URL_VIDEO || g_v.url_stop_pending || g_v.morph_state != 0) {
        g_v.morph_to_music = 1;
        if (g_v.morph_state == 4) {
            PostMessageW(g_v.hwnd, WM_APP_MUSIC_REDRAW, 0, 0);
        }
        return;
    }
    if (g_v.mode == MODE_IDLE && music_ui_has_content(NULL, NULL)) {
        InterlockedCompareExchange(&g_v.mode, MODE_MUSIC, MODE_IDLE);
    }
    if (g_v.mode == MODE_MUSIC) {
        PostMessageW(g_v.hwnd, WM_APP_MUSIC_REDRAW, 0, 0);
        PostMessageW(g_v.hwnd, WM_APP_SMTC_SYNC, 0, 0);
    }
}

extern "C" void video_flush_decoder(void) {
    if (!g_v.locks_ready) return;
    EnterCriticalSection(&g_v.dec_lock);
    if (g_v.codec_ctx) avcodec_flush_buffers(g_v.codec_ctx);
    LeaveCriticalSection(&g_v.dec_lock);
}

extern "C" void video_on_disconnect(void) {
    InterlockedExchange(&g_v.mode, MODE_IDLE);
    video_flush_decoder();
    music_ui_clear();
    if (g_v.hwnd) {
        PostMessageW(g_v.hwnd, WM_APP_HIDE, 0, 0);
    }
}

extern "C" void video_destroy(void) {
    if (g_v.hwnd) {
        PostMessageW(g_v.hwnd, WM_APP_QUIT, 0, 0);
    }
    if (g_v.ui_thread) {
        WaitForSingleObject(g_v.ui_thread, 3000);
        CloseHandle(g_v.ui_thread);
        g_v.ui_thread = NULL;
    }
    if (g_v.ui_ready_ev) {
        CloseHandle(g_v.ui_ready_ev);
        g_v.ui_ready_ev = NULL;
    }
    if (g_v.sws_ctx) { sws_freeContext(g_v.sws_ctx); g_v.sws_ctx = NULL; }
    if (g_v.av_pkt) { av_packet_free(&g_v.av_pkt); }
    if (g_v.av_frame) { av_frame_free(&g_v.av_frame); }
    if (g_v.codec_ctx) { avcodec_free_context(&g_v.codec_ctx); }
    free(g_v.bgra_buf);
    g_v.bgra_buf = NULL;
    music_ui_destroy();
    if (g_v.locks_ready) {
        DeleteCriticalSection(&g_v.frame_lock);
        DeleteCriticalSection(&g_v.dec_lock);
        g_v.locks_ready = 0;
    }
}

'@

# ----------------------------------------------------------
# 10) src/main.cpp
# ----------------------------------------------------------
$mainCpp = @'
#define _WIN32_WINNT 0x0600
#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
#include <windows.h>

#include <stdio.h>
#include <stdlib.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
#include <math.h>
#include <type_traits>

extern "C" {
#include "raop.h"
#include "dnssd.h"
#include "stream.h"
#include "logger.h"
}

#include "config.h"
#include "dacp_client.h"
#include "video_d3d11.h"
#include "music_ui.h"
#include "url_player.h"
#include "audio_wasapi.h"

static volatile LONG g_keep_running = 1;
static volatile LONG g_disconnect_session_req = 0;
static volatile LONG g_vol_restore_pending = 0;
static volatile LONG g_vol_restore_sent = 0;
static volatile LONG g_ios_vol_known = 0;
static volatile LONG g_ios_vol_milli = 1000;
static ULONGLONG g_dacp_ready_since_ms = 0;
static ULONGLONG g_vol_restore_deadline_ms = 0;
static ULONGLONG g_conn_start_ms = 0;
static ULONGLONG g_vol_restore_next_try_ms = 0;
static int g_vol_restore_attempts = 0;
static void on_session_close_requested(void) { InterlockedExchange(&g_disconnect_session_req, 1); }
static volatile LONG g_audio_paused_ui = 0;
static volatile LONG g_connected = 0;
static volatile LONG g_conn_count = 0;
static volatile LONG g_url_orphan_ticks = 0;
static volatile LONG g_vol_probe_sent = 0;
static volatile LONG g_audio_flushes = 0;
static ULONGLONG g_last_flush_ms = 0;
static unsigned long g_video_frames = 0;
static unsigned long g_audio_packets = 0;
static int g_idle_audio_pkts = 0;
static ULONGLONG g_idle_audio_last_ms = 0;
static raop_t *g_raop = NULL;
static AirPlayConfig g_cfg;
static char g_cfg_path[MAX_PATH] = {0};
static char g_log_path[MAX_PATH] = {0};
static FILE *g_log_fp = NULL;
static CRITICAL_SECTION g_log_lock;
static int g_log_lock_ready = 0;

static void diag_log(const char *tag, const char *fmt, ...) {
    SYSTEMTIME st;
    GetLocalTime(&st);
    char msg[1024];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(msg, sizeof(msg), fmt, ap);
    va_end(ap);

    if (g_log_lock_ready) EnterCriticalSection(&g_log_lock);
    printf("[%02u:%02u:%02u.%03u][%s] %s\n",
           st.wHour, st.wMinute, st.wSecond, st.wMilliseconds, tag, msg);
    fflush(stdout);
    if (g_log_fp) {
        fprintf(g_log_fp, "[%02u:%02u:%02u.%03u][%s] %s\n",
                st.wHour, st.wMinute, st.wSecond, st.wMilliseconds, tag, msg);
        fflush(g_log_fp);
    }
    if (g_log_lock_ready) LeaveCriticalSection(&g_log_lock);
}

extern "C" void airplay_diag_udp(const char *tag, int err, unsigned long long sock) {
    diag_log(tag, "recvfrom WSAError=%d (sock=%llu)", err, sock);
}

extern "C" void airplay_diag_url(const char *msg) {
    if (msg) diag_log("URL-VIDEO", "%s", msg);
}

static void enable_per_monitor_dpi(void) {
    typedef BOOL (WINAPI *SetDpiCtxFn)(HANDLE);
    HMODULE u32 = GetModuleHandleW(L"user32.dll");
    if (u32) {
        SetDpiCtxFn fn = (SetDpiCtxFn)GetProcAddress(u32, "SetProcessDpiAwarenessContext");
        if (fn) {
            fn((HANDLE)(intptr_t)-4);
            return;
        }
    }
    SetProcessDPIAware();
}

static void apply_raop_plist(raop_t *raop, const AirPlayConfig *cfg) {
    if (!raop || !cfg) return;
    int w = 2560, h = 1440, fps = 60;
    config_resolve_video(cfg, &w, &h, &fps);
    raop_set_plist(raop, "width", w);
    raop_set_plist(raop, "height", h);
    raop_set_plist(raop, "refreshRate", fps);
    raop_set_plist(raop, "maxFPS", fps);
}

static void on_ui_config_changed(const AirPlayConfig *new_cfg) {
    if (!new_cfg) return;
    if (new_cfg->volume_pct != g_cfg.volume_pct) { InterlockedExchange(&g_vol_restore_pending, 0); InterlockedExchange(&g_vol_restore_sent, 0); }
    g_cfg = *new_cfg;
    config_save(g_cfg_path, &g_cfg);
    video_apply_config(&g_cfg);
    audio_set_max_latency_ms(g_cfg.audio_buffer_ms);
    apply_raop_plist(g_raop, &g_cfg);

    int w = 0, h = 0, fps = 0;
    config_resolve_video(&g_cfg, &w, &h, &fps);
    printf("[CONFIG] Actualizado: preset=%s (%dx%d @ %dfps) | vsync=%d | lock_aspect=%d | audio=%dms\n",
           g_cfg.preset, w, h, fps, g_cfg.vsync, g_cfg.lock_aspect, g_cfg.audio_buffer_ms);
    fflush(stdout);
}

static void on_exit_requested(void) {
    InterlockedExchange(&g_keep_running, 0);
}

static void parse_dmap_tags(const uint8_t *buf, int len, char *title, size_t tcap, char *artist, size_t acap, char *album, size_t alcap) {
    int pos = 0;
    while (pos + 8 <= len) {
        const char *tag = (const char *)(buf + pos);
        uint32_t vlen = ((uint32_t)buf[pos + 4] << 24) |
                        ((uint32_t)buf[pos + 5] << 16) |
                        ((uint32_t)buf[pos + 6] << 8)  |
                        ((uint32_t)buf[pos + 7]);
        pos += 8;
        if (vlen > (uint32_t)(len - pos)) break;

        if (memcmp(tag, "mlit", 4) == 0) {
            parse_dmap_tags(buf + pos, (int)vlen, title, tcap, artist, acap, album, alcap);
        } else if (memcmp(tag, "minm", 4) == 0 && vlen > 0) {
            size_t n = (vlen < tcap - 1) ? vlen : (tcap - 1);
            memcpy(title, buf + pos, n);
            title[n] = '\0';
        } else if (memcmp(tag, "asar", 4) == 0 && vlen > 0) {
            size_t n = (vlen < acap - 1) ? vlen : (acap - 1);
            memcpy(artist, buf + pos, n);
            artist[n] = '\0';
        } else if (memcmp(tag, "asal", 4) == 0 && vlen > 0) {
            size_t n = (vlen < alcap - 1) ? vlen : (alcap - 1);
            memcpy(album, buf + pos, n);
            album[n] = '\0';
        }
        pos += (int)vlen;
    }
}

static void on_audio_metadata(void *cls, const void *buffer, int buflen) {
    (void)cls;
    if (!buffer || buflen <= 0) return;
    char title[256] = {0};
    char artist[256] = {0};
    char album[256] = {0};
    parse_dmap_tags((const uint8_t *)buffer, buflen, title, sizeof(title), artist, sizeof(artist), album, sizeof(album));
    if (title[0] || artist[0] || album[0]) {
        /* Solo imprime en consola cuando cambia la pista (elimina spam repetido) */
        if (video_on_music_metadata(title, artist, album)) {
            diag_log("MUSICA", "%s - %s (%s)", artist[0] ? artist : "?", title[0] ? title : "?", album);
        }
    }
}

static void on_audio_coverart(void *cls, const void *buffer, int buflen) {
    (void)cls;
    if (buffer && buflen > 0) {
        video_on_music_coverart((const uint8_t *)buffer, buflen);
    } else {
        video_on_music_coverart(NULL, 0);
    }
}

static void on_audio_progress_ptr(void *cls, uint32_t *start, uint32_t *curr, uint32_t *end) {
    (void)cls;
    if (start && curr && end) {
        static uint32_t s_last_s = 0, s_last_e = 0;
        if (*start != s_last_s || *end != s_last_e) {
            s_last_s = *start;
            s_last_e = *end;
            uint32_t span = *end - *start;
            uint32_t rel = *curr - *start;
            diag_log("MUSICA", "Progreso recibido: %.1fs / %.1fs",
                     (span > 0 && rel <= span + 220500u) ? ((double)rel / 44100.0) : 0.0,
                     (double)span / 44100.0);
        }
        video_on_music_progress(*start, *curr, *end);
    }
}

static void on_audio_progress_val(void *cls, uint32_t start, uint32_t curr, uint32_t end) {
    (void)cls;
    video_on_music_progress(start, curr, end);
}

template <typename T>
static auto bind_audio_progress(T &o, int) -> decltype(o.audio_set_progress = &on_audio_progress_ptr, void()) {
    o.audio_set_progress = &on_audio_progress_ptr;
}

template <typename T>
static auto bind_audio_progress(T &o, long) -> decltype(o.audio_set_progress = &on_audio_progress_val, void()) {
    o.audio_set_progress = &on_audio_progress_val;
}

static void bind_audio_progress(...) {}

static void on_export_dacp(void *cls, const char *active_remote, const char *dacp_id) {
    (void)cls;
    if (active_remote && dacp_id) {
        diag_log("DACP", "Credenciales recibidas (id=%s)", dacp_id);
        dacp_set_credentials(active_remote, dacp_id);
    }
}

template <typename T>
static auto bind_export_dacp(T &o, int) -> decltype(o.export_dacp = &on_export_dacp, void()) {
    o.export_dacp = &on_export_dacp;
}

template <typename T>
static void bind_export_dacp(T &, long) {}

template <typename... Args>
static void on_video_reset_flush(void *cls, Args...) {
    (void)cls;
    video_flush_decoder();
}

template <typename... Args>
static void bind_video_reset_impl(void (*&slot)(void *, Args...)) {
    slot = &on_video_reset_flush<Args...>;
}

template <typename T>
static auto try_bind_video_reset_flush(T &o, int) -> decltype(bind_video_reset_impl(o.video_reset), void()) {
    bind_video_reset_impl(o.video_reset);
}

template <typename T>
static void try_bind_video_reset_flush(T &, long) {}

template <typename... Args>
static void on_conn_reset_log(void *cls, Args...) {
    (void)cls;
    diag_log("CB", "UxPlay invoco conn_reset()");
}

template <typename... Args>
static void bind_conn_reset_log_impl(void (*&slot)(void *, Args...)) {
    slot = &on_conn_reset_log<Args...>;
}

template <typename T>
static auto try_bind_conn_reset_log(T &o, int) -> decltype(bind_conn_reset_log_impl(o.conn_reset), void()) {
    bind_conn_reset_log_impl(o.conn_reset);
}

template <typename T>
static void try_bind_conn_reset_log(T &, long) {}

template <typename... Args>
static void on_conn_teardown_log(void *cls, Args...) {
    (void)cls;
    diag_log("CB", "UxPlay invoco conn_teardown()");
    audio_flush_buffer();
}

template <typename... Args>
static void bind_conn_teardown_log_impl(void (*&slot)(void *, Args...)) {
    slot = &on_conn_teardown_log<Args...>;
}

template <typename T>
static auto try_bind_conn_teardown_log(T &o, int) -> decltype(bind_conn_teardown_log_impl(o.conn_teardown), void()) {
    bind_conn_teardown_log_impl(o.conn_teardown);
}

template <typename T>
static void try_bind_conn_teardown_log(T &, long) {}

template <typename R, typename... Args>
static R noop_cb(Args...) {
    if constexpr (std::is_same_v<R, void>) {
        return;
    } else if constexpr (std::is_same_v<R, bool>) {
        return true;
    } else {
        return R{};
    }
}

template <typename R, typename... Args>
static void bind_noop(R (*&slot)(Args...)) {
    if (!slot) slot = &noop_cb<R, Args...>;
}

static intptr_t generic_fallback_cb(void) {
    return 0;
}

#define DEF_OPTIONAL_BINDER(field) \
    template <typename T> \
    static auto try_bind_##field(T &o, int) -> decltype(bind_noop(o.field), void()) { bind_noop(o.field); } \
    template <typename T> \
    static void try_bind_##field(T &, long) {}

DEF_OPTIONAL_BINDER(conn_feedback)
DEF_OPTIONAL_BINDER(conn_reset)
DEF_OPTIONAL_BINDER(conn_teardown)
DEF_OPTIONAL_BINDER(video_reset)
DEF_OPTIONAL_BINDER(video_pause)
DEF_OPTIONAL_BINDER(video_resume)
DEF_OPTIONAL_BINDER(video_report_size)
DEF_OPTIONAL_BINDER(video_set_codec)
DEF_OPTIONAL_BINDER(audio_stop_coverart_rendering)
DEF_OPTIONAL_BINDER(audio_set_client_volume)
DEF_OPTIONAL_BINDER(audio_get_format)
DEF_OPTIONAL_BINDER(report_client_request)
DEF_OPTIONAL_BINDER(display_pin)
DEF_OPTIONAL_BINDER(register_client)
DEF_OPTIONAL_BINDER(check_register)

static LONG WINAPI on_unhandled_crash(EXCEPTION_POINTERS *ep) {
    void *addr = ep ? ep->ExceptionRecord->ExceptionAddress : NULL;
    DWORD code = ep ? ep->ExceptionRecord->ExceptionCode : 0;
    HMODULE hm = NULL;
    char mod_name[MAX_PATH] = "(desconocido)";
    unsigned long long rva = 0;
    if (addr && GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                                   (LPCSTR)addr, &hm) && hm) {
        GetModuleFileNameA(hm, mod_name, MAX_PATH);
        rva = (unsigned long long)((uintptr_t)addr - (uintptr_t)hm);
    }
    diag_log("CRASH", "Excepcion 0x%08lX en %p (modulo=%s +0x%llX)", (unsigned long)code, addr, mod_name, rva);
    return EXCEPTION_EXECUTE_HANDLER;
}

static BOOL WINAPI on_ctrl_c(DWORD ctrl_type) {
    if (ctrl_type == CTRL_C_EVENT || ctrl_type == CTRL_CLOSE_EVENT || ctrl_type == CTRL_BREAK_EVENT) {
        InterlockedExchange(&g_keep_running, 0);
        return TRUE;
    }
    return FALSE;
}

static void on_log(void *cls, int level, const char *msg) {
    (void)cls;
    if (!msg) return;
    if (strstr(msg, "#EXTM3U") || strstr(msg, "FCUP Response data") ||
        strstr(msg, "playbackErrorLog") || strstr(msg, "errorCode") ||
        strstr(msg, "New AirPlay connection: stopping RAOP")) return;
    if (!msg) return;
    if (level <= LOGGER_WARNING ||
        strstr(msg, "SETUP") != NULL ||
        strstr(msg, "FLUSH") != NULL ||
        strstr(msg, "TEARDOWN") != NULL ||
        strstr(msg, "RECORD") != NULL ||
        strstr(msg, "starting") != NULL ||
        strstr(msg, "stopping") != NULL ||
        strstr(msg, "exiting") != NULL ||
        strstr(msg, "rejecting") != NULL ||
        strstr(msg, "lost") != NULL ||
        strstr(msg, "reset") != NULL ||
        strstr(msg, "timeout") != NULL ||
        strstr(msg, "failed") != NULL ||
        strstr(msg, "error") != NULL ||
        strstr(msg, "Error") != NULL ||
        strstr(msg, "/scrub") != NULL ||
        strstr(msg, "/rate") != NULL ||
        strstr(msg, "/stop") != NULL ||
        strstr(msg, "Handling request POST with URL /play") != NULL ||
        strstr(msg, "Unsupported HLS") != NULL) {
        diag_log("UxPlay", "%s", msg);
    }
}

static void on_dacp_vol_queried(int vol_pct) {
    if (vol_pct < 0 || vol_pct > 100) return;
    float f = (float)vol_pct / 100.0f;
    InterlockedExchange(&g_ios_vol_milli, (LONG)lround(f * 1000.0f));
    InterlockedExchange(&g_ios_vol_known, 1);
    video_on_iphone_volume_report(f);
    diag_log("VOL", "Volumen actual del iPhone consultado via DACP: %d%%", vol_pct);
}

static void on_conn_init(void *cls) {
    (void)cls;
    InterlockedExchange(&g_url_orphan_ticks, 0);
    LONG cnt = InterlockedIncrement(&g_conn_count);
    if (cnt > 1 || url_player_is_active()) {
        diag_log("CONEXION", "Conexion secundaria AirPlay abierta (activas=%ld)", cnt);
        return;
    }
    g_video_frames = 0;
    g_audio_packets = 0;
    g_idle_audio_pkts = 0;
    g_idle_audio_last_ms = 0;
    InterlockedExchange(&g_audio_paused_ui, 0);
    InterlockedExchange(&g_connected, 1);
    InterlockedExchange(&g_vol_restore_pending, 1);
    InterlockedExchange(&g_vol_restore_sent, 0);
    InterlockedExchange(&g_vol_probe_sent, 0);
    InterlockedExchange(&g_ios_vol_known, 0);
    InterlockedExchange(&g_ios_vol_milli, 1000);
    g_conn_start_ms = GetTickCount64();
    g_dacp_ready_since_ms = 0;
    g_vol_restore_attempts = 0;
    g_vol_restore_next_try_ms = 0;
    g_vol_restore_deadline_ms = g_conn_start_ms + 9000;
    float saved_v = (float)g_cfg.volume_pct / 100.0f;
    audio_set_volume_linear(saved_v);
    video_on_music_volume_local(saved_v);
    diag_log("CONEXION", "Dispositivo AirPlay conectado (restaurando volumen=%d%%)", g_cfg.volume_pct);
}

static void on_conn_destroy(void *cls) {
    (void)cls;
    LONG rem = InterlockedDecrement(&g_conn_count);
    if (rem < 0) {
        InterlockedExchange(&g_conn_count, 0);
        rem = 0;
    }
    if (url_player_is_active() || rem > 0) {
        diag_log("CONEXION", "Conexion secundaria cerrada (restantes=%ld, url_activo=%d)", rem, url_player_is_active());
        return;
    }
    diag_log("CONEXION", "Dispositivo desconectado (frames=%lu, audio=%lu)",
             g_video_frames, g_audio_packets);
    InterlockedExchange(&g_connected, 0);
    InterlockedExchange(&g_vol_restore_pending, 0);
    InterlockedExchange(&g_vol_restore_sent, 0);
    InterlockedExchange(&g_vol_probe_sent, 0);
    g_dacp_ready_since_ms = 0;
    g_idle_audio_pkts = 0;
    InterlockedExchange(&g_audio_paused_ui, 0);
    dacp_clear();
    video_on_disconnect();
    audio_flush_buffer();
}

static raop_t *g_url_raop = NULL;

static void on_url_video_eos(void) {
    diag_log("URL-VIDEO", "Fin de reproduccion (EOS), cerrando limpio via /playback-info");
    video_on_url_stopped();
}

static void on_url_video_play(void *cls, const char *location, const float start_position) {
    (void)cls;
    if (!location || !location[0]) {
        diag_log("URL-VIDEO", "Esquema no soportado por AirPlay 1 (ej. anuncio video://), cierre limpio sin desconectar");
        url_player_play("", -1.0f);
        return;
    }
    g_video_frames = 0;
    g_idle_audio_pkts = 0;
    diag_log("URL-VIDEO", "Solicitud /play (inicio=%.2fs): %s", start_position, location);
    url_player_play(location, start_position);
}

static void on_url_video_scrub(void *cls, const float position) {
    (void)cls;
    url_player_scrub(position);
}

static void on_url_video_rate(void *cls, const float rate) {
    (void)cls;
    url_player_set_rate(rate);
}

static void on_url_video_stop(void *cls) {
    (void)cls;
    diag_log("URL-VIDEO", "Solicitud /stop desde el iPhone");
    url_player_stop();
}

static void on_url_video_playback_info(void *cls, playback_info_t *info) {
    (void)cls;
    InterlockedExchange(&g_url_orphan_ticks, 0);
    if (!info) return;
    double dur = 0.0, pos = 0.0;
    float rate = 0.0f;
    int ready = 0, finished = 0;
    url_player_get_playback_info(&dur, &pos, &rate, &ready, &finished);
    if (finished) {
        info->duration = -1.0;
        info->position = -1.0;
        return;
    }
    if (!ready) {
        info->duration = 0.0;
        info->position = -1.0;
        return;
    }
    info->duration = (dur > 0.0) ? dur : 0.0;
    info->position = (pos >= 0.0) ? pos : 0.0;
    info->seek_start = 0.0;
    info->seek_duration = info->duration;
    info->rate = rate;
    info->ready_to_play = true;
    info->playback_buffer_empty = false;
    info->playback_buffer_full = true;
    info->playback_likely_to_keep_up = true;
}

static float on_url_video_playlist_remove(void *cls) {
    (void)cls;
    return url_player_playlist_remove();
}

static volatile LONG g_hls_shutdown_ack = 0;

static void on_video_reset_v173(void *cls, reset_type_t reset_type) {
    (void)cls;
    diag_log("CB", "UxPlay invoco video_reset(type=%d)", (int)reset_type);
    if (reset_type == RESET_TYPE_HLS_SHUTDOWN) {
        InterlockedExchange(&g_hls_shutdown_ack, 1);
    }
    if (reset_type == RESET_TYPE_HLS_SHUTDOWN ||
        reset_type == RESET_TYPE_HLS_EOS ||
        reset_type == RESET_TYPE_NOHOLD) {
        url_player_stop();
    }
    video_flush_decoder();
}

static int on_video_set_codec(void *cls, video_codec_t codec) {
    (void)cls;
    return video_set_codec_mode(codec == VIDEO_CODEC_H265 ? 1 : 0);
}

static void on_video_process(void *cls, raop_ntp_t *ntp, video_decode_struct *data) {
    (void)cls; (void)ntp;
    if (!data || !data->data || data->data_len <= 0 || data->data[0] == 1) return;
    if (url_player_is_active()) url_player_stop();
    g_video_frames++;
    if (g_video_frames == 1) {
        printf("[VIDEO] Primer frame recibido (%d bytes), abriendo ventana Direct3D 11...\n", data->data_len);
        fflush(stdout);
    }
    video_feed_h264(data->data, data->data_len);
}

static void on_audio_process(void *cls, raop_ntp_t *ntp, audio_decode_struct *data) {
    if (url_player_is_active()) url_player_stop();
    (void)cls; (void)ntp;
    if (!data || !data->data || data->data_len <= 0) return;
    g_audio_packets++;
    if (g_audio_packets == 1) {
        printf("[AUDIO] Primer paquete recibido (%d bytes, ct=%u)\n", data->data_len, (unsigned)data->ct);
        fflush(stdout);
    }
    if (g_video_frames == 0 && video_wants_music_wakeup() && !g_disconnect_session_req) {
        ULONGLONG now_a = GetTickCount64();
        if (now_a - g_idle_audio_last_ms > 500) g_idle_audio_pkts = 0;
        g_idle_audio_last_ms = now_a;
        g_idle_audio_pkts++;
        if (g_idle_audio_pkts >= 6) {
            g_idle_audio_pkts = 0;
            video_notify_audio_active();
        }
    } else {
        g_idle_audio_pkts = 0;
    }
    if (InterlockedCompareExchange(&g_audio_paused_ui, 0, 1) == 1) {
        if (g_last_flush_ms != 0) {
            ULONGLONG dt_f = GetTickCount64() - g_last_flush_ms;
            g_last_flush_ms = 0;
            diag_log("AUDIO", "Nuevo audio recibido tras flush (+%lu ms)", (unsigned long)dt_f);
        }
        video_on_music_resumed();
    }
    audio_feed_packet(data->data, data->data_len, data->ct);
}

static void on_audio_flush(void *cls) {
    (void)cls;
    LONG n = InterlockedIncrement(&g_audio_flushes);
    g_last_flush_ms = GetTickCount64();
    diag_log("AUDIO", "on_audio_flush (#%ld)", n);
    g_idle_audio_pkts = 0;
    audio_flush_buffer();
    InterlockedExchange(&g_audio_paused_ui, 1);
    video_on_music_paused();
}

static void on_video_flush(void *cls) {
    (void)cls;
    video_flush_decoder();
}

static double on_audio_set_client_volume(void *cls) {
    (void)cls;
    if (g_cfg.volume_pct <= 0) {
        diag_log("VOL", "Reportando initialVolume al iPhone: -144.00 dB (0%%)");
        return -144.0;
    }
    double db = ((double)g_cfg.volume_pct / 100.0) * 30.0 - 30.0;
    if (db < -30.0) db = -30.0;
    if (db > 0.0) db = 0.0;
    diag_log("VOL", "Reportando initialVolume al iPhone: %.2f dB (%d%%)", db, g_cfg.volume_pct);
    return db;
}

static void on_audio_volume(void *cls, float volume) {
    (void)cls;
    float ios_f = (volume <= -140.0f) ? 0.0f : ((volume + 30.0f) / 30.0f);
    if (ios_f < 0.0f) ios_f = 0.0f;
    if (ios_f > 1.0f) ios_f = 1.0f;
    LONG new_milli = (LONG)lround(ios_f * 1000.0f);
    int was_known = (int)g_ios_vol_known;
    LONG prev_milli = g_ios_vol_milli;
    InterlockedExchange(&g_ios_vol_milli, new_milli);
    InterlockedExchange(&g_ios_vol_known, 1);

    video_on_iphone_volume_report(ios_f);

    /* Ignorar paquetes residuales fuera de conexion (evita pisar airplay.cfg con 100% al desconectar) */
    if (!g_connected) return;

    ULONGLONG since_conn = GetTickCount64() - g_conn_start_ms;
    if (g_vol_restore_pending && !g_vol_restore_sent && since_conn > 2200 &&
        was_known && labs(new_milli - prev_milli) >= 35) {
        diag_log("VOL", "Cambio manual en iPhone durante espera; cancelando restauracion");
        InterlockedExchange(&g_vol_restore_pending, 0);
    }

    if (g_vol_restore_pending) {
        float saved_f = (float)g_cfg.volume_pct / 100.0f;
        audio_set_volume_linear(saved_f);
        video_on_music_volume_local(saved_f);
        return;
    }
    if (dacp_is_volume_busy()) return;
    audio_set_volume_db(volume);
    float nf = audio_get_volume_linear();
    video_on_music_volume(nf);
    int pct = (int)lround(nf * 100.0f);
    if (since_conn >= 1200 && pct != g_cfg.volume_pct) {
        g_cfg.volume_pct = pct;
        config_save(g_cfg_path, &g_cfg);
        video_apply_config(&g_cfg);
    }
}

static void get_hw_mac(char hw_addr[6]) {
    unsigned char fallback[6] = { 0x02, 0x41, 0x49, 0x52, 0x50, 0x31 };
    memcpy(hw_addr, fallback, 6);

    ULONG buflen = 16384;
    PIP_ADAPTER_ADDRESSES addrs = (PIP_ADAPTER_ADDRESSES)malloc(buflen);
    if (!addrs) return;
    if (GetAdaptersAddresses(AF_INET, 0, NULL, addrs, &buflen) == ERROR_BUFFER_OVERFLOW) {
        free(addrs);
        addrs = (PIP_ADAPTER_ADDRESSES)malloc(buflen);
        if (!addrs) return;
    }
    if (GetAdaptersAddresses(AF_INET, 0, NULL, addrs, &buflen) == NO_ERROR) {
        for (PIP_ADAPTER_ADDRESSES a = addrs; a; a = a->Next) {
            if (a->OperStatus != IfOperStatusUp) continue;
            if (a->IfType == IF_TYPE_SOFTWARE_LOOPBACK || a->IfType == IF_TYPE_TUNNEL) continue;
            if (a->PhysicalAddressLength == 6) {
                memcpy(hw_addr, a->PhysicalAddress, 6);
                break;
            }
        }
    }
    free(addrs);
}

int main(int argc, char *argv[]) {
    enable_per_monitor_dpi();
    SetUnhandledExceptionFilter(on_unhandled_crash);

    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) {
        fprintf(stderr, "Error al iniciar Winsock2.\n");
        return 1;
    }

    SetConsoleCtrlHandler(on_ctrl_c, TRUE);

    char server_name[128] = {0};
    const char *custom_cfg = NULL;
    for (int i = 1; i + 1 < argc; i++) {
        if (strcmp(argv[i], "--name") == 0) {
            snprintf(server_name, sizeof(server_name), "%s", argv[++i]);
        } else if (strcmp(argv[i], "--config") == 0) {
            custom_cfg = argv[++i];
        }
    }
    if (server_name[0] == '\0') {
        wchar_t wname[128] = {0};
        DWORD wsz = (DWORD)(sizeof(wname) / sizeof(wname[0]));
        if (!GetComputerNameExW(ComputerNameDnsHostname, wname, &wsz) || wname[0] == L'\0') {
            wsz = (DWORD)(sizeof(wname) / sizeof(wname[0]));
            GetComputerNameExW(ComputerNamePhysicalDnsHostname, wname, &wsz);
        }
        if (wname[0] != L'\0') {
            WideCharToMultiByte(CP_UTF8, 0, wname, -1, server_name, (int)sizeof(server_name), NULL, NULL);
        }
        if (server_name[0] == '\0') {
            DWORD sz = sizeof(server_name);
            if (!GetComputerNameA(server_name, &sz)) {
                snprintf(server_name, sizeof(server_name), "AirPlay-PC");
            }
        }
    }

    config_init_path(custom_cfg, g_cfg_path, (int)sizeof(g_cfg_path));
    config_load_or_create(g_cfg_path, &g_cfg);

    InitializeCriticalSection(&g_log_lock);
    g_log_lock_ready = 1;
    snprintf(g_log_path, sizeof(g_log_path), "%s", g_cfg_path);
    char *slash_log = strrchr(g_log_path, '\\');
    if (slash_log) snprintf(slash_log + 1, sizeof(g_log_path) - (size_t)(slash_log + 1 - g_log_path), "airplay_debug.log");
    else snprintf(g_log_path, sizeof(g_log_path), "airplay_debug.log");
    g_log_fp = fopen(g_log_path, "wb");
    diag_log("INIT", "Log diagnostico activo en %s", g_log_path);

    int cfg_w = 0, cfg_h = 0, cfg_fps = 0;
    config_resolve_video(&g_cfg, &cfg_w, &cfg_h, &cfg_fps);

    char hw_addr[6];
    get_hw_mac(hw_addr);

    char device_id[32];
    snprintf(device_id, sizeof(device_id), "%02X:%02X:%02X:%02X:%02X:%02X",
             (unsigned char)hw_addr[0], (unsigned char)hw_addr[1], (unsigned char)hw_addr[2],
             (unsigned char)hw_addr[3], (unsigned char)hw_addr[4], (unsigned char)hw_addr[5]);

    char keyfile[MAX_PATH + 64] = {0};
    snprintf(keyfile, sizeof(keyfile), "%s", g_cfg_path);
    char *slash_key = strrchr(keyfile, '\\');
    if (slash_key) snprintf(slash_key + 1, sizeof(keyfile) - (size_t)(slash_key + 1 - keyfile), "airplay_key.pem");
    else snprintf(keyfile, sizeof(keyfile), "airplay_key.pem");

    printf("===================================================\n");
    printf(" AirPlayReceiver - AirPlay + Apple Music + Video\n");
    printf("===================================================\n");
    printf("Nombre visible: %s\n", server_name);
    printf("Configuracion:  %s\n", g_cfg_path);
    printf("Calidad activa: preset=%s (%dx%d @ %dfps) | vsync=%d | aspect=%d | audio=%dms\n",
           g_cfg.preset, cfg_w, cfg_h, cfg_fps, g_cfg.vsync, g_cfg.lock_aspect, g_cfg.audio_buffer_ms);
    printf("Atajos musica:  Espacio=Pausa | Izq/Der=Pista | L=Letra | Q=Cola\n");
    fflush(stdout);

    dacp_init();
    dacp_set_vol_step_ack_cb(music_ui_nudge_iphone_vol_step);
    url_player_init(on_url_video_eos);

    if (video_init(server_name, g_cfg_path, &g_cfg, on_ui_config_changed, on_exit_requested) != 0) {
        fprintf(stderr, "Error al iniciar modulo de video Direct3D 11.\n");
        dacp_destroy();
        WSACleanup();
        return 1;
    }
    video_set_session_close_cb(on_session_close_requested);
    if (audio_init(g_cfg.audio_buffer_ms) != 0) {
        fprintf(stderr, "Aviso: no se pudo iniciar audio WASAPI, continuando solo con video.\n");
    }
    {
        float init_v = (float)g_cfg.volume_pct / 100.0f;
        audio_set_volume_linear(init_v);
        video_on_music_volume_local(init_v);
    }

    raop_callbacks_t cbs;
    memset(&cbs, 0, sizeof(cbs));
    cbs.conn_init          = on_conn_init;
    cbs.conn_destroy       = on_conn_destroy;
    cbs.video_process      = on_video_process;
    cbs.audio_process      = on_audio_process;
    cbs.audio_set_client_volume = on_audio_set_client_volume;
    cbs.on_video_play = on_url_video_play;
    cbs.on_video_scrub = on_url_video_scrub;
    cbs.on_video_rate = on_url_video_rate;
    cbs.on_video_stop = on_url_video_stop;
    cbs.on_video_acquire_playback_info = on_url_video_playback_info;
    cbs.on_video_playlist_remove = on_url_video_playlist_remove;
    cbs.audio_flush        = on_audio_flush;
    cbs.video_flush        = on_video_flush;
    cbs.audio_set_volume   = on_audio_volume;
    cbs.audio_set_metadata = on_audio_metadata;
    cbs.audio_set_coverart = on_audio_coverart;

    bind_audio_progress(cbs, 0);
    bind_export_dacp(cbs, 0);

    try_bind_conn_feedback(cbs, 0);
    try_bind_conn_reset_log(cbs, 0);
    try_bind_conn_reset(cbs, 0);
    try_bind_conn_teardown_log(cbs, 0);
    try_bind_conn_teardown(cbs, 0);
    try_bind_video_reset_flush(cbs, 0);
    try_bind_video_reset(cbs, 0);
    cbs.video_reset = on_video_reset_v173;
    try_bind_video_pause(cbs, 0);
    try_bind_video_resume(cbs, 0);
    try_bind_video_report_size(cbs, 0);
    try_bind_video_set_codec(cbs, 0);
    cbs.video_set_codec = on_video_set_codec;
    try_bind_audio_stop_coverart_rendering(cbs, 0);
    try_bind_audio_set_client_volume(cbs, 0);
    try_bind_audio_get_format(cbs, 0);
    try_bind_report_client_request(cbs, 0);
    try_bind_display_pin(cbs, 0);
    try_bind_register_client(cbs, 0);
    try_bind_check_register(cbs, 0);

    uintptr_t *slots = reinterpret_cast<uintptr_t *>(&cbs);
    size_t num_slots = sizeof(cbs) / sizeof(uintptr_t);
    for (size_t i = 1; i < num_slots; i++) {
        if (slots[i] == 0) {
            slots[i] = reinterpret_cast<uintptr_t>(&generic_fallback_cb);
        }
    }

    raop_t *raop = raop_init(&cbs);
    if (!raop) {
        fprintf(stderr, "Error: raop_init devolvio NULL.\n");
        url_player_destroy();
    audio_destroy();
        video_destroy();
        dacp_destroy();
        WSACleanup();
        return 1;
    }
    g_raop = raop;

    g_url_raop = raop;
    raop_set_lang(raop, NULL);
    if (raop_init2(raop, 1, device_id, keyfile) != 0) {
        fprintf(stderr, "Error: raop_init2 fallo.\n");
        raop_destroy(raop);
        audio_destroy();
        video_destroy();
        dacp_destroy();
        WSACleanup();
        return 1;
    }

    raop_set_log_level(raop, LOGGER_DEBUG);
    raop_set_log_callback(raop, on_log, NULL);
    apply_raop_plist(raop, &g_cfg);

    int dnssd_err = 0;
    dnssd_t *dnssd = dnssd_init(server_name, (int)strlen(server_name), hw_addr, 6, &dnssd_err, 0);
    if (!dnssd || dnssd_err != 0) {
        fprintf(stderr, "Error: dnssd_init fallo (%d).\n", dnssd_err);
        raop_destroy(raop);
        audio_destroy();
        video_destroy();
        dacp_destroy();
        WSACleanup();
        return 1;
    }

    raop_set_dnssd(raop, dnssd);

    unsigned short port = 7000;
    dnssd_set_airplay_features(dnssd, 0, 1);  /* AirPlay video URL */
    dnssd_set_airplay_features(dnssd, 4, 1);  /* HLS */
    dnssd_set_airplay_features(dnssd, 32, 0); /* Supports initialVolume */
    dnssd_set_airplay_features(dnssd, 42, 1); /* Soporte Mirroring H.264 + H.265/HEVC */
    raop_set_dnssd(raop, dnssd);

    raop_set_plist(raop, "hls", 1);
    raop_set_plist(raop, "audio_delay_micros", 0);

    if (raop_start_httpd(raop, &port) < 0) {
        fprintf(stderr, "Error: no se pudo iniciar el servidor en puerto %u.\n", (unsigned)port);
        raop_destroy(raop);
        dnssd_destroy(dnssd);
        audio_destroy();
        video_destroy();
        dacp_destroy();
        WSACleanup();
        return 1;
    }
    raop_set_port(raop, port);

    dnssd_register_raop(dnssd, port);
    dnssd_register_airplay(dnssd, port);

    printf("Servidor escuchando en puerto TCP %u (icono activo en la bandeja del sistema).\n\n", (unsigned)port);
    fflush(stdout);

    ULONGLONG last_cfg_poll = GetTickCount64();
    int audio_was_flowing = 0;
    unsigned long prev_rx = 0, prev_dec = 0, prev_pops = 0;
    ULONGLONG pipe_stall_since = 0;
    while (g_keep_running && raop_is_running(raop)) {
        Sleep(200);
        if (video_consume_power_resume()) {
            diag_log("RED", "Reanudacion tras suspension detectada; re-registrando Bonjour/mDNS...");
            Sleep(1500);
            dnssd_unregister_raop(dnssd);
            dnssd_unregister_airplay(dnssd);
            Sleep(150);
            dnssd_register_raop(dnssd, port);
            dnssd_register_airplay(dnssd, port);
            diag_log("RED", "Servicios AirPlay/RAOP re-anunciados en puerto %u.", (unsigned)port);
        }
        if (InterlockedExchange(&g_disconnect_session_req, 0)) {
            diag_log("SESION", "Ventana cerrada: desconectando sesion AirPlay activa...");
            InterlockedExchange(&g_conn_count, 0);
            InterlockedExchange(&g_connected, 0);
            InterlockedExchange(&g_vol_restore_pending, 0);
            dacp_clear();
            audio_flush_buffer();
            if (url_player_is_active()) {
                InterlockedExchange(&g_hls_shutdown_ack, 0);
                url_player_finish_clean();
                for (int w = 0; w < 36 && g_keep_running && !g_hls_shutdown_ack; w++) {
                    Sleep(50);
                }
                if (g_hls_shutdown_ack) {
                    diag_log("SESION", "AirPlay Video detenido limpiamente; soltando ruta RTSP en 600 ms...");
                    Sleep(600);
                }
                url_player_stop();
                raop_remove_hls_connections(raop);
                raop_destroy_airplay_video(raop, -1);
            }
            raop_stop_httpd(raop);
            Sleep(150);
            unsigned short restart_port = port;
            if (raop_start_httpd(raop, &restart_port) != 0) {
                Sleep(250);
                restart_port = port;
                if (raop_start_httpd(raop, &restart_port) != 0) {
                    restart_port = 0;
                    if (raop_start_httpd(raop, &restart_port) == 0) {
                        port = restart_port;
                        dnssd_unregister_raop(dnssd);
                        dnssd_register_raop(dnssd, port);
                    }
                }
            }
            diag_log("SESION", "Sesion cerrada. Receptor listo en puerto %u.", (unsigned)port);
            continue;
        }
                ULONGLONG now = GetTickCount64();

        if (url_player_is_active()) {
            if (g_conn_count <= 0) {
                if (InterlockedIncrement(&g_url_orphan_ticks) >= 5) {
                    diag_log("CONEXION", "iPhone desconectado durante Video URL (activas=0); deteniendo reproduccion...");
                    InterlockedExchange(&g_url_orphan_ticks, 0);
                    InterlockedExchange(&g_connected, 0);
                    InterlockedExchange(&g_vol_restore_pending, 0);
                    InterlockedExchange(&g_vol_restore_sent, 0);
                    InterlockedExchange(&g_vol_probe_sent, 0);
                    g_dacp_ready_since_ms = 0;
                    g_idle_audio_pkts = 0;
                    InterlockedExchange(&g_audio_paused_ui, 0);
                    dacp_clear();
                    url_player_stop();
                    video_on_disconnect();
                    audio_flush_buffer();
                }
            } else {
                InterlockedExchange(&g_url_orphan_ticks, 0);
            }
        } else {
            InterlockedExchange(&g_url_orphan_ticks, 0);
        }

        if (g_connected && g_vol_restore_pending) {
            if (!g_vol_restore_sent) {
                if (dacp_is_ready()) {
                    if (g_dacp_ready_since_ms == 0) g_dacp_ready_since_ms = now;
                    int can_send = dacp_is_resolved() || ((now - g_dacp_ready_since_ms) >= 900);
                    if (!g_ios_vol_known && can_send && !g_vol_probe_sent) {
                        InterlockedExchange(&g_vol_probe_sent, 1);
                        int pdir = (g_cfg.volume_pct < 100) ? -1 : 1;
                        diag_log("VOL", "Consultando volumen real del iPhone via DACP (probe=%+d)...", pdir);
                        dacp_probe_volume_async(pdir, on_dacp_vol_queried);
                    }
                    if (g_ios_vol_known && can_send && now >= g_vol_restore_next_try_ms) {
                        float ios_f = (float)g_ios_vol_milli / 1000.0f;
                        float saved_f = (float)g_cfg.volume_pct / 100.0f;
                        int cur_step = (int)lround(ios_f * 16.0f);
                        int tgt_step = (int)lround(saved_f * 16.0f);
                        int delta = tgt_step - cur_step;
                        if (tgt_step == 0 && cur_step > 0) delta -= 1;
                        if (tgt_step == 16 && cur_step < 16) delta += 1;
                        InterlockedExchange(&g_vol_restore_sent, 1);
                        g_vol_restore_attempts++;
                        g_vol_restore_next_try_ms = now + 1800;
                        if (delta != 0) {
                            diag_log("VOL", "Restaurando volumen iPhone de %d%% a %d%% (%+d pasos DACP, intento %d)",
                                     (int)lround(ios_f * 100.0f), g_cfg.volume_pct, delta, g_vol_restore_attempts);
                            dacp_set_pending_volume_steps(delta);
                        } else {
                            InterlockedExchange(&g_vol_restore_pending, 0);
                        }
                    }
                }
                if (now >= g_vol_restore_deadline_ms) {
                    diag_log("VOL", "DACP no listo tras conectar (ready=%d, resolved=%d, ios_vol=%d); se mantiene volumen local %d%%",
                             dacp_is_ready(), dacp_is_resolved(), (int)g_ios_vol_known, g_cfg.volume_pct);
                    InterlockedExchange(&g_vol_restore_pending, 0);
                }
            } else if (!dacp_is_volume_busy()) {
                if (!dacp_last_vol_ok() && g_vol_restore_attempts < 2 && now < g_vol_restore_deadline_ms) {
                    InterlockedExchange(&g_vol_restore_sent, 0);
                } else {
                    InterlockedExchange(&g_vol_restore_pending, 0);
                }
            }
        }

        if (g_connected) {
            unsigned long rx = 0, dec = 0, pops = 0, whr = 0, age = 0;
            int ring_b = 0, preb = 0, av_err = 0;
            audio_get_diag(&rx, &dec, &pops, &ring_b, &preb, &av_err, &whr, &age);

            if (rx > 0 && age < 500) {
                if (!audio_was_flowing) {
                    audio_was_flowing = 1;
                    diag_log("DIAG-AUDIO", "Flujo activo (rx=%lu dec=%lu pops=%lu ring=%d)", rx, dec, pops, ring_b);
                }
                if (rx > prev_rx && (dec == prev_dec || pops == prev_pops)) {
                    if (pipe_stall_since == 0) pipe_stall_since = now;
                    else if (now - pipe_stall_since >= 1800) {
                        diag_log("DIAG-PIPE", "Llegan paquetes pero salida frenada | rx=%lu dec=%lu pops=%lu ring=%d prebuf=%d av_err=%d wasapi_hr=0x%08lX",
                                 rx, dec, pops, ring_b, preb, av_err, whr);
                        pipe_stall_since = now + 10000;
                    }
                } else {
                    pipe_stall_since = 0;
                }
            } else if (audio_was_flowing && age >= 1500) {
                audio_was_flowing = 0;
                pipe_stall_since = 0;
                diag_log("DIAG-STALL", "Sin paquetes hace %lu ms | rx=%lu dec=%lu pops=%lu ring=%d prebuf=%d av_err=%d wasapi_hr=0x%08lX flushes=%ld paused_ui=%ld",
                         age, rx, dec, pops, ring_b, preb, av_err, whr, g_audio_flushes, g_audio_paused_ui);
            }
            prev_rx = rx;
            prev_dec = dec;
            prev_pops = pops;
        } else {
            audio_was_flowing = 0;
            pipe_stall_since = 0;
        }

        if (now - last_cfg_poll >= 500) {
            last_cfg_poll = now;
            if (config_check_reload(g_cfg_path, &g_cfg)) {
                video_apply_config(&g_cfg);
                audio_set_max_latency_ms(g_cfg.audio_buffer_ms);
                apply_raop_plist(raop, &g_cfg);
                int nw = 0, nh = 0, nfps = 0;
                config_resolve_video(&g_cfg, &nw, &nh, &nfps);
                printf("[CONFIG] Recargado desde archivo: preset=%s (%dx%d @ %dfps) | vsync=%d | aspect=%d | audio=%dms\n",
                       g_cfg.preset, nw, nh, nfps, g_cfg.vsync, g_cfg.lock_aspect, g_cfg.audio_buffer_ms);
                fflush(stdout);
            }
        }
    }

    printf("\nCerrando receptor...\n");
    fflush(stdout);
    dnssd_unregister_raop(dnssd);
    dnssd_unregister_airplay(dnssd);
    raop_destroy(raop);
    dnssd_destroy(dnssd);
    audio_destroy();
    video_destroy();
    dacp_destroy();
    if (g_log_fp) { fclose(g_log_fp); g_log_fp = NULL; }
    if (g_log_lock_ready) { DeleteCriticalSection(&g_log_lock); g_log_lock_ready = 0; }
    WSACleanup();
    return 0;
}
'@

# ----------------------------------------------------------
# 11) CMakeLists.txt
# ----------------------------------------------------------
$cmake = @'
cmake_minimum_required(VERSION 3.16)
project(AirPlayStage2 C CXX RC)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(PkgConfig REQUIRED)
pkg_check_modules(OPENSSL REQUIRED openssl)
pkg_check_modules(PLIST REQUIRED libplist-2.0)

set(FFMPEG_DIR "${CMAKE_CURRENT_SOURCE_DIR}/ffmpeg_install")

file(GLOB UXPLAY_CORE     "${CMAKE_CURRENT_SOURCE_DIR}/uxplay/lib/*.c")
file(GLOB UXPLAY_PLAYFAIR "${CMAKE_CURRENT_SOURCE_DIR}/uxplay/lib/playfair/*.c")
file(GLOB UXPLAY_LLHTTP   "${CMAKE_CURRENT_SOURCE_DIR}/uxplay/lib/llhttp/*.c")

add_executable(AirPlayStage2 WIN32
    src/main.cpp
    src/config.cpp
    src/dacp_client.cpp
    src/smtc_bridge.cpp
    src/url_player.cpp
    src/lyrics_client.cpp
    src/music_ui.cpp
    src/video_d3d11.cpp
    src/audio_wasapi.cpp
    src/mdns_shim.c
    src/app.rc
    ${UXPLAY_CORE}
    ${UXPLAY_PLAYFAIR}
    ${UXPLAY_LLHTTP}
)

set_source_files_properties(
    "${CMAKE_CURRENT_SOURCE_DIR}/uxplay/lib/netutils.c"
    "${CMAKE_CURRENT_SOURCE_DIR}/uxplay/lib/raop_ntp.c"
    "${CMAKE_CURRENT_SOURCE_DIR}/uxplay/lib/raop_rtp.c"
    "${CMAKE_CURRENT_SOURCE_DIR}/uxplay/lib/raop_rtp_mirror.c"
    PROPERTIES COMPILE_OPTIONS "-include;${CMAKE_CURRENT_SOURCE_DIR}/src/win_udp_fix.h"
)

target_include_directories(AirPlayStage2 BEFORE PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
    "${CMAKE_CURRENT_SOURCE_DIR}/uxplay/lib"
    "${CMAKE_CURRENT_SOURCE_DIR}/uxplay/lib/playfair"
    "${CMAKE_CURRENT_SOURCE_DIR}/uxplay/lib/llhttp"
    "${FFMPEG_DIR}/include"
    ${OPENSSL_INCLUDE_DIRS}
    ${PLIST_INCLUDE_DIRS}
)

target_compile_definitions(AirPlayStage2 PRIVATE
    WIN32
    _WIN32_WINNT=0x0600
    NOMINMAX
    LIBPLIST_STATIC
    NOHOLD
    OPENSSL_API_COMPAT=0x10101000L
    PLIST_210
    PLIST_230
)

target_compile_options(AirPlayStage2 PRIVATE
    $<$<NOT:$<COMPILE_LANGUAGE:RC>>:${OPENSSL_STATIC_CFLAGS_OTHER}>
    $<$<NOT:$<COMPILE_LANGUAGE:RC>>:${PLIST_STATIC_CFLAGS_OTHER}>
)

target_link_directories(AirPlayStage2 PRIVATE
    ${OPENSSL_LIBRARY_DIRS}
    ${PLIST_LIBRARY_DIRS}
)

target_link_options(AirPlayStage2 PRIVATE
    -static
    -static-libgcc
    -static-libstdc++
)

set_target_properties(AirPlayStage2 PROPERTIES OUTPUT_NAME "AirPlayReceiver")
target_link_libraries(AirPlayStage2 PRIVATE
    "${FFMPEG_DIR}/lib/libavformat.a"
    "${FFMPEG_DIR}/lib/libavcodec.a"
    "${FFMPEG_DIR}/lib/libswscale.a"
    "${FFMPEG_DIR}/lib/libswresample.a"
    "${FFMPEG_DIR}/lib/libavutil.a"
    ${PLIST_STATIC_LIBRARIES}
    ${OPENSSL_STATIC_LIBRARIES}
    d3d11
    dxgi
    d3dcompiler
    dwmapi
    dcomp
    gdiplus
    winhttp
    shell32
    ole32
    uuid
    winmm
    pthread
    ws2_32
    iphlpapi
    crypt32
    bcrypt
    secur32
    ncrypt
    wsock32
)
'@

# ----------------------------------------------------------
# 12) .github/workflows/build-stage2.yml
# ----------------------------------------------------------
$workflow = @'
name: Build AirPlay Stage 2

on:
  push:
  workflow_dispatch:

jobs:
  build-windows:
    runs-on: windows-latest
    defaults:
      run:
        shell: msys2 {0}

    steps:
      - name: Descargar tu repositorio
        uses: actions/checkout@v4

      - name: Preparar entorno MSYS2 (MinGW64)
        uses: msys2/setup-msys2@v2
        with:
          msystem: MINGW64
          update: false
          install: >-
            git
            make
            diffutils
            mingw-w64-x86_64-gcc
            mingw-w64-x86_64-cmake
            mingw-w64-x86_64-ninja
            mingw-w64-x86_64-pkgconf
            mingw-w64-x86_64-nasm
            mingw-w64-x86_64-openssl
            mingw-w64-x86_64-libplist

      - name: Cache de FFmpeg minimalista
        id: cache-ffmpeg
        uses: actions/cache@v4
        with:
          path: ffmpeg_install
          key: ffmpeg-min-n7.1.1-mingw64-v1

      - name: Compilar FFmpeg minimalista (solo H.264 + AAC-ELD + ALAC)
        if: steps.cache-ffmpeg.outputs.cache-hit != 'true'
        run: |
          rm -rf ffmpeg_src ffmpeg_install
          git clone --branch n7.1.1 --depth 1 https://github.com/FFmpeg/FFmpeg.git ffmpeg_src
          cd ffmpeg_src
          ./configure \
            --prefix="$PWD/../ffmpeg_install" \
            --disable-shared --enable-static \
            --disable-programs --disable-doc --disable-debug \
            --disable-everything \
            --disable-avdevice --disable-avformat --disable-avfilter --disable-network \
            --disable-autodetect \
            --enable-avcodec --enable-avutil --enable-swscale --enable-swresample \
            --enable-decoder=h264,aac,alac,pcm_s16le,pcm_s16be \
            --enable-parser=h264 \
            --target-os=mingw32 --arch=x86_64
          make -j$(nproc)
          make install

      - name: Clonar nucleo de UxPlay (v1.69)
        run: |
          rm -rf uxplay
          git clone --branch v1.69 --depth 1 https://github.com/FDH2/UxPlay.git uxplay

      - name: Conectar dnssd.c al mDNS interno (sin Bonjour)
        run: |
          if grep -q 'LoadLibrary' uxplay/lib/dnssd.c; then
            sed -i 's/LoadLibraryA\s*("dnssd\.dll")/GetModuleHandleA(NULL)/g; s/LoadLibrary\s*("dnssd\.dll")/GetModuleHandleA(NULL)/g; s/LoadLibrary\s*(TEXT("dnssd\.dll"))/GetModuleHandleA(NULL)/g' uxplay/lib/dnssd.c
            sed -i 's/FreeLibrary\s*(/(void)(/g' uxplay/lib/dnssd.c
          fi

      - name: Compilar AirPlayStage2.exe
        run: |
          cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
          cmake --build build

      - name: Verificar tamano y DLLs requeridas
        run: |
          ls -lh build/AirPlayStage2.exe
          objdump -p build/AirPlayStage2.exe | grep "DLL Name:" || true

      - name: Publicar AirPlayStage2.exe para descargar
        uses: actions/upload-artifact@v4
        with:
          name: AirPlayStage2-Windows
          path: build/AirPlayStage2.exe
'@

[System.IO.File]::WriteAllText("$Out\src\resource.h", $resourceH, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\smtc_bridge.h", $smtcH, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\smtc_bridge.cpp", $smtcCpp, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\app.rc", $appRc, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\win_udp_fix.h", $winUdpFixH, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\dns_sd.h", $dnsSdH, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\mdns_shim.c", $mdnsShimC, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\dacp_client.h", $dacpH, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\dacp_client.cpp", $dacpCpp, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\url_player.h", $urlPlayerH, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\url_player.cpp", $urlPlayerCpp, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\lyrics_client.h", $lyricsH, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\lyrics_client.cpp", $lyricsCpp, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\config.h", $configH, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\config.cpp", $configCpp, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\music_ui.h", $musicH, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\music_ui.cpp", $musicCpp, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\audio_wasapi.h", $audioH, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\audio_wasapi.cpp", $audioCpp, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\video_d3d11.h", $videoH, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\video_d3d11.cpp", $videoCpp, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\src\main.cpp", $mainCpp, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\CMakeLists.txt", $cmake, $Utf8NoBom)
[System.IO.File]::WriteAllText("$Out\.github\workflows\build-stage2.yml", $workflow, $Utf8NoBom)

# === ENTORNO PORTABLE MSYS2 + DEPENDENCIAS ===
$DepsRoot  = "C:\AirPlayDeps"
$MsysRoot  = Join-Path $DepsRoot "msys64"
$MsysBash  = Join-Path $MsysRoot "usr\bin\bash.exe"
$ScriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Join-Path $env:USERPROFILE "Desktop" }
$UninstPath = Join-Path $ScriptDir "Desinstalar_Entorno_AirPlay.ps1"

# 1) Generar desinstalador del entorno (nunca borra el generador ni el .exe instalado)
$uninstLines = @(
    '$ErrorActionPreference = ''Stop'''
    'Write-Host "Cerrando procesos de compilacion..." -ForegroundColor Cyan'
    'Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -match ''^C:\\(AirPlayDeps|AirPlayStage2)\\'' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }'
    'Start-Sleep -Milliseconds 400'
    'foreach ($dir in @("C:\AirPlayDeps", "C:\AirPlayStage2")) {'
    '    if (Test-Path -LiteralPath $dir) {'
    '        cmd.exe /c "rmdir /s /q `"$dir`""'
    '    }'
    '    $st = if (Test-Path -LiteralPath $dir) { "SIGUE EXISTIENDO (archivo en uso)" } else { "Eliminada" }'
    '    Write-Host "$dir -> $st" -ForegroundColor Green'
    '}'
    'if ($PSCommandPath -and ([System.IO.Path]::GetFileName($PSCommandPath) -eq "Desinstalar_Entorno_AirPlay.ps1")) {'
    '    Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue'
    '}'
    'Write-Host "Limpieza terminada. Generador archivos AirPlay.ps1 y AirPlayReceiver.exe quedaron intactos." -ForegroundColor Cyan'
)
[System.IO.File]::WriteAllText($UninstPath, ($uninstLines -join "`r`n") + "`r`n", $Utf8NoBom)
Write-Host "Desinstalador generado en: $UninstPath" -ForegroundColor DarkCyan

if (-not (Test-Path -LiteralPath $DepsRoot)) {
    New-Item -ItemType Directory -Path $DepsRoot -Force | Out-Null
}

function Invoke-NativeChecked([scriptblock]$Action, [string]$StepName) {
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & $Action
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevEap
    }
    if ($code -ne 0) { throw "Fallo '$StepName' (codigo $code)" }
}

function Invoke-MsysBash([string]$Cmd, [string]$StepName = "MSYS2") {
    $prevMsys  = $env:MSYSTEM
    $prevChere = $env:CHERE_INVOKING
    $env:MSYSTEM        = "MINGW64"
    $env:CHERE_INVOKING = "1"
    try {
        Invoke-NativeChecked { & $MsysBash -lc $Cmd } $StepName
    } finally {
        $env:MSYSTEM        = $prevMsys
        $env:CHERE_INVOKING = $prevChere
    }
}

# 2) Descargar y extraer MSYS2 portable en C:\AirPlayDeps\msys64 si no existe
if (-not (Test-Path -LiteralPath $MsysBash)) {
    Write-Host "`n[1/4] Descargando MSYS2 portable en $MsysRoot ..." -ForegroundColor Cyan
    $candidates = @(
        @{ Url = "https://repo.msys2.org/distrib/msys2-x86_64-latest.tar.xz";  File = "msys2.tar.xz";  Kind = "tar" },
        @{ Url = "https://repo.msys2.org/distrib/msys2-x86_64-latest.tar.zst"; File = "msys2.tar.zst"; Kind = "tar" },
        @{ Url = "https://repo.msys2.org/distrib/msys2-x86_64-latest.sfx.exe"; File = "msys2.sfx.exe"; Kind = "sfx" }
    )
    $extracted = $false
    foreach ($c in $candidates) {
        $arcPath = Join-Path $DepsRoot $c.File
        if (Test-Path -LiteralPath $arcPath) { Remove-Item -LiteralPath $arcPath -Force -ErrorAction SilentlyContinue }
        Write-Host "Probando $($c.Url) ..." -ForegroundColor Gray
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        & curl.exe -fL --progress-bar -o $arcPath $c.Url
        $dlCode = $LASTEXITCODE
        $ErrorActionPreference = $prevEap
        if ($dlCode -ne 0 -or -not (Test-Path -LiteralPath $arcPath)) { continue }

        Write-Host "Extrayendo $($c.File) en $DepsRoot ..." -ForegroundColor Cyan
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        if ($c.Kind -eq "tar") {
            & tar.exe -xf $arcPath -C $DepsRoot
        } else {
            & $arcPath -y "-o$DepsRoot"
        }
        $exCode = $LASTEXITCODE
        $ErrorActionPreference = $prevEap
        Remove-Item -LiteralPath $arcPath -Force -ErrorAction SilentlyContinue
        if ($exCode -eq 0 -and (Test-Path -LiteralPath $MsysBash)) {
            $extracted = $true
            break
        }
    }
    if (-not $extracted) { throw "No se pudo descargar ni extraer MSYS2 portable." }

    Write-Host "Inicializando MSYS2 (primera vez)..." -ForegroundColor Cyan
    Invoke-MsysBash "true" "MSYS2 init"
}

# 3) Instalar herramientas de compilacion MINGW64 (se salta si ya estan presentes)
$needTools = -not (
    (Test-Path "$MsysRoot\usr\bin\git.exe") -and
    (Test-Path "$MsysRoot\usr\bin\make.exe") -and
    (Test-Path "$MsysRoot\mingw64\bin\g++.exe") -and
    (Test-Path "$MsysRoot\mingw64\bin\cmake.exe") -and
    (Test-Path "$MsysRoot\mingw64\bin\ninja.exe") -and
    (Test-Path "$MsysRoot\mingw64\bin\nasm.exe") -and
    (Test-Path "$MsysRoot\mingw64\bin\pkg-config.exe") -and
    (Test-Path "$MsysRoot\mingw64\lib\libssl.a") -and
    (Test-Path "$MsysRoot\mingw64\lib\libplist-2.0.a")
)
if ($needTools) {
    Write-Host "`n[2/4] Instalando compilador y librerias MINGW64 (pacman)..." -ForegroundColor Cyan
    $pkgs = "git make diffutils mingw-w64-x86_64-gcc mingw-w64-x86_64-cmake mingw-w64-x86_64-ninja mingw-w64-x86_64-pkgconf mingw-w64-x86_64-nasm mingw-w64-x86_64-openssl mingw-w64-x86_64-libplist"
    Invoke-MsysBash "pacman -Sy --needed --noconfirm $pkgs" "pacman install"
}

# 4) Compilar FFmpeg minimalista estatico (reutilizable en futuras compilaciones)
if (-not (Test-Path "$DepsRoot\ffmpeg_install\lib\libavformat.a")) {
    Write-Host "`n[3/4] Descargando y compilando FFmpeg estatico (tarda ~1-2 min, solo la primera vez)..." -ForegroundColor Cyan
    $ffSh = @(
        '#!/usr/bin/env bash'
        'set -e'
        'mkdir -p /c/AirPlayDeps'
        'cd /c/AirPlayDeps'
        'rm -rf ffmpeg_src ffmpeg_install'
        'git clone --branch n7.1.1 --depth 1 https://github.com/FFmpeg/FFmpeg.git ffmpeg_src'
        'cd ffmpeg_src'
        './configure \'
        '  --prefix="/c/AirPlayDeps/ffmpeg_install" \'
        '  --disable-shared --enable-static \'
        '  --disable-programs --disable-doc --disable-debug \'
        '  --disable-everything --disable-autodetect \'
        '  --disable-avdevice --disable-avfilter \'
        '  --disable-zlib --disable-bzlib --disable-lzma --disable-iconv \'
        '  --enable-gpl --enable-version3 --enable-openssl \'
        '  --enable-avformat --enable-avcodec --enable-avutil --enable-swscale --enable-swresample \'
        '  --enable-network \'
        '  --enable-protocol=file,http,https,tcp,tls,crypto,data,hls \'
        '  --enable-demuxer=hls,mpegts,mov,matroska,aac,mp3,wav,flv \'
        '  --enable-decoder=h264,hevc,aac,alac,mp3,opus,vorbis,pcm_s16le,pcm_s16be \'
        '  --enable-parser=h264,hevc,aac,mpegaudio,opus \'
        '  --enable-bsf=aac_adtstoasc,h264_mp4toannexb,hevc_mp4toannexb \'
        '  --extra-cflags="-DOPENSSL_API_COMPAT=0x10101000L $(pkg-config --cflags openssl)" \'
        '  --extra-ldflags="$(pkg-config --libs --static openssl)" \'
        '  --target-os=mingw32 --arch=x86_64'
        'make -j$(nproc)'
        'make install'
        'cd /c/AirPlayDeps'
        'rm -rf ffmpeg_src'
    ) -join "`n"
    [System.IO.File]::WriteAllText("$DepsRoot\build_ffmpeg.sh", $ffSh + "`n", $Utf8NoBom)
    Invoke-MsysBash "/c/AirPlayDeps/build_ffmpeg.sh" "FFmpeg build"
} else {
    Write-Host "`n[3/4] FFmpeg ya compilado en $DepsRoot\ffmpeg_install (reutilizando)." -ForegroundColor DarkGreen
}

# 5) Clonar UxPlay y conectarlo al mDNS interno
if (-not (Test-Path "$DepsRoot\uxplay\lib\raop.c")) {
    Write-Host "Descargando UxPlay y aplicando parche mDNS interno..." -ForegroundColor Cyan
    $uxSh = @(
        '#!/usr/bin/env bash'
        'set -e'
        'mkdir -p /c/AirPlayDeps'
        'cd /c/AirPlayDeps'
        'rm -rf uxplay'
        'git clone --depth 1 --branch v1.73 https://github.com/FDH2/UxPlay.git uxplay 2>/dev/null || git clone --depth 1 https://github.com/FDH2/UxPlay.git uxplay'
        'sed -i ''s/LoadLibraryA\s*("dnssd\.dll")/GetModuleHandleA(NULL)/g; s/LoadLibrary\s*("dnssd\.dll")/GetModuleHandleA(NULL)/g; s/LoadLibrary\s*(TEXT("dnssd\.dll"))/GetModuleHandleA(NULL)/g'' uxplay/lib/dnssd.c'
        'sed -i ''s/FreeLibrary\s*(/(void)(/g'' uxplay/lib/dnssd.c'
    ) -join "`n"
    [System.IO.File]::WriteAllText("$DepsRoot\fetch_uxplay.sh", $uxSh + "`n", $Utf8NoBom)
    Invoke-MsysBash "/c/AirPlayDeps/fetch_uxplay.sh" "UxPlay fetch"
}
# Parche automatico idempotente sobre UxPlay (bypass http/https + cierre limpio para esquemas no-HLS como video://)
foreach ($uxH in @("C:\AirPlayDeps\uxplay\lib\http_handlers.h", "$Out\uxplay\lib\http_handlers.h")) {
    if (Test-Path $uxH) {
        $hTxt = [System.IO.File]::ReadAllText($uxH)
        $mk = '    /* we only support HLS if the playback location is terminated by "/master.m3u8" */'
        $badElseLf = "    } else {`n        /* Esquemas internos de apps iOS (ej. anuncios video:// de Twitter): evitar conn_reset y desconexion */"
        $goodElseIfLf = "    } else if (strstr(playback_location, `"/master.m3u8`") == NULL && strncmp(playback_location, `"mlhls://`", 8) != 0) {`n        /* Esquemas internos de apps iOS (ej. anuncios video:// de Twitter): evitar conn_reset y desconexion */"
        $badElseCrlf = $badElseLf.Replace("`n", "`r`n")
        $goodElseIfCrlf = $goodElseIfLf.Replace("`n", "`r`n")

        if ($hTxt.Contains($badElseCrlf)) {
            $hTxt = $hTxt.Replace($badElseCrlf, $goodElseIfCrlf)
            [System.IO.File]::WriteAllText($uxH, $hTxt, (New-Object System.Text.UTF8Encoding($false)))
            Write-Host "Parche YouTube HLS (mlhls/master.m3u8) corregido en $uxH" -ForegroundColor Cyan
        } elseif ($hTxt.Contains($badElseLf)) {
            $hTxt = $hTxt.Replace($badElseLf, $goodElseIfLf)
            [System.IO.File]::WriteAllText($uxH, $hTxt, (New-Object System.Text.UTF8Encoding($false)))
            Write-Host "Parche YouTube HLS (mlhls/master.m3u8) corregido en $uxH" -ForegroundColor Cyan
        } elseif (-not $hTxt.Contains('Ignorando esquema no soportado sin desconectar')) {
            $oldBp = @(
                '    /* Bypass directo para URLs http:// o https:// (Safari, AnimeFLV, MP4/HLS estandar) */'
                '    if (strncmp(playback_location, "http://", 7) == 0 || strncmp(playback_location, "https://", 8) == 0) {'
                '        set_playback_location(airplay_video, playback_location, strlen(playback_location));'
                '        raop->callbacks.on_video_play(raop->callbacks.cls, playback_location, (float) start_position_seconds);'
                '        plist_mem_free(playback_location);'
                '        if (req_root_node) {'
                '            plist_free(req_root_node);'
                '        }'
                '        return;'
                '    }'
            ) -join "`n"
            $newBp = @(
                '    /* Bypass directo para URLs http:// o https:// (Safari, AnimeFLV, MP4/HLS estandar) */'
                '    if (strncmp(playback_location, "http://", 7) == 0 || strncmp(playback_location, "https://", 8) == 0) {'
                '        set_playback_location(airplay_video, playback_location, strlen(playback_location));'
                '        raop->callbacks.on_video_play(raop->callbacks.cls, playback_location, (float) start_position_seconds);'
                '        plist_mem_free(playback_location);'
                '        if (req_root_node) {'
                '            plist_free(req_root_node);'
                '        }'
                '        return;'
                '    } else if (strstr(playback_location, "/master.m3u8") == NULL && strncmp(playback_location, "mlhls://", 8) != 0) {'
                '        /* Esquemas internos de apps iOS (ej. anuncios video:// de Twitter): evitar conn_reset y desconexion */'
                '        logger_log(raop->logger, LOGGER_WARNING, "Ignorando esquema no soportado sin desconectar: %s", playback_location);'
                '        raop->callbacks.on_video_play(raop->callbacks.cls, "", -1.0f);'
                '        plist_mem_free(playback_location);'
                '        if (req_root_node) {'
                '            plist_free(req_root_node);'
                '        }'
                '        return;'
                '    }'
            ) -join "`n"
            $oldBpCrlf = $oldBp.Replace("`n", "`r`n")
            $newBpCrlf = $newBp.Replace("`n", "`r`n")
            if ($hTxt.Contains($oldBpCrlf)) {
                $hTxt = $hTxt.Replace($oldBpCrlf, $newBpCrlf)
                [System.IO.File]::WriteAllText($uxH, $hTxt, (New-Object System.Text.UTF8Encoding($false)))
                Write-Host "Parche anti-desconexion anuncios (video://) + YouTube HLS aplicado en $uxH" -ForegroundColor Cyan
            } elseif ($hTxt.Contains($oldBp)) {
                $hTxt = $hTxt.Replace($oldBp, $newBp)
                [System.IO.File]::WriteAllText($uxH, $hTxt, (New-Object System.Text.UTF8Encoding($false)))
                Write-Host "Parche anti-desconexion anuncios (video://) + YouTube HLS aplicado en $uxH" -ForegroundColor Cyan
            } elseif ($hTxt.Contains($mk)) {
                $hTxt = $hTxt.Replace($mk, $newBp + "`n`n" + $mk)
                [System.IO.File]::WriteAllText($uxH, $hTxt, (New-Object System.Text.UTF8Encoding($false)))
                Write-Host "Parche Safari/AnimeFLV + anti-desconexion (video://) aplicado en $uxH" -ForegroundColor Cyan
            }
        }
    }
}
# Parche automatico idempotente sobre UxPlay (reset de nextDecryptCount/og al reiniciar mirroring tras HLS/YouTube)
foreach ($uxMb in @("C:\AirPlayDeps\uxplay\lib\mirror_buffer.c", "$Out\uxplay\lib\mirror_buffer.c")) {
    if (Test-Path $uxMb) {
        $mbTxt = [System.IO.File]::ReadAllText($uxMb)
        if (-not $mbTxt.Contains('/* airplay_reset_aes_state */')) {
            $oldInit = 'mirror_buffer->aes_ctx = aes_ctr_init(aeskey_video, aesiv_video);'
            $newInit = @"
/* airplay_reset_aes_state */
    if (mirror_buffer->aes_ctx) {
        aes_ctr_destroy(mirror_buffer->aes_ctx);
        mirror_buffer->aes_ctx = NULL;
    }
    mirror_buffer->nextDecryptCount = 0;
    memset(mirror_buffer->og, 0, sizeof(mirror_buffer->og));
    mirror_buffer->aes_ctx = aes_ctr_init(aeskey_video, aesiv_video);
"@
            if ($mbTxt.Contains($oldInit)) {
                $mbTxt = $mbTxt.Replace($oldInit, $newInit)
                [System.IO.File]::WriteAllText($uxMb, $mbTxt, (New-Object System.Text.UTF8Encoding($false)))
                Write-Host "Parche reset AES-CTR aplicado en $uxMb" -ForegroundColor Cyan
            }
        }
    }
}

foreach ($uxM2 in @("C:\AirPlayDeps\uxplay\lib\raop_rtp_mirror.c", "$Out\uxplay\lib\raop_rtp_mirror.c")) {
    if (Test-Path $uxM2) {
        $m2Txt = [System.IO.File]::ReadAllText($uxM2)
        if (-not $m2Txt.Contains('/* airplay_strict_nalu_len */')) {
            $oldCond = 'if (nc_len < 0 || nalu_size + 4 > payload_size)'
            $newCond = '/* airplay_strict_nalu_len */ if (nc_len <= 0 || nalu_size + 4 >= payload_size || nc_len > payload_size - (nalu_size + 4))'
            if ($m2Txt.Contains($oldCond)) {
                $m2Txt = $m2Txt.Replace($oldCond, $newCond)
                [System.IO.File]::WriteAllText($uxM2, $m2Txt, (New-Object System.Text.UTF8Encoding($false)))
                Write-Host "Parche longitud estricta NALU aplicado en $uxM2" -ForegroundColor Cyan
            }
        }
    }
}

# Parche automatico idempotente sobre UxPlay (anti-crash bounds check en raop_rtp_mirror.c y utils_data_to_string)
foreach ($uxU in @("C:\AirPlayDeps\uxplay\lib\utils.c", "$Out\uxplay\lib\utils.c")) {
    if (Test-Path $uxU) {
        $uTxt = [System.IO.File]::ReadAllText($uxU)
        if (-not $uTxt.Contains('/* airplay_safe_data_to_string */')) {
            $uNew = [regex]::Replace(
                $uTxt,
                '(?s)(char\s*\*utils_data_to_string\s*\([^)]*\)\s*\{)',
                "`$1`n    /* airplay_safe_data_to_string */`n    if (!data || datalen <= 0 || datalen > 2048 || chars_per_line <= 0) { return (char *)calloc(1, 1); }",
                1
            )
            if ($uNew -ne $uTxt) {
                [System.IO.File]::WriteAllText($uxU, $uNew, (New-Object System.Text.UTF8Encoding($false)))
                Write-Host "Parche seguro utils_data_to_string aplicado en $uxU" -ForegroundColor Cyan
            }
        }
    }
}

foreach ($uxM in @("C:\AirPlayDeps\uxplay\lib\raop_rtp_mirror.c", "$Out\uxplay\lib\raop_rtp_mirror.c")) {
    if (Test-Path $uxM) {
        $mTxt = [System.IO.File]::ReadAllText($uxM)
        if (-not $mTxt.Contains('/* airplay_safe_nalu_bounds */')) {
            $mNew = $mTxt
            $mNew = [regex]::Replace(
                $mNew,
                'while\s*\(\s*nalu_size\s*<\s*payload_size\s*\)',
                'while (nalu_size + 4 <= payload_size)'
            )
            $mNew = [regex]::Replace(
                $mNew,
                'assert\s*\(\s*nc_len\s*>\s*0\s*\)\s*;',
                '/* airplay_safe_nalu_bounds */ if ((long long)nc_len <= 0 || (long long)nalu_size < 0 || (long long)nalu_size + 4 > (long long)payload_size || (long long)nc_len > (long long)payload_size - ((long long)nalu_size + 4)) { logger_log(raop_rtp_mirror->logger, LOGGER_WARNING, "raop_rtp_mirror: nc_len fuera de rango (%d, nalu_size=%d, payload=%d)", nc_len, nalu_size, payload_size); break; }'
            )
            $mNew = [regex]::Replace(
                $mNew,
                '(?m)^([ \t]*)(int\s+nalu_type\s*=\s*payload_decrypted\[nalu_size\]\s*&\s*0x1f\s*;)',
                "`$1/* airplay_safe_nalu_bounds */`n`$1if ((long long)nalu_size < 0 || (long long)nalu_size >= (long long)payload_size || (long long)nc_len <= 0 || (long long)nc_len > (long long)payload_size - (long long)nalu_size) { logger_log(raop_rtp_mirror->logger, LOGGER_WARNING, `"raop_rtp_mirror: NALU fuera de rango (nc_len=%d, nalu_size=%d, payload=%d); descartando paquete`", nc_len, nalu_size, payload_size); break; }`n`$1`$2"
            )
            $mNew = [regex]::Replace(
                $mNew,
                'utils_data_to_string\s*\(\s*payload_decrypted\s*\+\s*nalu_size\s*,\s*nc_len\s*,',
                'utils_data_to_string(payload_decrypted + nalu_size, ((long long)nalu_size >= 0 && (long long)nalu_size < (long long)payload_size && (long long)nc_len > 0) ? (((long long)nc_len > (long long)payload_size - (long long)nalu_size) ? (int)((long long)payload_size - (long long)nalu_size) : nc_len) : 0,'
            )
            if ($mNew -ne $mTxt) {
                [System.IO.File]::WriteAllText($uxM, $mNew, (New-Object System.Text.UTF8Encoding($false)))
                Write-Host "Parche anti-crash NALU (HLS -> Mirroring) aplicado en $uxM" -ForegroundColor Cyan
            }
        }
    }
}

# Parche automatico idempotente sobre UxPlay (cierre limpio PTTH POST /event state=stopped sin error en YouTube)
foreach ($uxH in @("C:\AirPlayDeps\uxplay\lib\http_handlers.h", "$Out\uxplay\lib\http_handlers.h")) {
    if (Test-Path $uxH) {
        $hTxt = [System.IO.File]::ReadAllText($uxH)
        if (-not $hTxt.Contains('Cierre limpio AirPlay Video:')) {
            $oldLf = @"
    if (playback_info.duration == -1.0) {
        /* video has finished, reset */
        logger_log(raop->logger, LOGGER_DEBUG, "playback_info not available (finishing)");
        //httpd_remove_known_connections(raop->httpd);
        http_response_set_disconnect(response,1);
        raop->callbacks.video_reset(raop->callbacks.cls, RESET_TYPE_HLS_SHUTDOWN);
        return;
    } else if (playback_info.position == -1.0) {
        logger_log(raop->logger, LOGGER_DEBUG, "playback_info not available");
        return;
    }
"@.Replace("`r`n", "`n")

            $newLf = @"
    static char last_stop_sid[128] = {0};
    if (playback_info.duration == -1.0) {
        /* Cierre limpio AirPlay Video: avisar state=stopped por canal inverso PTTH/1.0 sin cortar el socket */
        const char *session_id = http_request_get_header(request, "X-Apple-Session-ID");
        int ptth_fd = httpd_get_connection_socket_by_type(raop->httpd, CONNECTION_TYPE_PTTH, 1);
        int already_sent = (session_id && last_stop_sid[0] && strcmp(last_stop_sid, session_id) == 0);
        if (ptth_fd >= 0 && !already_sent) {
            plist_t ev_root = plist_new_dict();
            plist_dict_set_item(ev_root, "category", plist_new_string("video"));
            plist_dict_set_item(ev_root, "state", plist_new_string("stopped"));
            char *ev_xml = NULL;
            uint32_t ev_len = 0;
            plist_to_xml(ev_root, &ev_xml, &ev_len);
            plist_free(ev_root);
            if (ev_xml && ev_len > 0) {
                http_response_t *ev_req = http_response_create();
                http_response_reverse_request_init(ev_req, "POST", "/event", "HTTP/1.1");
                if (session_id) {
                    http_response_add_header(ev_req, "X-Apple-Session-ID", session_id);
                }
                http_response_add_header(ev_req, "Content-Type", "text/x-apple-plist+xml");
                http_response_finish(ev_req, ev_xml, (int)ev_len);
                int req_len = 0;
                const char *req_data = http_response_get_data(ev_req, &req_len);
                if (req_data && req_len > 0) {
                    send(ptth_fd, req_data, req_len, 0);
                    logger_log(raop->logger, LOGGER_INFO, "PTTH POST /event (state=stopped) enviado al cliente");
                }
                http_response_destroy(ev_req);
            }
            if (ev_xml) plist_mem_free(ev_xml);
            if (session_id) {
                strncpy(last_stop_sid, session_id, sizeof(last_stop_sid) - 1);
                last_stop_sid[sizeof(last_stop_sid) - 1] = '\0';
            }
        }
        plist_t empty_node = plist_new_dict();
        uint32_t empty_len = 0;
        plist_to_xml(empty_node, response_data, &empty_len);
        plist_free(empty_node);
        *response_datalen = (int)empty_len;
        http_response_add_header(response, "Content-Type", "text/x-apple-plist+xml");
        raop->callbacks.video_reset(raop->callbacks.cls, RESET_TYPE_HLS_SHUTDOWN);
        return;
    } else if (playback_info.position == -1.0) {
        logger_log(raop->logger, LOGGER_DEBUG, "playback_info not available");
        return;
    }
    last_stop_sid[0] = '\0';
"@.Replace("`r`n", "`n")

            $oldCrlf = $oldLf.Replace("`n", "`r`n")
            $newCrlf = $newLf.Replace("`n", "`r`n")
            if ($hTxt.Contains($oldCrlf)) {
                $hTxt = $hTxt.Replace($oldCrlf, $newCrlf)
                [System.IO.File]::WriteAllText($uxH, $hTxt, (New-Object System.Text.UTF8Encoding($false)))
                Write-Host "Parche cierre limpio PTTH aplicado en $uxH" -ForegroundColor Cyan
            } elseif ($hTxt.Contains($oldLf)) {
                $hTxt = $hTxt.Replace($oldLf, $newLf)
                [System.IO.File]::WriteAllText($uxH, $hTxt, (New-Object System.Text.UTF8Encoding($false)))
                Write-Host "Parche cierre limpio PTTH aplicado en $uxH" -ForegroundColor Cyan
            }
        }
    }
}
# Parche automatico idempotente sobre UxPlay (evitar crash NULL en peticiones HLS tardias tras cierre)
foreach ($uxH in @("C:\AirPlayDeps\uxplay\lib\http_handlers.h", "$Out\uxplay\lib\http_handlers.h")) {
    if (Test-Path $uxH) {
        $hTxt = [System.IO.File]::ReadAllText($uxH)
        if (-not $hTxt.Contains('ignoring late HLS request after video shutdown')) {
            $oldLf = @"
    airplay_video_t *airplay_video = (airplay_video_t *) hls_get_current_video(raop);
    assert(airplay_video);
"@.Replace("`r`n", "`n")
            $newLf = @"
    airplay_video_t *airplay_video = (airplay_video_t *) hls_get_current_video(raop);
    if (!airplay_video) {
        logger_log(raop->logger, LOGGER_DEBUG, "ignoring late HLS request after video shutdown");
        return;
    }
"@.Replace("`r`n", "`n")
            $oldCrlf = $oldLf.Replace("`n", "`r`n")
            $newCrlf = $newLf.Replace("`n", "`r`n")
            if ($hTxt.Contains($oldCrlf)) {
                $hTxt = $hTxt.Replace($oldCrlf, $newCrlf)
                [System.IO.File]::WriteAllText($uxH, $hTxt, (New-Object System.Text.UTF8Encoding($false)))
                Write-Host "Parche NULL-guard HLS aplicado en $uxH" -ForegroundColor Cyan
            } elseif ($hTxt.Contains($oldLf)) {
                $hTxt = $hTxt.Replace($oldLf, $newLf)
                [System.IO.File]::WriteAllText($uxH, $hTxt, (New-Object System.Text.UTF8Encoding($false)))
                Write-Host "Parche NULL-guard HLS aplicado en $uxH" -ForegroundColor Cyan
            }
        }
    }
}
Write-Host "Proyecto Etapa 2.2 creado en $Out (18 archivos en src + CMakeLists.txt)" -ForegroundColor Green
Write-Host ""
Read-Host "Presiona Enter para cerrar"
    


# Parche automatico idempotente sobre UxPlay (evitar strlen(NULL) en airplay_video.c)
foreach ($uxV in @("C:\AirPlayDeps\uxplay\lib\airplay_video.c", "$Out\uxplay\lib\airplay_video.c")) {
    if (Test-Path -LiteralPath $uxV) {
        $vTxt = [System.IO.File]::ReadAllText($uxV)
        if ($vTxt.Contains('languages[count + 1].len = strlen(ptr);')) {
            $vTxt = $vTxt.Replace('languages[count + 1].len = strlen(ptr);', 'languages[count + 1].len = ptr ? strlen(ptr) : 0;')
            [System.IO.File]::WriteAllText($uxV, $vTxt, (New-Object System.Text.UTF8Encoding($false)))
            Write-Host "Parche strlen(NULL) aplicado en $uxV" -ForegroundColor Cyan
        }
    }
}
# === COMPILACION AUTOMATICA DE AIRPLAYRECEIVER.EXE ===
Write-Host "`n[4/4] Compilando AirPlayReceiver.exe..." -ForegroundColor Cyan
$buildSh = @(
    '#!/usr/bin/env bash'
    'set -e'
    'cd /c/AirPlayStage2'
    'rm -rf ffmpeg_install uxplay'
    'cp -r /c/AirPlayDeps/ffmpeg_install .'
    'cp -r /c/AirPlayDeps/uxplay .'
    'cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release'
    'cmake --build build'
    'if ldd /c/AirPlayStage2/build/AirPlayReceiver.exe | grep -qi mingw64; then'
    '  echo "ERROR: AirPlayReceiver.exe quedo dependiendo de DLLs de mingw64"'
    '  ldd /c/AirPlayStage2/build/AirPlayReceiver.exe | grep -i mingw64'
    '  exit 1'
    'fi'
    'echo "OK: AirPlayReceiver.exe 100% standalone"'
    'ls -lh /c/AirPlayStage2/build/AirPlayReceiver.exe'
) -join "`n"
[System.IO.File]::WriteAllText("$DepsRoot\build_airplay.sh", $buildSh + "`n", $Utf8NoBom)
Invoke-MsysBash "/c/AirPlayDeps/build_airplay.sh" "AirPlayReceiver build"

# Cerrar procesos residuales de MSYS2 (ej. gpg-agent/dirmngr) para no bloquear archivos
Get-CimInstance Win32_Process | Where-Object {
    $_.ExecutablePath -like "$MsysRoot\*"
} | ForEach-Object {
    Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
}

$builtExe = "$Out\build\AirPlayReceiver.exe"
if (-not (Test-Path -LiteralPath $builtExe)) {
    throw "No se encontro el ejecutable compilado en $builtExe"
}

$deskExe = Join-Path $env:USERPROFILE "Desktop\AirPlayReceiver.exe"
Copy-Item -LiteralPath $builtExe -Destination $deskExe -Force

$appDropDir   = Join-Path $env:APPDATA "AirDrop"
$installedExe = Join-Path $appDropDir "AirPlayReceiver.exe"
if (Test-Path -LiteralPath $appDropDir) {
    Get-Process -Name "AirPlayReceiver" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 300
    Copy-Item -LiteralPath $builtExe -Destination $installedExe -Force
    Start-Process -FilePath $installedExe
    Write-Host "Actualizado y reiniciado: $installedExe" -ForegroundColor Green
}

Write-Host "`n===================================================" -ForegroundColor Green
Write-Host " COMPILACION COMPLETADA" -ForegroundColor Green
Write-Host " Ejecutable listo:  $deskExe" -ForegroundColor Green
Write-Host " Desinstalador:     $UninstPath" -ForegroundColor Cyan
Write-Host "===================================================" -ForegroundColor Green