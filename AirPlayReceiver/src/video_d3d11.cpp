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
