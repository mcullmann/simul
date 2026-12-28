#include "video_player.h"

#include <gdk-pixbuf/gdk-pixbuf.h>
#include <gst/app/gstappsink.h>
#include <gst/video/video.h>

#include <algorithm>
#include <cstring>
#include <mutex>
#include <utility>

namespace {

// Mehr Pixel zeigt kein Chatfenster, und jedes Bild wird einmal kopiert.
constexpr int kMaxSide = 1920;

struct Frame {
  std::vector<uint8_t> rgba;
  int width = 0;
  int height = 0;
};

// Wiedergabefaden, Zeichenfaden und Hauptfaden teilen sich die Bilder.
struct Frames {
  std::mutex mutex;
  Frame next;
  // Gehört dem Zeichenfaden, bis er das nächste Bild holt.
  Frame shown;
  bool fresh = false;
};

}  // namespace

G_DECLARE_FINAL_TYPE(SimulVideoTexture,
                     simul_video_texture,
                     SIMUL,
                     VIDEO_TEXTURE,
                     FlPixelBufferTexture)

struct _SimulVideoTexture {
  FlPixelBufferTexture parent_instance;
  Frames* frames;
  FlTextureRegistrar* registrar;
};

G_DEFINE_TYPE(SimulVideoTexture,
              simul_video_texture,
              fl_pixel_buffer_texture_get_type())

static gboolean simul_video_texture_copy_pixels(FlPixelBufferTexture* texture,
                                                const uint8_t** buffer,
                                                uint32_t* width,
                                                uint32_t* height,
                                                GError** error) {
  Frames* frames = SIMUL_VIDEO_TEXTURE(texture)->frames;
  std::lock_guard<std::mutex> lock(frames->mutex);
  if (frames->fresh) {
    std::swap(frames->next, frames->shown);
    frames->fresh = false;
  }
  if (frames->shown.rgba.empty()) {
    g_set_error_literal(error, G_IO_ERROR, G_IO_ERROR_NOT_INITIALIZED,
                        "Noch kein Bild");
    return FALSE;
  }
  *buffer = frames->shown.rgba.data();
  *width = frames->shown.width;
  *height = frames->shown.height;
  return TRUE;
}

static void simul_video_texture_finalize(GObject* object) {
  delete SIMUL_VIDEO_TEXTURE(object)->frames;
  g_object_unref(SIMUL_VIDEO_TEXTURE(object)->registrar);
  G_OBJECT_CLASS(simul_video_texture_parent_class)->finalize(object);
}

static void simul_video_texture_class_init(SimulVideoTextureClass* klass) {
  FL_PIXEL_BUFFER_TEXTURE_CLASS(klass)->copy_pixels =
      simul_video_texture_copy_pixels;
  G_OBJECT_CLASS(klass)->finalize = simul_video_texture_finalize;
}

static void simul_video_texture_init(SimulVideoTexture* self) {
  self->frames = new Frames();
}

namespace {

gboolean Announce(gpointer data) {
  auto* texture = SIMUL_VIDEO_TEXTURE(data);
  fl_texture_registrar_mark_texture_frame_available(texture->registrar,
                                                    FL_TEXTURE(texture));
  return G_SOURCE_REMOVE;
}

// Läuft im Wiedergabefaden.
GstFlowReturn Store(GstSample* sample, gpointer data) {
  if (!sample) return GST_FLOW_EOS;
  auto* texture = SIMUL_VIDEO_TEXTURE(data);
  GstVideoInfo info;
  GstVideoFrame video;
  if (gst_video_info_from_caps(&info, gst_sample_get_caps(sample)) &&
      gst_video_frame_map(&video, &info, gst_sample_get_buffer(sample),
                          GST_MAP_READ)) {
    const int width = GST_VIDEO_FRAME_WIDTH(&video);
    const int height = GST_VIDEO_FRAME_HEIGHT(&video);
    const auto* pixels =
        static_cast<const uint8_t*>(GST_VIDEO_FRAME_PLANE_DATA(&video, 0));
    const int stride = GST_VIDEO_FRAME_PLANE_STRIDE(&video, 0);
    const size_t row = static_cast<size_t>(width) * 4;
    {
      std::lock_guard<std::mutex> lock(texture->frames->mutex);
      Frame& next = texture->frames->next;
      next.rgba.resize(row * height);
      next.width = width;
      next.height = height;
      for (int y = 0; y < height; y++) {
        std::memcpy(next.rgba.data() + row * y,
                    pixels + static_cast<size_t>(stride) * y, row);
      }
      texture->frames->fresh = true;
    }
    gst_video_frame_unmap(&video);
    g_idle_add_full(G_PRIORITY_DEFAULT, Announce, g_object_ref(texture),
                    g_object_unref);
  }
  gst_sample_unref(sample);
  return GST_FLOW_OK;
}

GstFlowReturn OnPreroll(GstAppSink* sink, gpointer data) {
  return Store(gst_app_sink_pull_preroll(sink), data);
}

GstFlowReturn OnSample(GstAppSink* sink, gpointer data) {
  return Store(gst_app_sink_pull_sample(sink), data);
}

// Dreht Handyvideos richtig herum und liefert Bilder, die Flutter versteht.
GstElement* MakeVideoSink(SimulVideoTexture* texture) {
  const std::string side = std::to_string(kMaxSide);
  const std::string end =
      "videoconvert ! videoscale ! appsink name=frames "
      "caps=video/x-raw,format=RGBA,pixel-aspect-ratio=1/1,width=[1," +
      side + "],height=[1," + side + "]";
  GstElement* sink = gst_parse_bin_from_description(
      ("videoconvert ! videoflip video-direction=auto ! " + end).c_str(), TRUE,
      nullptr);
  // `videoflip` steckt in einem eigenen Paket, ohne es bleibt das Bild, wie es
  // aufgenommen wurde.
  if (!sink) sink = gst_parse_bin_from_description(end.c_str(), TRUE, nullptr);
  if (!sink) return nullptr;
  GstElement* frames = gst_bin_get_by_name(GST_BIN(sink), "frames");
  gst_app_sink_set_max_buffers(GST_APP_SINK(frames), 2);
  GstAppSinkCallbacks callbacks = {};
  callbacks.new_preroll = OnPreroll;
  callbacks.new_sample = OnSample;
  gst_app_sink_set_callbacks(GST_APP_SINK(frames), &callbacks,
                             g_object_ref(texture), g_object_unref);
  gst_object_unref(frames);
  return sink;
}

}  // namespace

VideoPlayer::VideoPlayer(FlTextureRegistrar* registrar,
                         const std::string& uri,
                         Listener listener)
    : registrar_(FL_TEXTURE_REGISTRAR(g_object_ref(registrar))),
      listener_(std::move(listener)) {
  auto* texture = SIMUL_VIDEO_TEXTURE(
      g_object_new(simul_video_texture_get_type(), nullptr));
  texture->registrar = FL_TEXTURE_REGISTRAR(g_object_ref(registrar));
  texture_ = FL_TEXTURE(texture);
  fl_texture_registrar_register_texture(registrar_, texture_);

  if (!gst_init_check(nullptr, nullptr, nullptr)) return;
  GstElement* playbin = gst_element_factory_make("playbin", nullptr);
  GstElement* sink = MakeVideoSink(texture);
  if (!playbin || !sink) {
    if (playbin) gst_object_unref(playbin);
    if (sink) gst_object_unref(sink);
    return;
  }
  playbin_ = GST_ELEMENT(gst_object_ref_sink(playbin));
  // Bild, Ton und Lautstärke. Untertitel und Visualisierungen bleiben weg.
  gst_util_set_object_arg(G_OBJECT(playbin_), "flags",
                          "video+audio+soft-volume");
  g_object_set(playbin_, "uri", uri.c_str(), "video-sink", sink, nullptr);
  // Hält die Tonhöhe, wenn schneller abgespielt wird.
  if (GstElement* tempo = gst_element_factory_make("scaletempo", nullptr)) {
    g_object_set(playbin_, "audio-filter", tempo, nullptr);
  }
  GstBus* bus = gst_element_get_bus(playbin_);
  bus_watch_ = gst_bus_add_watch(bus, OnMessage, this);
  gst_object_unref(bus);
  gst_element_set_state(playbin_, GST_STATE_PAUSED);
}

VideoPlayer::~VideoPlayer() {
  if (bus_watch_) g_source_remove(bus_watch_);
  if (playbin_) {
    gst_element_set_state(playbin_, GST_STATE_NULL);
    gst_object_unref(playbin_);
  }
  fl_texture_registrar_unregister_texture(registrar_, texture_);
  g_object_unref(texture_);
  g_object_unref(registrar_);
}

bool VideoPlayer::usable() const {
  return playbin_ != nullptr;
}

int64_t VideoPlayer::texture_id() const {
  return fl_texture_get_id(texture_);
}

gboolean VideoPlayer::OnMessage(GstBus*, GstMessage* message, gpointer data) {
  auto* self = static_cast<VideoPlayer*>(data);
  switch (GST_MESSAGE_TYPE(message)) {
    case GST_MESSAGE_ASYNC_DONE:
      self->OnPrerolled();
      break;
    case GST_MESSAGE_EOS:
      if (self->looping_) {
        self->SeekTo(0);
      } else {
        self->Pause();
        self->listener_.completed();
      }
      break;
    case GST_MESSAGE_ELEMENT:
      if (gst_message_has_name(message, "missing-plugin")) {
        self->codec_missing_ = true;
      }
      break;
    case GST_MESSAGE_ERROR:
      self->Fail(self->codec_missing_ ? "codec" : "broken");
      break;
    default:
      break;
  }
  return G_SOURCE_CONTINUE;
}

void VideoPlayer::OnPrerolled() {
  if (failed_) return;
  if (ready_) return listener_.seeked();
  int width = 0;
  int height = 0;
  {
    Frames* frames = SIMUL_VIDEO_TEXTURE(texture_)->frames;
    std::lock_guard<std::mutex> lock(frames->mutex);
    const Frame& frame = frames->fresh ? frames->next : frames->shown;
    width = frame.width;
    height = frame.height;
  }
  // Nur Ton: Der Decoder fehlt, oder die Datei hat gar kein Bild.
  if (width == 0) return Fail(codec_missing_ ? "codec" : "broken");
  gint64 duration = 0;
  if (!gst_element_query_duration(playbin_, GST_FORMAT_TIME, &duration)) {
    duration = 0;
  }
  ready_ = true;
  listener_.ready(width, height, duration / GST_MSECOND);
}

void VideoPlayer::Fail(const std::string& reason) {
  if (failed_) return;
  failed_ = true;
  gst_element_set_state(playbin_, GST_STATE_NULL);
  listener_.failed(reason);
}

void VideoPlayer::Play() {
  if (playbin_ && !failed_) gst_element_set_state(playbin_, GST_STATE_PLAYING);
}

void VideoPlayer::Pause() {
  if (playbin_ && !failed_) gst_element_set_state(playbin_, GST_STATE_PAUSED);
}

void VideoPlayer::Seek(int64_t position_ms) {
  SeekTo(std::max<int64_t>(position_ms, 0) * GST_MSECOND);
}

void VideoPlayer::SeekTo(gint64 position) {
  if (!ready_ || failed_) return;
  gst_element_seek(
      playbin_, speed_, GST_FORMAT_TIME,
      static_cast<GstSeekFlags>(GST_SEEK_FLAG_FLUSH | GST_SEEK_FLAG_ACCURATE),
      GST_SEEK_TYPE_SET, position, GST_SEEK_TYPE_NONE, GST_CLOCK_TIME_NONE);
}

void VideoPlayer::SetSpeed(double speed) {
  if (speed <= 0 || speed == speed_) return;
  speed_ = speed;
  SeekTo(PositionMs() * GST_MSECOND);
}

void VideoPlayer::SetVolume(double volume) {
  if (playbin_) {
    g_object_set(playbin_, "volume", std::clamp(volume, 0.0, 1.0), nullptr);
  }
}

int64_t VideoPlayer::PositionMs() const {
  gint64 position = 0;
  if (!playbin_ || failed_ ||
      !gst_element_query_position(playbin_, GST_FORMAT_TIME, &position)) {
    return 0;
  }
  return position / GST_MSECOND;
}

bool VideoPlayer::Snapshot(int max_side, Picture* picture) const {
  Frame frame;
  {
    Frames* frames = SIMUL_VIDEO_TEXTURE(texture_)->frames;
    std::lock_guard<std::mutex> lock(frames->mutex);
    frame = frames->fresh ? frames->next : frames->shown;
  }
  if (frame.width == 0 || max_side <= 0) return false;
  const double scale = std::min(
      1.0, static_cast<double>(max_side) / std::max(frame.width, frame.height));
  picture->width = std::max(1, static_cast<int>(frame.width * scale));
  picture->height = std::max(1, static_cast<int>(frame.height * scale));
  g_autoptr(GdkPixbuf) full = gdk_pixbuf_new_from_data(
      frame.rgba.data(), GDK_COLORSPACE_RGB, TRUE, 8, frame.width, frame.height,
      frame.width * 4, nullptr, nullptr);
  g_autoptr(GdkPixbuf) small = gdk_pixbuf_scale_simple(
      full, picture->width, picture->height, GDK_INTERP_BILINEAR);
  g_autofree gchar* data = nullptr;
  gsize size = 0;
  if (!small || !gdk_pixbuf_save_to_buffer(small, &data, &size, "jpeg", nullptr,
                                           "quality", "80", nullptr)) {
    return false;
  }
  picture->jpeg.assign(data, data + size);
  return true;
}
