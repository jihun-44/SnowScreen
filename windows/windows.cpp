#include "windows.hpp"
#include <dwmapi.h>
#include <algorithm>
#include <cwchar>

namespace {

bool isCloaked(HWND window) {
    int cloaked = 0;
    return SUCCEEDED(DwmGetWindowAttribute(window, DWMWA_CLOAKED, &cloaked, sizeof cloaked)) && cloaked != 0;
}

struct Collector { std::vector<snow::Snapshot> found; float scale; };

BOOL CALLBACK collect(HWND window, LPARAM parameter) {
    auto& collector = *reinterpret_cast<Collector*>(parameter);
    if (!IsWindowVisible(window) || IsIconic(window)) return TRUE;
    DWORD process = 0;
    GetWindowThreadProcessId(window, &process);
    if (process == GetCurrentProcessId()) return TRUE;
    const LONG_PTR style = GetWindowLongPtrW(window, GWL_EXSTYLE);
    if (style & WS_EX_TRANSPARENT) return TRUE;   // other click-through overlays
    if (style & WS_EX_LAYERED) {
        BYTE alpha = 255;
        DWORD flags = 0;
        if (GetLayeredWindowAttributes(window, nullptr, &alpha, &flags) && (flags & LWA_ALPHA) && alpha < 13) return TRUE;
    }
    wchar_t name[64] = {};
    GetClassNameW(window, name, 64);
    for (const wchar_t* shell : {L"Progman", L"WorkerW", L"Shell_TrayWnd", L"Shell_SecondaryTrayWnd"})
        if (std::wcscmp(name, shell) == 0) return TRUE;
    if (isCloaked(window)) return TRUE;
    RECT r = {};
    // the visible frame, without the invisible resize borders
    if (FAILED(DwmGetWindowAttribute(window, DWMWA_EXTENDED_FRAME_BOUNDS, &r, sizeof r)) && !GetWindowRect(window, &r))
        return TRUE;
    const float s = collector.scale;
    snow::Rect frame{r.left / s, r.top / s, (r.right - r.left) / s, (r.bottom - r.top) / s};
    if (frame.w < 80 || frame.h < 40) return TRUE;
    collector.found.push_back({static_cast<uint64_t>(reinterpret_cast<uintptr_t>(window)), frame});
    return TRUE;
}

}  // namespace

std::vector<snow::Snapshot> listWindows(float scale) {
    Collector collector{{}, scale};
    EnumWindows(collect, reinterpret_cast<LPARAM>(&collector));
    std::reverse(collector.found.begin(), collector.found.end());   // EnumWindows runs front to back
    return collector.found;
}

bool switchedDesktop(const std::vector<snow::Snapshot>& before, const std::vector<snow::Snapshot>& now) {
    for (const auto& old : before) {
        if (std::any_of(now.begin(), now.end(), [&](const snow::Snapshot& s) { return s.id == old.id; })) continue;
        HWND window = reinterpret_cast<HWND>(static_cast<uintptr_t>(old.id));
        if (IsWindow(window) && !IsIconic(window) && isCloaked(window)) return true;
    }
    return false;
}
