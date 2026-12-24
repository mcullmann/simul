#ifndef RUNNER_NATIVE_CHANNELS_H_
#define RUNNER_NATIVE_CHANNELS_H_

#include <flutter_linux/flutter_linux.h>

#include <cstdint>
#include <map>
#include <memory>
#include <string>

#include "audio_mixer.h"
#include "hotkeys.h"
#include "video_player.h"

// Verbindet Dart mit dem Ton-Mischer, den Tasten und den Videos dieses Rechners.
class NativeChannels {
 public:
  NativeChannels(FlBinaryMessenger* messenger, FlTextureRegistrar* textures);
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
  static void OnVideo(FlMethodChannel* channel,
                      FlMethodCall* call,
                      gpointer self);
  void CreateVideo(FlMethodCall* call, const std::string& uri);
  // Meldet Dart ein Ereignis des Videos `id`. Übernimmt `event`.
  void TellVideo(int64_t id, const char* type, FlValue* event);

  FlMethodChannel* sound_;
  FlMethodChannel* keys_;
  FlMethodChannel* video_;
  FlTextureRegistrar* textures_;
  std::map<int64_t, std::unique_ptr<VideoPlayer>> videos_;
  int64_t next_video_ = 1;
  AudioMixer mixer_;
  Hotkeys hotkeys_;
};

#endif  // RUNNER_NATIVE_CHANNELS_H_
