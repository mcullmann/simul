#ifndef RUNNER_TRAY_ICON_H_
#define RUNNER_TRAY_ICON_H_

#include <windows.h>

#include <shellapi.h>

// Symbol im Infobereich der Taskleiste.
class TrayIcon {
 public:
  enum class Action { kNone, kShow, kQuit };

  // Die Nachricht, die Windows bei Klicks an das Fenster schickt.
  static constexpr UINT kMessage = WM_APP + 1;

  explicit TrayIcon(HWND window);
  ~TrayIcon();
  TrayIcon(const TrayIcon&) = delete;
  TrayIcon& operator=(const TrayIcon&) = delete;

  // Zeigt das Symbol. Noch einmal nötig, wenn die Taskleiste neu gestartet ist.
  void Add();

  // Wertet eine `kMessage` aus und zeigt dabei bei Bedarf das Menü.
  Action OnMessage(LPARAM lparam);

 private:
  NOTIFYICONDATAW data_ = {};
};

#endif  // RUNNER_TRAY_ICON_H_
