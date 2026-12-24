#ifndef RUNNER_NATIVE_CHANNELS_H_
#define RUNNER_NATIVE_CHANNELS_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <windows.h>

#include <memory>
#include <string>
#include <vector>

#include "audio_mixer.h"

// Verbindet Dart mit dem Ton-Mischer und den Tasten dieses Rechners.
class NativeChannels {
 public:
  NativeChannels(flutter::BinaryMessenger* messenger, HWND window);
  ~NativeChannels();
  NativeChannels(const NativeChannels&) = delete;
  NativeChannels& operator=(const NativeChannels&) = delete;

  // Für WM_HOTKEY aus der Fensterschleife.
  void OnHotkey(int number);

 private:
  using Call = flutter::MethodCall<flutter::EncodableValue>;
  using Result = std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>;

  void OnSound(const Call& call, Result result);
  void OnHotkeys(const Call& call, Result result);
  void Release();

  HWND window_;
  AudioMixer mixer_;
  // Die Stelle in der Liste ist die Nummer der Taste bei Windows.
  std::vector<std::string> hotkeys_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> sound_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> keys_;
};

#endif  // RUNNER_NATIVE_CHANNELS_H_
