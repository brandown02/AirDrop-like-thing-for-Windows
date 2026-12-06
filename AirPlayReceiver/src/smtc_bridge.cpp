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