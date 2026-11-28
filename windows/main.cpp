// SnowScreen for Windows: a tray app with a click-through overlay on the primary monitor.
#include <windows.h>
#include <shellapi.h>
#include <wtsapi32.h>
#include <algorithm>
#include <cstdio>
#include <memory>
#include <string>
#include "graphics.hpp"
#include "windows.hpp"

#ifndef CREATE_WAITABLE_TIMER_HIGH_RESOLUTION
#define CREATE_WAITABLE_TIMER_HIGH_RESOLUTION 0x00000002
#endif

namespace {

constexpr UINT trayMessage = WM_APP + 1;
enum Command : UINT { toggleSnow = 1, blowSnow, amountLight, amountNormal, amountHeavy, togglePiles, toggleStartup, quit };
enum PauseReason : unsigned { locked = 1, suspended = 2, displayOff = 4, batterySaver = 8 };
constexpr DWORD awayAfter = 5 * 60 * 1000;   // no input for this long: nobody is watching
const wchar_t* const settingsKey = L"Software\\SnowScreen";
const wchar_t* const runKey = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";

DWORD readSetting(const wchar_t* name, DWORD fallback) {
    DWORD value = 0, size = sizeof value;
    return RegGetValueW(HKEY_CURRENT_USER, settingsKey, name, RRF_RT_REG_DWORD, nullptr, &value, &size) == ERROR_SUCCESS
        ? value : fallback;
}
void writeSetting(const wchar_t* name, DWORD value) {
    RegSetKeyValueW(HKEY_CURRENT_USER, settingsKey, name, REG_DWORD, &value, sizeof value);
}
bool startsWithWindows() {
    return RegGetValueW(HKEY_CURRENT_USER, runKey, L"SnowScreen", RRF_RT_REG_SZ, nullptr, nullptr, nullptr) == ERROR_SUCCESS;
}
bool setStartsWithWindows(bool on) {
    if (!on) return RegDeleteKeyValueW(HKEY_CURRENT_USER, runKey, L"SnowScreen") == ERROR_SUCCESS;
    wchar_t path[MAX_PATH] = {};
    const DWORD length = GetModuleFileNameW(nullptr, path, MAX_PATH);
    if (length == 0 || length == MAX_PATH) return false;
    const std::wstring command = L"\"" + std::wstring(path) + L"\"";
    return RegSetKeyValueW(HKEY_CURRENT_USER, runKey, L"SnowScreen", REG_SZ, command.c_str(),
                           static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t))) == ERROR_SUCCESS;
}

double seconds() {
    LARGE_INTEGER count, frequency;
    QueryPerformanceCounter(&count);
    QueryPerformanceFrequency(&frequency);
    return static_cast<double>(count.QuadPart) / static_cast<double>(frequency.QuadPart);
}

// a blue snowflake, visible on light and dark taskbars alike
HICON makeIcon() {
    const std::vector<uint8_t> pixels = snow::sprite(snow::Kind::crystal);
    const int size = 32;
    BITMAPV5HEADER header = {};
    header.bV5Size = sizeof header; header.bV5Width = size; header.bV5Height = -size; header.bV5Planes = 1;
    header.bV5BitCount = 32; header.bV5Compression = BI_BITFIELDS;
    header.bV5RedMask = 0x00FF0000; header.bV5GreenMask = 0x0000FF00; header.bV5BlueMask = 0x000000FF;
    header.bV5AlphaMask = 0xFF000000;
    void* bits = nullptr;
    HBITMAP color = CreateDIBSection(nullptr, reinterpret_cast<BITMAPINFO*>(&header), DIB_RGB_COLORS, &bits, nullptr, 0);
    if (!color) return LoadIconW(nullptr, IDI_APPLICATION);
    auto* out = static_cast<DWORD*>(bits);
    for (int y = 0; y < size; ++y)
        for (int x = 0; x < size; ++x) {
            int alpha = 0;
            for (int j = 0; j < 2; ++j)
                for (int i = 0; i < 2; ++i) alpha = std::max(alpha, int(pixels[((y * 2 + j) * 64 + x * 2 + i) * 4 + 3]));
            out[y * size + x] = (static_cast<DWORD>(alpha) << 24) | 0x004A9BE8;
        }
    HBITMAP mask = CreateBitmap(size, size, 1, 1, nullptr);
    ICONINFO info = {TRUE, 0, 0, mask, color};
    HICON icon = CreateIconIndirect(&info);
    DeleteObject(mask);
    DeleteObject(color);
    return icon;
}

class App {
public:
    HWND controller = nullptr;
    bool running = true;

    bool start(HINSTANCE instance);
    void run(double stopAfter);
    LRESULT handle(HWND window, UINT message, WPARAM wParam, LPARAM lParam);
    ~App() { removeTray(); }

private:
    HINSTANCE instance = nullptr;
    HWND overlay = nullptr;
    HICON icon = nullptr;
    HANDLE timer = nullptr;
    std::unique_ptr<Graphics> graphics;
    std::unique_ptr<snow::World> world;
    snow::DrawList list;
    snow::Polling polling;
    std::vector<snow::Snapshot> lastWindows;
    snow::Rect screen, usable;
    float scale = 1;
    UINT pixelWidth = 0, pixelHeight = 0;
    double lastTime = -1;
    POINT lastCursor = {};
    bool hasCursor = false, resting = false, on = true, piles = true;
    bool visible = false, altMasked = false, away = false;
    snow::Amount amount = snow::Amount::normal;
    unsigned pauses = 0;
    UINT taskbarCreated = 0;

    bool paused() const { return pauses != 0 || !on; }
    bool rebuild();
    bool measureScreen();
    void tick();
    void pause(unsigned reason);
    void resume(unsigned reason);
    // while nothing is drawn the overlay is hidden: a topmost window over a game or video costs it speed
    void blank() { if (graphics && !graphics->clear()) graphics.reset(); setVisible(false); }
    void setVisible(bool value) {
        if (visible == value || !overlay) return;
        visible = value;
        ShowWindow(overlay, value ? SW_SHOWNOACTIVATE : SW_HIDE);
        if (value) SetWindowPos(overlay, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE);
    }
    void addTray();
    void removeTray();
    void showMenu();
    void command(UINT id);
};

App* theApp = nullptr;

LRESULT CALLBACK controllerProcedure(HWND window, UINT message, WPARAM wParam, LPARAM lParam) {
    return theApp ? theApp->handle(window, message, wParam, lParam) : DefWindowProcW(window, message, wParam, lParam);
}

bool App::measureScreen() {
    const float newScale = GetDpiForSystem() / 96.0f;
    const UINT w = static_cast<UINT>(GetSystemMetrics(SM_CXSCREEN)), h = static_cast<UINT>(GetSystemMetrics(SM_CYSCREEN));
    RECT area = {};
    SystemParametersInfoW(SPI_GETWORKAREA, 0, &area, 0);
    usable = {area.left / newScale, area.top / newScale, (area.right - area.left) / newScale, (area.bottom - area.top) / newScale};
    const bool changed = w != pixelWidth || h != pixelHeight || newScale != scale;
    pixelWidth = w; pixelHeight = h; scale = newScale;
    screen = {0, 0, w / newScale, h / newScale};
    return changed;
}

/// Creates the graphics again, and the snow too if the screen changed size.
bool App::rebuild() {
    graphics.reset();
    SetWindowPos(overlay, HWND_TOPMOST, 0, 0, pixelWidth, pixelHeight, SWP_NOACTIVATE);
    graphics = std::make_unique<Graphics>();
    if (!graphics->create(overlay, pixelWidth, pixelHeight, scale * 96)) { graphics.reset(); return false; }
    if (!world || world->width != screen.w || world->height != screen.h) {
        LARGE_INTEGER seed;
        QueryPerformanceCounter(&seed);
        world = std::make_unique<snow::World>(screen.w, screen.h, 0.0f, static_cast<uint64_t>(seed.QuadPart), amount);
        world->setPilesSnow(piles);
        lastWindows.clear();
    }
    polling.force();
    lastTime = -1;
    return true;
}

bool App::start(HINSTANCE module) {
    instance = module;
    amount = static_cast<snow::Amount>(std::min<DWORD>(readSetting(L"Amount", 1), 2));
    piles = readSetting(L"Piles", 1) != 0;

    WNDCLASSW controllerClass = {};
    controllerClass.lpfnWndProc = controllerProcedure;
    controllerClass.hInstance = instance;
    controllerClass.lpszClassName = L"SnowScreenController";
    WNDCLASSW overlayClass = {};
    overlayClass.lpfnWndProc = DefWindowProcW;
    overlayClass.hInstance = instance;
    overlayClass.lpszClassName = L"SnowScreenOverlay";
    if (!RegisterClassW(&controllerClass) || !RegisterClassW(&overlayClass)) return false;
    // never shown; it owns the tray menu and hears the system's broadcasts
    controller = CreateWindowExW(WS_EX_TOOLWINDOW, controllerClass.lpszClassName, L"SnowScreen", WS_POPUP,
                                 0, 0, 0, 0, nullptr, nullptr, instance, nullptr);
    // layered + transparent: every click goes through to whatever is underneath
    overlay = CreateWindowExW(WS_EX_NOREDIRECTIONBITMAP | WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOPMOST |
                                  WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
                              overlayClass.lpszClassName, L"SnowScreen", WS_POPUP, 0, 0, 0, 0, nullptr, nullptr,
                              instance, nullptr);
    if (!controller || !overlay) return false;
    SetLayeredWindowAttributes(overlay, 0, 255, LWA_ALPHA);
    measureScreen();
    if (!rebuild()) return false;
    setVisible(true);

    icon = makeIcon();
    taskbarCreated = RegisterWindowMessageW(L"TaskbarCreated");
    addTray();
    WTSRegisterSessionNotification(controller, NOTIFY_FOR_THIS_SESSION);
    RegisterPowerSettingNotification(controller, &GUID_CONSOLE_DISPLAY_STATE, DEVICE_NOTIFY_WINDOW_HANDLE);
    RegisterPowerSettingNotification(controller, &GUID_POWER_SAVING_STATUS, DEVICE_NOTIFY_WINDOW_HANDLE);
    timer = CreateWaitableTimerExW(nullptr, nullptr, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, TIMER_ALL_ACCESS);
    if (!timer) timer = CreateWaitableTimerW(nullptr, FALSE, nullptr);

    // on by default; afterwards the user's own choice stands
    if (readSetting(L"StartupSet", 0) == 0 && setStartsWithWindows(true)) writeSetting(L"StartupSet", 1);
    return timer != nullptr;
}

void App::tick() {
    const double now = seconds();
    const double elapsed = lastTime < 0 ? 1.0 / 60 : now - lastTime;
    lastTime = now;
    LASTINPUTINFO input = {sizeof(LASTINPUTINFO), 0};
    away = GetLastInputInfo(&input) && GetTickCount() - input.dwTime >= awayAfter;
    if (away) {
        if (visible) blank();
        return;
    }
    if (!graphics && !rebuild()) return;   // after a lost device; tried again next tick

    const bool pointerDown = (GetAsyncKeyState(GetSystemMetrics(SM_SWAPBUTTON) ? VK_RBUTTON : VK_LBUTTON) & 0x8000) != 0;
    if (polling.shouldRead(now, pointerDown)) {
        const auto windows = listWindows(scale);
        if (snow::hasFullScreen(windows, screen) || snow::hidesAllSnow(windows, usable, 0)) {
            if (!resting) blank();
            resting = true;
        } else {
            if (resting || elapsed > 0.5) world->settle();   // neither a rest nor a stall is motion
            resting = false;
            if (world->sync(windows, switchedDesktop(lastWindows, windows), polling.stale)) polling.noteMovement(now);
            SetWindowPos(overlay, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE);
        }
        lastWindows = windows;
    }
    if (resting || !graphics) return;

    POINT cursor = {};
    if (GetCursorPos(&cursor)) {
        const bool moved = hasCursor && (cursor.x != lastCursor.x || cursor.y != lastCursor.y);
        const bool alt = (GetAsyncKeyState(VK_MENU) & 0x8000) != 0;
        if (!alt) altMasked = false;
        if (moved && alt) {
            world->sweep({cursor.x / scale, cursor.y / scale}, (cursor.x - lastCursor.x) / scale);
            if (!altMasked) {
                // an unused key while Alt is down, so releasing Alt does not open the front app's menu bar
                INPUT keys[2] = {};
                keys[0].type = keys[1].type = INPUT_KEYBOARD;
                keys[0].ki.wVk = keys[1].ki.wVk = 0xFF;
                keys[1].ki.dwFlags = KEYEVENTF_KEYUP;
                SendInput(2, keys, sizeof(INPUT));
                altMasked = true;
            }
        }
        lastCursor = cursor;
        hasCursor = true;
    }
    world->step(static_cast<float>(std::clamp(elapsed, 0.001, 0.05)));
    snow::buildDrawList(*world, list);
    if (!graphics->draw(list)) graphics.reset();
    else setVisible(true);
}

void App::run(double stopAfter) {
    const double began = seconds();
    bool armed = false;
    while (running) {
        if (stopAfter > 0 && seconds() - began > stopAfter) break;
        if (!paused() && !armed) {
            // battery first: snow drifts slowly, only moving windows need 60; look twice a second when nobody is there
            const int rate = away ? 2 : polling.isQuick(seconds()) ? 60 : resting ? 5 : 30;
            LARGE_INTEGER due;
            due.QuadPart = -(10000000LL / rate);
            armed = SetWaitableTimer(timer, &due, 0, nullptr, nullptr, FALSE) != 0;
        }
        const DWORD result = MsgWaitForMultipleObjects(armed ? 1 : 0, &timer, FALSE, INFINITE, QS_ALLINPUT);
        if (armed && result == WAIT_OBJECT_0) {
            armed = false;
            if (!paused()) tick();
        }
        MSG message;
        while (PeekMessageW(&message, nullptr, 0, 0, PM_REMOVE)) {
            if (message.message == WM_QUIT) running = false;
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
    }
}

void App::pause(unsigned reason) {
    if (!paused()) blank();
    pauses |= reason;
}

void App::resume(unsigned reason) {
    if (!(pauses & reason)) return;
    pauses &= ~reason;
    if (pauses == 0 && world) {
        world->settle();
        polling.force();
        lastTime = -1;
    }
}

void App::addTray() {
    NOTIFYICONDATAW data = {};
    data.cbSize = sizeof data;
    data.hWnd = controller;
    data.uID = 1;
    data.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
    data.uCallbackMessage = trayMessage;
    data.hIcon = icon;
    wcscpy_s(data.szTip, L"눈 오는 화면");
    Shell_NotifyIconW(NIM_ADD, &data);
}

void App::removeTray() {
    NOTIFYICONDATAW data = {};
    data.cbSize = sizeof data;
    data.hWnd = controller;
    data.uID = 1;
    Shell_NotifyIconW(NIM_DELETE, &data);
}

void App::showMenu() {
    HMENU menu = CreatePopupMenu(), amounts = CreatePopupMenu();
    if (pauses & batterySaver) AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, L"절전 모드라 쉬는 중");
    AppendMenuW(menu, MF_STRING, toggleSnow, on ? L"눈 끄기" : L"눈 켜기");
    AppendMenuW(menu, MF_STRING | (on ? 0 : MF_GRAYED), blowSnow, L"눈 날리기");
    AppendMenuW(amounts, MF_STRING, amountLight, L"적게");
    AppendMenuW(amounts, MF_STRING, amountNormal, L"보통");
    AppendMenuW(amounts, MF_STRING, amountHeavy, L"많이");
    CheckMenuRadioItem(amounts, amountLight, amountHeavy, amountLight + static_cast<UINT>(amount), MF_BYCOMMAND);
    AppendMenuW(menu, MF_POPUP, reinterpret_cast<UINT_PTR>(amounts), L"눈 양");
    AppendMenuW(menu, MF_STRING | (piles ? MF_CHECKED : 0), togglePiles, L"창에 눈 쌓기");
    AppendMenuW(menu, MF_STRING | (startsWithWindows() ? MF_CHECKED : 0), toggleStartup, L"Windows 켤 때 자동 실행");
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING, quit, L"종료");
    POINT at = {};
    GetCursorPos(&at);
    SetForegroundWindow(controller);   // so the menu closes when the user clicks elsewhere
    const UINT chosen = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, at.x, at.y, 0, controller, nullptr);
    DestroyMenu(menu);
    if (chosen) command(chosen);
}

void App::command(UINT id) {
    switch (id) {
    case toggleSnow:
        if (on) {
            blank();
            on = false;
            world.reset();
        } else {
            on = true;
            measureScreen();
            rebuild();
            if (pauses) blank();
        }
        break;
    case blowSnow: if (world) world->blow(); break;
    case amountLight: case amountNormal: case amountHeavy:
        amount = static_cast<snow::Amount>(id - amountLight);
        if (world) world->setAmount(amount);
        writeSetting(L"Amount", static_cast<DWORD>(amount));
        break;
    case togglePiles:
        piles = !piles;
        if (world) world->setPilesSnow(piles);
        writeSetting(L"Piles", piles ? 1 : 0);
        break;
    case toggleStartup: setStartsWithWindows(!startsWithWindows()); break;
    case quit: running = false; PostQuitMessage(0); break;
    }
}

LRESULT App::handle(HWND window, UINT message, WPARAM wParam, LPARAM lParam) {
    if (message == taskbarCreated && taskbarCreated != 0) { addTray(); return 0; }
    switch (message) {
    case trayMessage:
        if (LOWORD(lParam) == WM_LBUTTONUP || LOWORD(lParam) == WM_RBUTTONUP) showMenu();
        return 0;
    case WM_WTSSESSION_CHANGE:
        if (wParam == WTS_SESSION_LOCK) pause(locked);
        if (wParam == WTS_SESSION_UNLOCK) resume(locked);
        return 0;
    case WM_POWERBROADCAST:
        if (wParam == PBT_APMSUSPEND) pause(suspended);
        if (wParam == PBT_APMRESUMEAUTOMATIC || wParam == PBT_APMRESUMESUSPEND) resume(suspended);
        if (wParam == PBT_POWERSETTINGCHANGE) {
            const auto* setting = reinterpret_cast<const POWERBROADCAST_SETTING*>(lParam);
            const DWORD value = *reinterpret_cast<const DWORD*>(setting->Data);
            if (setting->PowerSetting == GUID_CONSOLE_DISPLAY_STATE) value == 0 ? pause(displayOff) : resume(displayOff);
            if (setting->PowerSetting == GUID_POWER_SAVING_STATUS) value != 0 ? pause(batterySaver) : resume(batterySaver);
        }
        return TRUE;
    case WM_DISPLAYCHANGE:
    case WM_DPICHANGED:
    case WM_SETTINGCHANGE:
        if (overlay && on && measureScreen()) rebuild();   // start over only if the screen itself changed
        return 0;
    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(window, message, wParam, lParam);
}

/// Draws a known scene off screen and checks pixels; used by the build server.
int selfTest(const wchar_t* report) {
    FILE* out = nullptr;
    if (_wfopen_s(&out, report, L"w") != 0 || !out) return 2;
    int failures = 0;
    auto check = [&](bool ok, const char* what) {
        std::fprintf(out, "%s %s\n", ok ? "ok  " : "FAIL", what);
        if (!ok) ++failures;
    };
    Graphics graphics;
    check(graphics.create(nullptr, 400, 400, 96), "create off-screen graphics");
    if (failures == 0) {
        snow::World world(400, 400, 0, 2);
        world.flakes.clear();
        world.sync({{1, {100, 200, 200, 100}}});
        world.windows[0].pile.fill(1);
        for (float y : {50.5f, 250.5f}) {
            snow::Flake flake = snow::Flake::grain(world.rng);
            flake.z = 0.5f;
            flake.kind = snow::Kind::soft;
            flake.pos = {200.5f, y};
            world.flakes.push_back(flake);
        }
        snow::DrawList list;
        snow::buildDrawList(world, list);
        check(graphics.draw(list), "draw");
        std::array<BYTE, 4> flake{}, hidden{}, pile{}, empty{};
        check(graphics.pixel(200, 50, flake) && graphics.pixel(200, 250, hidden) && graphics.pixel(200, 197, pile) &&
              graphics.pixel(20, 20, empty), "read pixels");
        std::fprintf(out, "flake %d %d %d %d\n", flake[0], flake[1], flake[2], flake[3]);
        std::fprintf(out, "hidden %d pile %d empty %d\n", hidden[3], pile[3], empty[3]);
        check(flake[3] > 0, "a flake in the open shows");
        check(flake[0] <= flake[3] + 2, "its colour is premultiplied");
        check(hidden[3] == 0, "a flake behind a window is hidden");
        check(pile[3] > 200, "snow lies on the window");
        check(empty[3] == 0, "the rest is transparent");
        std::fprintf(out, "windows listed: %zu\n", listWindows(1).size());
    }
    std::fprintf(out, "%d failures\n", failures);
    std::fclose(out);
    return failures == 0 ? 0 : 1;
}

}  // namespace

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR, int) {
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    int count = 0;
    LPWSTR* arguments = CommandLineToArgvW(GetCommandLineW(), &count);
    const std::wstring first = count > 1 ? arguments[1] : L"";
    if (first == L"--selftest" && count > 2) return selfTest(arguments[2]);
    const double stopAfter = first == L"--smoke" ? 5.0 : 0.0;   // run briefly, then leave (build server)

    HANDLE once = CreateMutexW(nullptr, TRUE, L"Local\\SnowScreen");
    if (once && GetLastError() == ERROR_ALREADY_EXISTS) return 0;
    App app;
    theApp = &app;
    if (!app.start(instance)) {
        if (stopAfter == 0) MessageBoxW(nullptr, L"그래픽을 준비하지 못해 눈 오는 화면을 켤 수 없어요.", L"SnowScreen", MB_ICONERROR);
        return 1;
    }
    if (stopAfter > 0) setStartsWithWindows(false);
    app.run(stopAfter);
    theApp = nullptr;
    return 0;
}
