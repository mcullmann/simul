#ifndef RUNNER_NATIVE_CHANNELS_H_
#define RUNNER_NATIVE_CHANNELS_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <windows.h>

#include <functional>
#include <memory>
#include <string>
#include <vector>

#include "audio_mixer.h"

// Was Dart mit dem Fenster machen darf.
struct WindowActions {
  std::function<void(bool)> keep_running;
  std::function<void()> show;
  std::function<void()> quit;
};

// Verbindet Dart mit dem Ton-Mischer, den Tasten und dem Fenster dieses
// Rechners.
class NativeChannels {
 public:
  NativeChannels(flutter::BinaryMessenger* messenger,
                 HWND window,
                 WindowActions actions);
  ~NativeChannels();
  NativeChannels(const NativeChannels&) = delete;
  NativeChannels& operator=(const NativeChannels&) = delete;

  // Für WM_HOTKEY aus der Fensterschleife.
  void OnHotkey(int number);

  // Für WM_TIMER. `true`, wenn der Zeitgeber zu den Tasten gehört.
  bool OnTimer(WPARAM timer);

  // Sagt Dart, dass das Schließen nur das Fenster verschwinden ließ.
  void TellHidden();

 private:
  using Call = flutter::MethodCall<flutter::EncodableValue>;
  using Result = std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>;

  void OnSound(const Call& call, Result result);
  void OnHotkeys(const Call& call, Result result);
  void OnWindow(const Call& call, Result result);
  void OnClipboard(const Call& call, Result result);
  void Release();
  void TellReleased();

  HWND window_;
  WindowActions actions_;
  AudioMixer mixer_;
  // Die Stelle in der Liste ist die Nummer der Taste bei Windows.
  struct Hotkey {
    std::string id;
    int code;
  };
  std::vector<Hotkey> hotkeys_;
  // Die gerade gehaltene Taste, leer heißt keine. Windows meldet nur den
  // Druck, nach dem Loslassen muss man fragen.
  Hotkey held_{"", 0};
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> sound_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> keys_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> clipboard_;
};

#endif  // RUNNER_NATIVE_CHANNELS_H_
