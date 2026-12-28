#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {

// Beendet Simul aus der Fensterschleife heraus. Käme es direkt aus dem Aufruf
// von Dart, verschwände der Kanal mitten in seiner eigenen Arbeit.
constexpr UINT kQuitMessage = WM_APP + 2;

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project, bool hidden)
    : hidden_(hidden), project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  native_channels_ = std::make_unique<NativeChannels>(
      flutter_controller_->engine()->messenger(), GetHandle(),
      WindowActions{
          [this](bool keep) { SetKeepRunning(keep); },
          [this] { BringToFront(); },
          [this] { ::PostMessage(GetHandle(), kQuitMessage, 0, 0); },
      });
  dock_ = std::make_unique<WindowDock>(
      flutter_controller_->engine()->messenger(), GetHandle());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (!hidden_) this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

UINT FlutterWindow::ShowMessage() {
  static const UINT message = ::RegisterWindowMessageW(L"app.simul.client.show");
  return message;
}

void FlutterWindow::SetKeepRunning(bool keep) {
  keep_running_ = keep;
  if (keep) {
    if (!tray_icon_) tray_icon_ = std::make_unique<TrayIcon>(GetHandle());
    return;
  }
  tray_icon_ = nullptr;
  // Ohne Fenster und ohne Symbol fände niemand mehr zurück.
  if (hidden_) BringToFront();
}

void FlutterWindow::BringToFront() {
  hidden_ = false;
  const HWND window = GetHandle();
  ::ShowWindow(window, ::IsIconic(window) ? SW_RESTORE : SW_SHOW);
  ::SetForegroundWindow(window);
}

void FlutterWindow::OnDestroy() {
  tray_icon_ = nullptr;
  dock_ = nullptr;
  native_channels_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Vor Flutter, das auf WM_CLOSE hin das Programm beenden würde.
  if (message == WM_CLOSE && keep_running_) {
    ::ShowWindow(hwnd, SW_HIDE);
    if (native_channels_) native_channels_->TellHidden();
    return 0;
  }
  if (message == kQuitMessage) {
    ::DestroyWindow(hwnd);
    return 0;
  }
  if (message == ShowMessage()) {
    BringToFront();
    return 0;
  }
  if (message == TrayIcon::kMessage && tray_icon_) {
    switch (tray_icon_->OnMessage(lparam)) {
      case TrayIcon::Action::kShow:
        BringToFront();
        break;
      case TrayIcon::Action::kQuit:
        ::PostMessage(hwnd, kQuitMessage, 0, 0);
        break;
      case TrayIcon::Action::kNone:
        break;
    }
    return 0;
  }
  static const UINT taskbar_created =
      ::RegisterWindowMessageW(L"TaskbarCreated");
  if (message == taskbar_created && tray_icon_) tray_icon_->Add();

  if (dock_ && dock_->OnMessage(message, wparam, lparam)) return 0;

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_HOTKEY:
      if (native_channels_) {
        native_channels_->OnHotkey(static_cast<int>(wparam));
        return 0;
      }
      break;
    case WM_TIMER:
      if (native_channels_ && native_channels_->OnTimer(wparam)) return 0;
      break;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
