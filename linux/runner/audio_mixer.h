#ifndef RUNNER_AUDIO_MIXER_H_
#define RUNNER_AUDIO_MIXER_H_

#include <pulse/pulseaudio.h>

#include <cstdint>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <vector>

// Lautstärke anderer Programme und Auswahl, wessen Ton beim Teilen des
// Bildschirms mitgeht. Spricht mit PulseAudio oder PipeWire über libpulse.
//
// Alle öffentlichen Funktionen kommen vom Hauptthread und warten nie auf den
// Tondienst: Sie lesen den zuletzt gemeldeten Stand oder geben einen Auftrag ab.
class AudioMixer {
 public:
  struct App {
    std::string id;
    std::string name;
    double volume = 0;  // 1.0 ist die volle Lautstärke
    bool muted = false;
  };

  AudioMixer();
  ~AudioMixer();
  AudioMixer(const AudioMixer&) = delete;
  AudioMixer& operator=(const AudioMixer&) = delete;

  // Verbindet beim ersten Aufruf. Wahr, sobald der Stand vollständig ist.
  bool Ready();
  std::vector<App> Apps();
  void SetVolume(const std::string& id, double volume);
  void SetMuted(const std::string& id, bool muted);

  // Teilen: Ein stummes Ausgabegerät sammelt den Ton der gewählten Programme.
  // Die Aufnahme von flutter_webrtc wird auf dieses Gerät umgehängt.
  void StartShare(bool everything, std::set<std::string> ids);
  bool ShareReady();     // das Sammelgerät steht
  bool ShareAttached();  // die Aufnahme hängt daran
  void StopShare();

 private:
  struct Input {
    uint32_t sink = PA_INVALID_INDEX;
    std::string id;
    std::string name;
    pa_cvolume volume = {};
    bool muted = false;
    bool own = false;
  };

  // Kopiert einen einzelnen Tonstrom in das Sammelgerät. Was der Nutzer selbst
  // hört, bleibt davon unberührt.
  struct Relay {
    AudioMixer* mixer = nullptr;
    uint32_t input = PA_INVALID_INDEX;
    uint32_t sink = PA_INVALID_INDEX;
    float gain = 1;
    pa_stream* record = nullptr;
    pa_stream* play = nullptr;
  };

  // Alles Weitere läuft unter der Sperre der Hauptschleife von libpulse.
  void Connect();
  void Disconnect();
  void Refresh();
  void UpdateRelays();
  bool OpenRelay(Relay* relay);
  static void CloseRelay(Relay* relay);
  bool Selected(const Input& input) const;
  std::string SinkName() const;

  static void OnState(pa_context* c, void* self);
  static void OnEvent(pa_context* c,
                      pa_subscription_event_type_t type,
                      uint32_t index,
                      void* self);
  static void OnSink(pa_context* c, const pa_sink_info* i, int eol, void* self);
  static void OnInput(pa_context* c,
                      const pa_sink_input_info* i,
                      int eol,
                      void* self);
  static void OnOutput(pa_context* c,
                       const pa_source_output_info* i,
                       int eol,
                       void* self);
  static void OnModule(pa_context* c,
                       const pa_module_info* i,
                       int eol,
                       void* self);
  static void OnLoaded(pa_context* c, uint32_t index, void* self);
  static void OnRecorded(pa_stream* s, size_t bytes, void* relay);

  pa_threaded_mainloop* loop_ = nullptr;
  pa_context* context_ = nullptr;

  std::map<uint32_t, uint32_t> monitors_;  // Ausgabegerät -> dessen Abgriff
  std::map<uint32_t, Input> inputs_;
  // Neuer Stand, solange er noch eintrifft.
  std::map<uint32_t, uint32_t> next_monitors_;
  std::map<uint32_t, Input> next_inputs_;
  bool refreshing_ = false;
  bool refresh_again_ = false;
  bool loaded_ = false;

  bool sharing_ = false;
  bool share_everything_ = false;
  std::set<std::string> share_ids_;
  uint32_t share_module_ = PA_INVALID_INDEX;
  bool share_loading_ = false;
  uint32_t share_sink_ = PA_INVALID_INDEX;
  uint32_t share_monitor_ = PA_INVALID_INDEX;
  bool attached_ = false;
  std::map<uint32_t, std::unique_ptr<Relay>> relays_;
};

#endif  // RUNNER_AUDIO_MIXER_H_
