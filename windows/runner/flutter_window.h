#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "native_channels.h"
#include "tray_icon.h"
#include "win32_window.h"
#include "window_dock.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  // Mit `hidden` erscheint das Fenster erst, wenn jemand danach fragt.
  FlutterWindow(const flutter::DartProject& project, bool hidden);
  virtual ~FlutterWindow();

  // Schickt ein zweiter Start an das Fenster des ersten.
  static UINT ShowMessage();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void SetKeepRunning(bool keep);
  void BringToFront();

  bool hidden_;

  // Beim Schließen verschwindet nur das Fenster.
  bool keep_running_ = false;

  // Nur da, solange Simul ohne Fenster weiterläuft oder das könnte.
  std::unique_ptr<TrayIcon> tray_icon_;

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Ton-Mischer und Tasten, die auch in anderen Programmen wirken.
  std::unique_ptr<NativeChannels> native_channels_;

  // Das Fenster am Bildschirmrand.
  std::unique_ptr<WindowDock> dock_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
