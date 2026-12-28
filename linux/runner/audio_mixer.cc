#include "audio_mixer.h"

#include <signal.h>
#include <unistd.h>

#include <algorithm>
#include <cerrno>
#include <cmath>
#include <cstdlib>
#include <cstring>

namespace {

constexpr char kSinkPrefix[] = "simul_share_";
// So nennt flutter_webrtc seine Aufnahme (pulse_loopback_capturer.cc).
constexpr char kCaptureName[] = "System audio loopback";

constexpr pa_sample_spec kSpec = {PA_SAMPLE_FLOAT32LE, 48000, 2};
constexpr uint32_t kFrameBytes = 480 * 2 * sizeof(float);  // 10 ms

// Mehr Verstärkung würde bei 16-Bit-Ton hörbar rauschen.
constexpr double kMaxGain = 32;

std::string Property(const pa_proplist* list, const char* key) {
  const char* value = pa_proplist_gets(list, key);
  return value ? value : "";
}

bool IsOwn(const pa_proplist* list) {
  return Property(list, PA_PROP_APPLICATION_PROCESS_ID) ==
         std::to_string(getpid());
}

void Done(pa_operation* operation) {
  if (operation) pa_operation_unref(operation);
}

// Der Ton wird nach der Lautstärke des Programms abgegriffen. Damit leiser
// stellen nur einen selbst betrifft, hebt das Teilen ihn wieder an.
float GainFor(const pa_cvolume& volume) {
  const double linear = pa_sw_volume_to_linear(pa_cvolume_max(&volume));
  if (linear <= 0) return 1;
  return static_cast<float>(std::min(1 / linear, kMaxGain));
}

}  // namespace

AudioMixer::AudioMixer() = default;

AudioMixer::~AudioMixer() {
  Disconnect();
}

std::string AudioMixer::SinkName() const {
  return kSinkPrefix + std::to_string(getpid());
}

void AudioMixer::Connect() {
  loop_ = pa_threaded_mainloop_new();
  if (!loop_) return;
  context_ = pa_context_new(pa_threaded_mainloop_get_api(loop_), "Simul");
  if (!context_) return;
  pa_context_set_state_callback(context_, OnState, this);
  if (pa_context_connect(context_, nullptr, PA_CONTEXT_NOAUTOSPAWN, nullptr) >=
      0) {
    pa_threaded_mainloop_start(loop_);
  }
}

void AudioMixer::Disconnect() {
  if (!loop_) return;
  pa_threaded_mainloop_lock(loop_);
  for (auto& entry : relays_) CloseRelay(entry.second.get());
  relays_.clear();
  if (context_) {
    if (share_module_ != PA_INVALID_INDEX &&
        pa_context_get_state(context_) == PA_CONTEXT_READY) {
      Done(pa_context_unload_module(context_, share_module_, nullptr, nullptr));
      // Der Auftrag muss den Tondienst noch erreichen.
      pa_operation* drain = pa_context_drain(
          context_, [](pa_context*, void*) {}, nullptr);
      if (drain) {
        for (int i = 0;
             i < 100 && pa_operation_get_state(drain) == PA_OPERATION_RUNNING;
             i++) {
          pa_threaded_mainloop_unlock(loop_);
          usleep(5000);
          pa_threaded_mainloop_lock(loop_);
        }
        pa_operation_unref(drain);
      }
    }
    pa_context_set_state_callback(context_, nullptr, nullptr);
    pa_context_set_subscribe_callback(context_, nullptr, nullptr);
    pa_context_disconnect(context_);
    pa_context_unref(context_);
    context_ = nullptr;
  }
  pa_threaded_mainloop_unlock(loop_);
  pa_threaded_mainloop_stop(loop_);
  pa_threaded_mainloop_free(loop_);
  loop_ = nullptr;
  monitors_.clear();
  inputs_.clear();
  refreshing_ = refresh_again_ = loaded_ = false;
  sharing_ = share_loading_ = attached_ = false;
  share_module_ = share_sink_ = share_monitor_ = PA_INVALID_INDEX;
}

bool AudioMixer::Ready() {
  if (!loop_) Connect();
  if (!loop_ || !context_) return false;
  pa_threaded_mainloop_lock(loop_);
  const bool good = PA_CONTEXT_IS_GOOD(pa_context_get_state(context_));
  const bool ready = good && loaded_;
  pa_threaded_mainloop_unlock(loop_);
  // Der Tondienst wurde neu gestartet: beim nächsten Mal neu verbinden.
  if (!good) Disconnect();
  return ready;
}

std::vector<AudioMixer::App> AudioMixer::Apps() {
  std::vector<App> apps;
  if (!loop_) return apps;
  pa_threaded_mainloop_lock(loop_);
  for (const auto& entry : inputs_) {
    const Input& input = entry.second;
    if (input.own) continue;
    const double volume =
        static_cast<double>(pa_cvolume_max(&input.volume)) / PA_VOLUME_NORM;
    auto found = std::find_if(apps.begin(), apps.end(), [&](const App& app) {
      return app.id == input.id;
    });
    if (found == apps.end()) {
      apps.push_back({input.id, input.name, volume, input.muted});
    } else {
      // Ein Programm mit mehreren Tonströmen erscheint nur einmal.
      found->volume = std::max(found->volume, volume);
      found->muted = found->muted && input.muted;
    }
  }
  pa_threaded_mainloop_unlock(loop_);
  return apps;
}

void AudioMixer::SetVolume(const std::string& id, double volume) {
  if (!loop_ || !std::isfinite(volume)) return;
  const auto target = static_cast<pa_volume_t>(
      std::lround(std::clamp(volume, 0.0, 1.0) * PA_VOLUME_NORM));
  pa_threaded_mainloop_lock(loop_);
  for (auto& entry : inputs_) {
    Input& input = entry.second;
    if (input.own || input.id != id) continue;
    // Erhält das Verhältnis von links zu rechts.
    if (!pa_cvolume_scale(&input.volume, target)) continue;
    Done(pa_context_set_sink_input_volume(context_, entry.first, &input.volume,
                                          nullptr, nullptr));
    auto relay = relays_.find(entry.first);
    if (relay != relays_.end()) relay->second->gain = GainFor(input.volume);
  }
  pa_threaded_mainloop_unlock(loop_);
}

void AudioMixer::SetMuted(const std::string& id, bool muted) {
  if (!loop_) return;
  pa_threaded_mainloop_lock(loop_);
  for (auto& entry : inputs_) {
    Input& input = entry.second;
    if (input.own || input.id != id) continue;
    input.muted = muted;
    Done(pa_context_set_sink_input_mute(context_, entry.first, muted, nullptr,
                                        nullptr));
  }
  pa_threaded_mainloop_unlock(loop_);
}

void AudioMixer::StartShare(bool everything, std::set<std::string> ids) {
  if (!Ready()) return;
  pa_threaded_mainloop_lock(loop_);
  share_everything_ = everything;
  share_ids_ = std::move(ids);
  sharing_ = true;
  if (share_module_ == PA_INVALID_INDEX && !share_loading_) {
    share_loading_ = true;
    const std::string arguments =
        "sink_name=" + SinkName() +
        " rate=48000 channels=2"
        // Unter PipeWire darf es nie zum Standard-Lautsprecher werden.
        " sink_properties='device.description=Simul-Teilen"
        " priority.session=1'";
    Done(pa_context_load_module(context_, "module-null-sink", arguments.c_str(),
                                OnLoaded, this));
  }
  UpdateRelays();
  pa_threaded_mainloop_unlock(loop_);
}

bool AudioMixer::ShareReady() {
  if (!loop_) return false;
  pa_threaded_mainloop_lock(loop_);
  const bool ready = sharing_ && share_monitor_ != PA_INVALID_INDEX;
  pa_threaded_mainloop_unlock(loop_);
  return ready;
}

bool AudioMixer::ShareAttached() {
  if (!loop_) return false;
  pa_threaded_mainloop_lock(loop_);
  const bool attached = sharing_ && attached_;
  if (sharing_ && !attached_) Refresh();
  pa_threaded_mainloop_unlock(loop_);
  return attached;
}

void AudioMixer::StopShare() {
  if (!loop_) return;
  pa_threaded_mainloop_lock(loop_);
  sharing_ = false;
  attached_ = false;
  for (auto& entry : relays_) CloseRelay(entry.second.get());
  relays_.clear();
  if (share_module_ != PA_INVALID_INDEX) {
    Done(pa_context_unload_module(context_, share_module_, nullptr, nullptr));
    share_module_ = share_sink_ = share_monitor_ = PA_INVALID_INDEX;
  }
  pa_threaded_mainloop_unlock(loop_);
}

void AudioMixer::OnState(pa_context* c, void* data) {
  auto* self = static_cast<AudioMixer*>(data);
  if (pa_context_get_state(c) != PA_CONTEXT_READY) return;
  pa_context_set_subscribe_callback(c, OnEvent, self);
  Done(pa_context_subscribe(
      c,
      static_cast<pa_subscription_mask_t>(PA_SUBSCRIPTION_MASK_SINK |
                                          PA_SUBSCRIPTION_MASK_SINK_INPUT |
                                          PA_SUBSCRIPTION_MASK_SOURCE_OUTPUT),
      nullptr, nullptr));
  Done(pa_context_get_module_info_list(c, OnModule, self));
  self->Refresh();
}

void AudioMixer::OnEvent(pa_context*,
                         pa_subscription_event_type_t,
                         uint32_t,
                         void* self) {
  static_cast<AudioMixer*>(self)->Refresh();
}

// Räumt Sammelgeräte weg, die ein abgestürztes Simul hinterlassen hat.
void AudioMixer::OnModule(pa_context* c,
                          const pa_module_info* i,
                          int eol,
                          void*) {
  if (eol || !i->argument) return;
  const char* name = strstr(i->argument, kSinkPrefix);
  if (!name) return;
  const long pid = strtol(name + strlen(kSinkPrefix), nullptr, 10);
  if (pid > 0 && kill(static_cast<pid_t>(pid), 0) != 0 && errno == ESRCH) {
    Done(pa_context_unload_module(c, i->index, nullptr, nullptr));
  }
}

void AudioMixer::OnLoaded(pa_context* c, uint32_t index, void* data) {
  auto* self = static_cast<AudioMixer*>(data);
  self->share_loading_ = false;
  if (index == PA_INVALID_INDEX) return;
  if (!self->sharing_) {
    // Inzwischen schon wieder beendet.
    Done(pa_context_unload_module(c, index, nullptr, nullptr));
    return;
  }
  self->share_module_ = index;
  self->Refresh();
}

// Fragt Geräte, Tonströme und Aufnahmen der Reihe nach ab. Ereignisse während
// der Abfrage lösen danach genau eine weitere aus.
void AudioMixer::Refresh() {
  if (!context_ || pa_context_get_state(context_) != PA_CONTEXT_READY) return;
  if (refreshing_) {
    refresh_again_ = true;
    return;
  }
  next_monitors_.clear();
  next_inputs_.clear();
  pa_operation* operation = pa_context_get_sink_info_list(context_, OnSink, this);
  refreshing_ = operation != nullptr;
  Done(operation);
}

void AudioMixer::OnSink(pa_context* c,
                        const pa_sink_info* i,
                        int eol,
                        void* data) {
  auto* self = static_cast<AudioMixer*>(data);
  if (eol) {
    pa_operation* next = pa_context_get_sink_input_info_list(c, OnInput, self);
    if (!next) self->refreshing_ = false;
    Done(next);
    return;
  }
  self->next_monitors_[i->index] = i->monitor_source;
  if (self->SinkName() == i->name && self->sharing_) {
    self->share_sink_ = i->index;
    self->share_monitor_ = i->monitor_source;
  }
}

void AudioMixer::OnInput(pa_context* c,
                         const pa_sink_input_info* i,
                         int eol,
                         void* data) {
  auto* self = static_cast<AudioMixer*>(data);
  if (eol) {
    self->monitors_.swap(self->next_monitors_);
    self->inputs_.swap(self->next_inputs_);
    self->loaded_ = true;
    self->UpdateRelays();
    pa_operation* next =
        pa_context_get_source_output_info_list(c, OnOutput, self);
    if (!next) self->refreshing_ = false;
    Done(next);
    return;
  }
  Input input;
  input.sink = i->sink;
  input.volume = i->volume;
  input.muted = i->mute != 0;
  input.own = IsOwn(i->proplist);
  const std::string binary =
      Property(i->proplist, PA_PROP_APPLICATION_PROCESS_BINARY);
  input.name = Property(i->proplist, PA_PROP_APPLICATION_NAME);
  // Viele Spiele nennen sich nur nach der Bibliothek, die den Ton ausgibt.
  if (input.name.empty() || input.name.rfind("ALSA plug-in", 0) == 0 ||
      input.name == "SDL Application" || input.name == "libcanberra" ||
      input.name == "WEBRTC VoiceEngine") {
    if (!binary.empty()) input.name = binary;
  }
  if (input.name.empty()) input.name = i->name ? i->name : "Unbekannt";
  input.id = binary.empty() ? input.name : binary;
  // Klänge des Systems selbst haben kein Programm.
  if (i->client == PA_INVALID_INDEX && binary.empty()) return;
  self->next_inputs_[i->index] = input;
}

void AudioMixer::OnOutput(pa_context* c,
                          const pa_source_output_info* i,
                          int eol,
                          void* data) {
  auto* self = static_cast<AudioMixer*>(data);
  if (eol) {
    self->refreshing_ = false;
    if (self->refresh_again_) {
      self->refresh_again_ = false;
      self->Refresh();
    }
    return;
  }
  if (!self->sharing_ || self->share_monitor_ == PA_INVALID_INDEX) return;
  if (!i->name || strcmp(i->name, kCaptureName) != 0 || !IsOwn(i->proplist)) {
    return;
  }
  if (i->source == self->share_monitor_) {
    self->attached_ = true;
    return;
  }
  Done(pa_context_move_source_output_by_index(
      c, i->index, self->share_monitor_, nullptr, nullptr));
}

bool AudioMixer::Selected(const Input& input) const {
  // Die Stimmen aus dem Anruf gehen nie mit, sonst hören andere sich selbst.
  if (input.own || input.sink == share_sink_) return false;
  return share_everything_ || share_ids_.count(input.id) > 0;
}

void AudioMixer::UpdateRelays() {
  if (!sharing_ || share_sink_ == PA_INVALID_INDEX) return;
  for (auto it = relays_.begin(); it != relays_.end();) {
    Relay* relay = it->second.get();
    const auto input = inputs_.find(it->first);
    const bool keep =
        input != inputs_.end() && Selected(input->second) &&
        // Wechselt ein Programm den Lautsprecher, endet der alte Abgriff.
        input->second.sink == relay->sink &&
        PA_STREAM_IS_GOOD(pa_stream_get_state(relay->record)) &&
        PA_STREAM_IS_GOOD(pa_stream_get_state(relay->play));
    if (keep) {
      relay->gain = GainFor(input->second.volume);
      ++it;
    } else {
      CloseRelay(relay);
      it = relays_.erase(it);
    }
  }
  for (const auto& entry : inputs_) {
    if (relays_.count(entry.first) || !Selected(entry.second)) continue;
    auto relay = std::make_unique<Relay>();
    relay->mixer = this;
    relay->input = entry.first;
    relay->sink = entry.second.sink;
    relay->gain = GainFor(entry.second.volume);
    if (OpenRelay(relay.get())) {
      relays_[entry.first] = std::move(relay);
    } else {
      CloseRelay(relay.get());
    }
  }
}

bool AudioMixer::OpenRelay(Relay* relay) {
  const auto monitor = monitors_.find(relay->sink);
  if (monitor == monitors_.end()) return false;
  relay->play = pa_stream_new(context_, "Simul teilt", &kSpec, nullptr);
  relay->record = pa_stream_new(context_, "Simul hoert zu", &kSpec, nullptr);
  if (!relay->play || !relay->record) return false;

  pa_buffer_attr play = {};
  play.maxlength = kFrameBytes * 20;
  play.tlength = kFrameBytes * 5;
  play.prebuf = kFrameBytes * 2;
  play.minreq = static_cast<uint32_t>(-1);
  play.fragsize = static_cast<uint32_t>(-1);
  if (pa_stream_connect_playback(
          relay->play, SinkName().c_str(), &play,
          static_cast<pa_stream_flags_t>(PA_STREAM_ADJUST_LATENCY |
                                         PA_STREAM_DONT_MOVE),
          nullptr, nullptr) < 0) {
    return false;
  }

  // Nur dieser eine Tonstrom, nicht alles, was am Lautsprecher ankommt.
  if (pa_stream_set_monitor_stream(relay->record, relay->input) < 0) {
    return false;
  }
  pa_stream_set_read_callback(relay->record, OnRecorded, relay);
  pa_buffer_attr record = {};
  record.maxlength = kFrameBytes * 20;
  record.fragsize = kFrameBytes;
  return pa_stream_connect_record(
             relay->record, std::to_string(monitor->second).c_str(), &record,
             static_cast<pa_stream_flags_t>(PA_STREAM_ADJUST_LATENCY |
                                            PA_STREAM_DONT_MOVE)) >= 0;
}

void AudioMixer::CloseRelay(Relay* relay) {
  for (pa_stream* stream : {relay->record, relay->play}) {
    if (!stream) continue;
    pa_stream_set_read_callback(stream, nullptr, nullptr);
    pa_stream_disconnect(stream);
    pa_stream_unref(stream);
  }
  relay->record = relay->play = nullptr;
}

void AudioMixer::OnRecorded(pa_stream* s, size_t, void* data) {
  auto* relay = static_cast<Relay*>(data);
  while (pa_stream_readable_size(s) > 0) {
    const void* bytes = nullptr;
    size_t size = 0;
    if (pa_stream_peek(s, &bytes, &size) < 0 || size == 0) return;
    // Ohne `bytes` ist es eine Lücke, dann genügt es weiterzugehen.
    if (bytes && pa_stream_get_state(relay->play) == PA_STREAM_READY &&
        pa_stream_writable_size(relay->play) >= size) {
      std::vector<float> samples(size / sizeof(float));
      memcpy(samples.data(), bytes, samples.size() * sizeof(float));
      for (float& sample : samples) {
        sample = std::clamp(sample * relay->gain, -1.0f, 1.0f);
      }
      pa_stream_write(relay->play, samples.data(),
                      samples.size() * sizeof(float), nullptr, 0,
                      PA_SEEK_RELATIVE);
    }
    pa_stream_drop(s);
  }
}
