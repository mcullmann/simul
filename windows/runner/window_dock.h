#ifndef RUNNER_WINDOW_DOCK_H_
#define RUNNER_WINDOW_DOCK_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

// Heftet das Fenster an den linken oder rechten Bildschirmrand. Soll es Platz
// freihalten, meldet es sich bei Windows als Leiste an, wie die Taskleiste.
class WindowDock {
 public:
  WindowDock(flutter::BinaryMessenger* messenger, HWND window);
  ~WindowDock();
  WindowDock(const WindowDock&) = delete;
  WindowDock& operator=(const WindowDock&) = delete;

  // Sieht jede Nachricht an das Fenster. Wahr heißt, sie ist erledigt.
  bool OnMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  using Call = flutter::MethodCall<flutter::EncodableValue>;
  using Result = std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>;

  // Breiten in logischen Pixeln.
  struct Wish {
    bool right = false;
    bool reserve = false;
    double list = 0;
    double total = 0;
  };

  void OnCall(const Call& call, Result result);
  void Dock(const Wish& wish);
  void Undock();
  void Place();
  // Legt das Fenster später zurecht, wenn Windows mit seiner Arbeit fertig ist.
  void PlaceSoon();
  void Reserve();
  void Release();
  void OnBarNotice(WPARAM notice, LPARAM lparam);
  void OnMoveStart();
  void OnMoveEnd();
  void TellMoved(const char* edge, int pixels);

  double Scale() const;
  // Das sichtbare Fenster ohne die unsichtbaren Ränder zum Greifen.
  RECT Visible() const;

  HWND window_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  bool docked_ = false;
  bool registered_ = false;
  bool placing_ = false;
  // Ein anderes Programm füllt den Bildschirm.
  bool covered_ = false;
  Wish wish_;
  // Bei Windows angemeldeter Platz.
  RECT bar_ = {};
  // Fenster vor dem Anheften.
  WINDOWPLACEMENT before_ = {};
  LONG_PTR style_ = 0;
  // Fenster vor dem Ziehen, und ob an seinem Rahmen gezogen wurde.
  RECT start_ = {};
  bool sizing_ = false;
  bool moving_ = false;
};

#endif  // RUNNER_WINDOW_DOCK_H_
