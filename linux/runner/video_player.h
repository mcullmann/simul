#ifndef RUNNER_VIDEO_PLAYER_H_
#define RUNNER_VIDEO_PLAYER_H_

#include <flutter_linux/flutter_linux.h>
#include <gst/gst.h>

#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <vector>

// Spielt eine Videodatei mit GStreamer ab und zeigt sie als Flutter-Textur.
// Alle Methoden laufen im Hauptfaden, dort kommen auch die Meldungen an.
class VideoPlayer {
 public:
  struct Listener {
    // Das erste Bild steht. Breite und Höhe sind schon richtig herum gedreht.
    std::function<void(int width, int height, int64_t duration_ms)> ready;
    std::function<void()> seeked;
    std::function<void()> completed;
    // `codec`: Auf diesem Rechner fehlt der Decoder. Sonst `broken`.
    std::function<void(const std::string& reason)> failed;
  };

  struct Picture {
    std::vector<uint8_t> jpeg;
    int width = 0;
    int height = 0;
  };

  VideoPlayer(FlTextureRegistrar* registrar,
              const std::string& uri,
              Listener listener);
  ~VideoPlayer();
  VideoPlayer(const VideoPlayer&) = delete;
  VideoPlayer& operator=(const VideoPlayer&) = delete;

  // Ob GStreamer auf diesem Rechner alles Nötige mitbringt.
  bool usable() const;
  int64_t texture_id() const;
  void Play();
  void Pause();
  void Seek(int64_t position_ms);
  void SetSpeed(double speed);
  void SetVolume(double volume);
  void SetLooping(bool looping) { looping_ = looping; }
  int64_t PositionMs() const;
  // Das gezeigte Bild, höchstens `max_side` Pixel breit und hoch.
  bool Snapshot(int max_side, Picture* picture) const;

 private:
  static gboolean OnMessage(GstBus* bus, GstMessage* message, gpointer self);
  void OnPrerolled();
  void Fail(const std::string& reason);
  void SeekTo(gint64 position);

  FlTextureRegistrar* registrar_;
  FlTexture* texture_ = nullptr;
  GstElement* playbin_ = nullptr;
  guint bus_watch_ = 0;
  Listener listener_;
  double speed_ = 1;
  bool ready_ = false;
  bool failed_ = false;
  bool looping_ = false;
  bool codec_missing_ = false;
};

#endif  // RUNNER_VIDEO_PLAYER_H_
