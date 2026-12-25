#include "tray_icon.h"

#include <strsafe.h>

#include "resource.h"

namespace {

constexpr UINT kShowItem = 1;
constexpr UINT kQuitItem = 2;

}  // namespace

TrayIcon::TrayIcon(HWND window) {
  data_.cbSize = sizeof(data_);
  data_.hWnd = window;
  data_.uID = 1;
  data_.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  data_.uCallbackMessage = kMessage;
  data_.hIcon =
      ::LoadIcon(::GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  ::StringCchCopyW(data_.szTip, ARRAYSIZE(data_.szTip), L"Simul");
  Add();
}

TrayIcon::~TrayIcon() {
  ::Shell_NotifyIconW(NIM_DELETE, &data_);
}

void TrayIcon::Add() {
  ::Shell_NotifyIconW(NIM_ADD, &data_);
}

TrayIcon::Action TrayIcon::OnMessage(LPARAM lparam) {
  const UINT event = LOWORD(lparam);
  if (event == WM_LBUTTONUP) return Action::kShow;
  if (event != WM_RBUTTONUP) return Action::kNone;

  HMENU menu = ::CreatePopupMenu();
  if (!menu) return Action::kNone;
  ::AppendMenuW(menu, MF_STRING, kShowItem, L"Simul \u00F6ffnen");
  ::AppendMenuW(menu, MF_STRING, kQuitItem, L"Beenden");
  POINT cursor;
  ::GetCursorPos(&cursor);
  // Sonst bliebe das Menü offen, wenn man daneben klickt.
  ::SetForegroundWindow(data_.hWnd);
  const UINT chosen = static_cast<UINT>(::TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, cursor.x, cursor.y,
      0, data_.hWnd, nullptr));
  ::DestroyMenu(menu);
  if (chosen == kShowItem) return Action::kShow;
  if (chosen == kQuitItem) return Action::kQuit;
  return Action::kNone;
}
