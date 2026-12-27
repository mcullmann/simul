#include "window_dock.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <shellapi.h>

#include <algorithm>
#include <utility>
#include <variant>

namespace {

using flutter::EncodableMap;
using flutter::EncodableValue;

// Nachrichten an das eigene Fenster. WM_APP + 1 und + 2 sind vergeben.
constexpr UINT kBarMessage = WM_APP + 3;
constexpr UINT kPlaceMessage = WM_APP + 4;

// So nah am Rand rastet ein schmales Fenster ein, in logischen Pixeln.
constexpr double kSnapDistance = 12;
// Breitere Fenster rasten nicht ein.
constexpr double kSnapWidth = 480;

template <typename T>
T Read(const EncodableMap& map, const char* key, T fallback) {
  const auto found = map.find(EncodableValue(key));
  if (found == map.end()) return fallback;
  const T* value = std::get_if<T>(&found->second);
  return value ? *value : fallback;
}

LONG Width(const RECT& rect) {
  return rect.right - rect.left;
}

LONG Height(const RECT& rect) {
  return rect.bottom - rect.top;
}

MONITORINFO MonitorOf(HWND window) {
  MONITORINFO info = {};
  info.cbSize = sizeof(info);
  ::GetMonitorInfo(::MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST),
                   &info);
  return info;
}

APPBARDATA BarData(HWND window) {
  APPBARDATA data = {};
  data.cbSize = sizeof(data);
  data.hWnd = window;
  return data;
}

}  // namespace

WindowDock::WindowDock(flutter::BinaryMessenger* messenger, HWND window)
    : window_(window) {
  channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "app.simul/dock",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const Call& call, Result result) {
    OnCall(call, std::move(result));
  });
}

WindowDock::~WindowDock() {
  // Sonst bliebe der Platz am Rand auch ohne Simul leer.
  Release();
}

void WindowDock::OnCall(const Call& call, Result result) {
  const std::string& method = call.method_name();
  if (method == "abilities") {
    result->Success(EncodableValue(EncodableMap{
        {EncodableValue("dock"), EncodableValue(true)},
        {EncodableValue("reserve"), EncodableValue(true)},
        {EncodableValue("framed"), EncodableValue(true)},
    }));
    return;
  }
  const EncodableMap* args =
      call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr;
  if (method == "dock" && args) {
    Wish wish;
    wish.right = Read<bool>(*args, "right", false);
    wish.reserve = Read<bool>(*args, "reserve", false);
    wish.list = Read<double>(*args, "list", 0);
    wish.total = Read<double>(*args, "total", 0);
    const bool usable = wish.list > 0 && wish.total >= wish.list;
    if (usable) Dock(wish);
    result->Success(EncodableValue(usable));
  } else if (method == "undock") {
    Undock();
    result->Success();
  } else if (method == "close") {
    result->Success();
    ::PostMessage(window_, WM_CLOSE, 0, 0);
  } else {
    result->NotImplemented();
  }
}

double WindowDock::Scale() const {
  return ::GetDpiForWindow(window_) / 96.0;
}

RECT WindowDock::Visible() const {
  RECT frame = {};
  if (FAILED(::DwmGetWindowAttribute(window_, DWMWA_EXTENDED_FRAME_BOUNDS,
                                     &frame, sizeof(frame))) ||
      Width(frame) <= 0) {
    ::GetWindowRect(window_, &frame);
  }
  return frame;
}

void WindowDock::Dock(const Wish& wish) {
  if (!docked_) {
    before_.length = sizeof(before_);
    ::GetWindowPlacement(window_, &before_);
    style_ = ::GetWindowLongPtr(window_, GWL_STYLE);
    docked_ = true;
    covered_ = false;
    if (::IsWindowVisible(window_) &&
        (::IsZoomed(window_) || ::IsIconic(window_))) {
      ::ShowWindow(window_, SW_RESTORE);
    }
    ::SetWindowLongPtr(window_, GWL_STYLE,
                       ::GetWindowLongPtr(window_, GWL_STYLE) &
                           ~static_cast<LONG_PTR>(WS_MAXIMIZEBOX));
  }
  wish_ = wish;
  Place();
}

void WindowDock::Undock() {
  if (!docked_) return;
  docked_ = false;
  Release();
  ::SetWindowLongPtr(window_, GWL_STYLE,
                     ::GetWindowLongPtr(window_, GWL_STYLE) |
                         (style_ & WS_MAXIMIZEBOX));
  // Nicht wieder an den Rand, wo es gleich von Neuem einrasten könnte.
  const MONITORINFO monitor = MonitorOf(window_);
  const LONG gap = static_cast<LONG>(48 * Scale());
  const LONG width = Width(before_.rcNormalPosition);
  const LONG height = Height(before_.rcNormalPosition);
  const LONG x =
      std::max(monitor.rcWork.left + gap,
               std::min(before_.rcNormalPosition.left,
                        monitor.rcWork.right - gap - width));
  const LONG y = std::max(monitor.rcWork.top,
                          std::min(before_.rcNormalPosition.top,
                                   monitor.rcWork.bottom - gap));
  ::SetWindowPos(window_, HWND_NOTOPMOST, x, y, width, height,
                 SWP_NOACTIVATE | SWP_FRAMECHANGED);
  if (before_.showCmd == SW_SHOWMAXIMIZED && ::IsWindowVisible(window_)) {
    ::ShowWindow(window_, SW_SHOWMAXIMIZED);
  }
}

void WindowDock::Reserve() {
  APPBARDATA data = BarData(window_);
  if (!registered_) {
    data.uCallbackMessage = kBarMessage;
    if (!::SHAppBarMessage(ABM_NEW, &data)) return;
    registered_ = true;
    bar_ = {};
  }
  const LONG width = static_cast<LONG>(wish_.list * Scale() + 0.5);
  const RECT screen = MonitorOf(window_).rcMonitor;
  data.uEdge = wish_.right ? ABE_RIGHT : ABE_LEFT;
  data.rc = screen;
  const auto narrow = [&] {
    if (wish_.right) {
      data.rc.left = data.rc.right - width;
    } else {
      data.rc.right = data.rc.left + width;
    }
  };
  narrow();
  // Windows rückt den Platz neben die Leisten, die schon da sind.
  ::SHAppBarMessage(ABM_QUERYPOS, &data);
  narrow();
  // Dasselbe noch einmal anzumelden löste nur neue Nachrichten aus.
  if (::EqualRect(&data.rc, &bar_)) return;
  ::SHAppBarMessage(ABM_SETPOS, &data);
  bar_ = data.rc;
}

void WindowDock::Release() {
  if (!registered_) return;
  APPBARDATA data = BarData(window_);
  ::SHAppBarMessage(ABM_REMOVE, &data);
  registered_ = false;
  bar_ = {};
}

void WindowDock::PlaceSoon() {
  ::PostMessage(window_, kPlaceMessage, 0, 0);
}

void WindowDock::Place() {
  // Solange das Fenster nicht zu sehen ist, soll auch kein Platz frei bleiben.
  if (!docked_ || placing_ || !::IsWindowVisible(window_) ||
      ::IsIconic(window_)) {
    return;
  }
  placing_ = true;
  if (wish_.reserve) {
    Reserve();
  } else {
    Release();
  }
  const MONITORINFO monitor = MonitorOf(window_);
  RECT target = registered_ ? bar_ : monitor.rcWork;
  const LONG width =
      std::min(static_cast<LONG>(wish_.total * Scale() + 0.5),
               Width(monitor.rcMonitor));
  if (wish_.right) {
    target.left = target.right - width;
  } else {
    target.right = target.left + width;
  }
  // Der Rahmen zum Greifen ist unsichtbar und ragt über den Rand hinaus.
  RECT outer = {};
  ::GetWindowRect(window_, &outer);
  const RECT seen = Visible();
  target.left -= seen.left - outer.left;
  target.top -= seen.top - outer.top;
  target.right += outer.right - seen.right;
  target.bottom += outer.bottom - seen.bottom;
  // Aufgeklappt soll der Chat nichts verdecken, woran man gerade arbeitet.
  const bool open = wish_.total > wish_.list;
  ::SetWindowPos(window_, open || covered_ ? HWND_NOTOPMOST : HWND_TOPMOST,
                 target.left, target.top, Width(target), Height(target),
                 SWP_NOACTIVATE | SWP_FRAMECHANGED);
  placing_ = false;
}

void WindowDock::OnBarNotice(WPARAM notice, LPARAM lparam) {
  switch (notice) {
    case ABN_POSCHANGED:
      PlaceSoon();
      break;
    case ABN_FULLSCREENAPP:
      covered_ = lparam != 0;
      if (covered_) {
        // Filme und Spiele liegen darüber.
        ::SetWindowPos(window_, HWND_BOTTOM, 0, 0, 0, 0,
                       SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
      } else {
        PlaceSoon();
      }
      break;
  }
}

bool WindowDock::OnMessage(UINT message, WPARAM wparam, LPARAM lparam) {
  static const UINT taskbar_created =
      ::RegisterWindowMessageW(L"TaskbarCreated");
  if (message == kBarMessage) {
    if (registered_) OnBarNotice(wparam, lparam);
    return true;
  }
  if (message == kPlaceMessage) {
    Place();
    return true;
  }
  if (message == taskbar_created) {
    // Der Explorer ist neu gestartet und kennt die Anmeldung nicht mehr.
    registered_ = false;
    PlaceSoon();
    return false;
  }
  switch (message) {
    case WM_ENTERSIZEMOVE:
      OnMoveStart();
      break;
    case WM_SIZING:
      sizing_ = true;
      break;
    case WM_MOVING:
      moving_ = true;
      break;
    case WM_EXITSIZEMOVE:
      OnMoveEnd();
      break;
    case WM_SHOWWINDOW:
      if (docked_) {
        if (wparam) {
          PlaceSoon();
        } else {
          Release();
        }
      }
      break;
    case WM_SIZE:
      // Wieder da, nachdem es in der Taskleiste lag.
      if (docked_ && wparam == SIZE_RESTORED && !placing_ && !sizing_) {
        PlaceSoon();
      } else if (docked_ && wparam == SIZE_MINIMIZED) {
        Release();
      }
      break;
    case WM_ACTIVATE:
      if (registered_) {
        APPBARDATA data = BarData(window_);
        ::SHAppBarMessage(ABM_ACTIVATE, &data);
      }
      break;
    case WM_WINDOWPOSCHANGED:
      if (registered_) {
        APPBARDATA data = BarData(window_);
        ::SHAppBarMessage(ABM_WINDOWPOSCHANGED, &data);
      }
      break;
    case WM_DPICHANGED:
    case WM_DISPLAYCHANGE:
      if (docked_) PlaceSoon();
      break;
    case WM_SETTINGCHANGE:
      // Mit eigenem Platz meldet sich Windows über kBarMessage.
      if (docked_ && !registered_ && wparam == SPI_SETWORKAREA) PlaceSoon();
      break;
  }
  return false;
}

void WindowDock::OnMoveStart() {
  start_ = Visible();
  sizing_ = false;
  moving_ = false;
}

void WindowDock::OnMoveEnd() {
  const bool sizing = std::exchange(sizing_, false);
  const bool moving = std::exchange(moving_, false);
  if (!sizing && !moving) return;
  const RECT now = Visible();
  const char* side = wish_.right ? "right" : "left";
  if (docked_ && sizing) {
    if (Width(now) == Width(start_)) {
      Place();
    } else {
      TellMoved(side, Width(now));
    }
    return;
  }
  if (sizing) return;

  // Zieht man bis an den Rand, macht Windows das Fenster schon halb so breit
  // wie den Bildschirm. Deshalb zählt die Breite von vorher.
  if (!docked_ && Width(start_) > kSnapWidth * Scale()) return;
  const RECT free = MonitorOf(window_).rcWork;
  const LONG near_edge = static_cast<LONG>(kSnapDistance * Scale());
  // Mit eigenem Platz endet der freie Bereich neben Simul.
  const LONG left = registered_ && !wish_.right ? bar_.left : free.left;
  const LONG right = registered_ && wish_.right ? bar_.right : free.right;
  const char* edge = nullptr;
  if (!::IsZoomed(window_)) {
    if (now.left <= left + near_edge) {
      edge = "left";
    } else if (now.right >= right - near_edge) {
      edge = "right";
    }
  }
  if (!docked_ && !edge) return;
  if (docked_ && edge && (edge[0] == 'r') == wish_.right) {
    Place();
    return;
  }
  TellMoved(edge, Width(start_));
}

void WindowDock::TellMoved(const char* edge, int pixels) {
  channel_->InvokeMethod(
      "moved",
      std::make_unique<EncodableValue>(EncodableMap{
          {EncodableValue("edge"),
           edge ? EncodableValue(std::string(edge)) : EncodableValue()},
          {EncodableValue("width"), EncodableValue(pixels / Scale())},
      }));
}
