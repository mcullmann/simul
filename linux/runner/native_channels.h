#ifndef RUNNER_NATIVE_CHANNELS_H_
#define RUNNER_NATIVE_CHANNELS_H_

#include <flutter_linux/flutter_linux.h>

#include <memory>

#include "audio_mixer.h"
#include "hotkeys.h"

// Verbindet Dart mit dem Ton-Mischer und den Tasten dieses Rechners.
class NativeChannels {
 public:
  explicit NativeChannels(FlBinaryMessenger* messenger);
  ~NativeChannels();
  NativeChannels(const NativeChannels&) = delete;
  NativeChannels& operator=(const NativeChannels&) = delete;

 private:
  static void OnSound(FlMethodChannel* channel,
                      FlMethodCall* call,
                      gpointer self);
  static void OnHotkeys(FlMethodChannel* channel,
                        FlMethodCall* call,
                        gpointer self);

  FlMethodChannel* sound_;
  FlMethodChannel* keys_;
  AudioMixer mixer_;
  Hotkeys hotkeys_;
};

#endif  // RUNNER_NATIVE_CHANNELS_H_
