// What the snow needs to know about other windows: their bounds, never their titles or contents.
#pragma once
#include <windows.h>
#include <vector>
#include "snow.hpp"

/// Top-level windows, back to front, in layout units (pixels / scale) of the primary monitor.
std::vector<snow::Snapshot> listWindows(float scale);
/// True when a window we knew is still open but hidden by the system: a virtual desktop switch.
bool switchedDesktop(const std::vector<snow::Snapshot>& before, const std::vector<snow::Snapshot>& now);
