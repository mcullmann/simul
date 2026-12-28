#ifndef RUNNER_NATIVE_CHANNELS_H_
#define RUNNER_NATIVE_CHANNELS_H_

#include <flutter_linux/flutter_linux.h>

#include <cstdint>
#include <functional>
#include <map>
#include <memory>
#include <string>

#include "audio_mixer.h"
#include "clipboard.h"
#include "hotkeys.h"
#include "video_player.h"

// Was Dart mit dem Fenster machen darf.
struct WindowActions {
  std::function<void(bool)> keep_running;
  std::function<void()> show;
  std::function<void()> quit;
};

// Verbindet Dart mit dem Ton-Mischer, den Tasten, den Videos und dem Fenster
// dieses Rechners.
class NativeChannels {
 public:
  NativeChannels(FlBinaryMessenger* messenger,
                 FlTextureRegistrar* textures,
                 WindowActions window);
  ~NativeChannels();
  NativeChannels(const NativeChannels&) = delete;
  NativeChannels& operator=(const NativeChannels&) = delete;

  // Sagt Dart, dass das Schließen nur das Fenster verschwinden ließ.
  void TellHidden();

 private:
  static void OnSound(FlMethodChannel* channel,
                      FlMethodCall* call,
                      gpointer self);
  void TellKey(const char* method, const std::string& id);
  static void OnHotkeys(FlMethodChannel* channel,
                        FlMethodCall* call,
                        gpointer self);
  static void OnVideo(FlMethodChannel* channel,
                      FlMethodCall* call,
                      gpointer self);
  static void OnWindow(FlMethodChannel* channel,
                       FlMethodCall* call,
                       gpointer self);
  static void OnClipboard(FlMethodChannel* channel,
                          FlMethodCall* call,
                          gpointer self);
  void CreateVideo(FlMethodCall* call, const std::string& uri);
  // Meldet Dart ein Ereignis des Videos `id`. Übernimmt `event`.
  void TellVideo(int64_t id, const char* type, FlValue* event);

  FlMethodChannel* sound_;
  FlMethodChannel* keys_;
  FlMethodChannel* video_;
  FlMethodChannel* window_channel_;
  FlMethodChannel* clipboard_channel_;
  WindowActions window_;
  FlTextureRegistrar* textures_;
  std::map<int64_t, std::unique_ptr<VideoPlayer>> videos_;
  int64_t next_video_ = 1;
  AudioMixer mixer_;
  Hotkeys hotkeys_;
  ClipboardWatch clipboard_;
};

#endif  // RUNNER_NATIVE_CHANNELS_H_
