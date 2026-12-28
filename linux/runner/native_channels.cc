#include "native_channels.h"

#include <cstring>
#include <set>
#include <string>
#include <utility>
#include <vector>

namespace {

std::string Text(FlValue* map, const char* key) {
  FlValue* value = fl_value_lookup_string(map, key);
  return value && fl_value_get_type(value) == FL_VALUE_TYPE_STRING
             ? fl_value_get_string(value)
             : "";
}

bool Flag(FlValue* map, const char* key) {
  FlValue* value = fl_value_lookup_string(map, key);
  return value && fl_value_get_type(value) == FL_VALUE_TYPE_BOOL &&
         fl_value_get_bool(value);
}

int64_t Number(FlValue* map, const char* key) {
  FlValue* value = fl_value_lookup_string(map, key);
  return value && fl_value_get_type(value) == FL_VALUE_TYPE_INT
             ? fl_value_get_int(value)
             : 0;
}

double Decimal(FlValue* map, const char* key) {
  FlValue* value = fl_value_lookup_string(map, key);
  return value && fl_value_get_type(value) == FL_VALUE_TYPE_FLOAT
             ? fl_value_get_float(value)
             : 0;
}

void Answer(FlMethodCall* call, FlValue* value) {
  g_autoptr(FlValue) result = value;
  fl_method_call_respond_success(call, result, nullptr);
}

}  // namespace

NativeChannels::NativeChannels(FlBinaryMessenger* messenger,
                               FlTextureRegistrar* textures,
                               WindowActions window)
    : window_(std::move(window)),
      textures_(FL_TEXTURE_REGISTRAR(g_object_ref(textures))),
      hotkeys_([this](const std::string& id) { TellKey("pressed", id); },
               [this](const std::string& id) { TellKey("released", id); }) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  sound_ = fl_method_channel_new(messenger, "app.simul/sound",
                                 FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(sound_, OnSound, this, nullptr);
  keys_ = fl_method_channel_new(messenger, "app.simul/hotkeys",
                                FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(keys_, OnHotkeys, this, nullptr);
  video_ = fl_method_channel_new(messenger, "app.simul/video",
                                 FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(video_, OnVideo, this, nullptr);
  window_channel_ = fl_method_channel_new(messenger, "app.simul/window",
                                          FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(window_channel_, OnWindow, this,
                                            nullptr);
  clipboard_channel_ = fl_method_channel_new(messenger, "app.simul/clipboard",
                                             FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(clipboard_channel_, OnClipboard,
                                            this, nullptr);
}

NativeChannels::~NativeChannels() {
  g_object_unref(sound_);
  g_object_unref(keys_);
  videos_.clear();
  g_object_unref(video_);
  g_object_unref(window_channel_);
  g_object_unref(clipboard_channel_);
  g_object_unref(textures_);
}

void NativeChannels::OnSound(FlMethodChannel*,
                             FlMethodCall* call,
                             gpointer data) {
  AudioMixer& mixer = static_cast<NativeChannels*>(data)->mixer_;
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  const bool has_args = fl_value_get_type(args) == FL_VALUE_TYPE_MAP;

  if (strcmp(method, "apps") == 0) {
    // Null heißt: Der Tondienst hat noch nicht geantwortet.
    if (!mixer.Ready()) return Answer(call, fl_value_new_null());
    FlValue* list = fl_value_new_list();
    for (const AudioMixer::App& app : mixer.Apps()) {
      FlValue* item = fl_value_new_map();
      fl_value_set_string_take(item, "id", fl_value_new_string(app.id.c_str()));
      fl_value_set_string_take(item, "name",
                               fl_value_new_string(app.name.c_str()));
      fl_value_set_string_take(item, "volume", fl_value_new_float(app.volume));
      fl_value_set_string_take(item, "muted", fl_value_new_bool(app.muted));
      fl_value_append_take(list, item);
    }
    return Answer(call, list);
  }
  if (strcmp(method, "setVolume") == 0 && has_args) {
    FlValue* volume = fl_value_lookup_string(args, "volume");
    if (volume && fl_value_get_type(volume) == FL_VALUE_TYPE_FLOAT) {
      mixer.SetVolume(Text(args, "id"), fl_value_get_float(volume));
    }
    return Answer(call, fl_value_new_null());
  }
  if (strcmp(method, "setMuted") == 0 && has_args) {
    mixer.SetMuted(Text(args, "id"), Flag(args, "muted"));
    return Answer(call, fl_value_new_null());
  }
  if (strcmp(method, "startShare") == 0 && has_args) {
    std::set<std::string> ids;
    FlValue* list = fl_value_lookup_string(args, "ids");
    if (list && fl_value_get_type(list) == FL_VALUE_TYPE_LIST) {
      for (size_t i = 0; i < fl_value_get_length(list); i++) {
        FlValue* id = fl_value_get_list_value(list, i);
        if (fl_value_get_type(id) == FL_VALUE_TYPE_STRING) {
          ids.insert(fl_value_get_string(id));
        }
      }
    }
    mixer.StartShare(Flag(args, "everything"), ids);
    return Answer(call, fl_value_new_null());
  }
  if (strcmp(method, "shareReady") == 0) {
    return Answer(call, fl_value_new_bool(mixer.ShareReady()));
  }
  if (strcmp(method, "shareAttached") == 0) {
    return Answer(call, fl_value_new_bool(mixer.ShareAttached()));
  }
  if (strcmp(method, "stopShare") == 0) {
    mixer.StopShare();
    return Answer(call, fl_value_new_null());
  }
  fl_method_call_respond_not_implemented(call, nullptr);
}

void NativeChannels::TellHidden() {
  fl_method_channel_invoke_method(window_channel_, "hidden", nullptr, nullptr,
                                  nullptr, nullptr);
}

void NativeChannels::OnWindow(FlMethodChannel*,
                              FlMethodCall* call,
                              gpointer data) {
  const WindowActions& window = static_cast<NativeChannels*>(data)->window_;
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  if (strcmp(method, "keepRunning") == 0 &&
      fl_value_get_type(args) == FL_VALUE_TYPE_BOOL) {
    window.keep_running(fl_value_get_bool(args));
  } else if (strcmp(method, "show") == 0) {
    window.show();
  } else if (strcmp(method, "quit") == 0) {
    window.quit();
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  Answer(call, fl_value_new_null());
}

void NativeChannels::OnClipboard(FlMethodChannel*,
                                 FlMethodCall* call,
                                 gpointer data) {
  auto* self = static_cast<NativeChannels*>(data);
  const gchar* method = fl_method_call_get_name(call);
  if (strcmp(method, "change") == 0) {
    return Answer(call, fl_value_new_int(self->clipboard_.change()));
  }
  if (strcmp(method, "read") == 0) return ClipboardWatch::Read(call);
  FlValue* args = fl_method_call_get_args(call);
  if (strcmp(method, "writeSecret") == 0 &&
      fl_value_get_type(args) == FL_VALUE_TYPE_STRING) {
    const gchar* text = fl_value_get_string(args);
    return Answer(call, fl_value_new_bool(ClipboardWatch::WriteSecret(text)));
  }
  fl_method_call_respond_not_implemented(call, nullptr);
}

void NativeChannels::TellKey(const char* method, const std::string& id) {
  g_autoptr(FlValue) value = fl_value_new_string(id.c_str());
  fl_method_channel_invoke_method(keys_, method, value, nullptr, nullptr,
                                  nullptr);
}

void NativeChannels::OnHotkeys(FlMethodChannel*,
                               FlMethodCall* call,
                               gpointer data) {
  auto* self = static_cast<NativeChannels*>(data);
  FlValue* args = fl_method_call_get_args(call);
  if (strcmp(fl_method_call_get_name(call), "set") != 0 ||
      fl_value_get_type(args) != FL_VALUE_TYPE_LIST) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  std::vector<Hotkeys::Binding> bindings;
  for (size_t i = 0; i < fl_value_get_length(args); i++) {
    FlValue* item = fl_value_get_list_value(args, i);
    if (fl_value_get_type(item) != FL_VALUE_TYPE_MAP) continue;
    Hotkeys::Binding binding;
    binding.id = Text(item, "id");
    binding.key = Text(item, "x11");
    binding.control = Flag(item, "control");
    binding.alt = Flag(item, "alt");
    binding.shift = Flag(item, "shift");
    binding.meta = Flag(item, "meta");
    bindings.push_back(binding);
  }
  FlValue* failed = fl_value_new_list();
  for (const std::string& id : self->hotkeys_.Set(bindings)) {
    fl_value_append_take(failed, fl_value_new_string(id.c_str()));
  }
  Answer(call, failed);
}

void NativeChannels::TellVideo(int64_t id, const char* type, FlValue* event) {
  g_autoptr(FlValue) value = event;
  fl_value_set_string_take(value, "id", fl_value_new_int(id));
  fl_value_set_string_take(value, "type", fl_value_new_string(type));
  fl_method_channel_invoke_method(video_, "event", value, nullptr, nullptr,
                                  nullptr);
}

void NativeChannels::CreateVideo(FlMethodCall* call, const std::string& uri) {
  const int64_t id = next_video_++;
  VideoPlayer::Listener listener;
  listener.ready = [this, id](int width, int height, int64_t duration) {
    FlValue* event = fl_value_new_map();
    fl_value_set_string_take(event, "width", fl_value_new_int(width));
    fl_value_set_string_take(event, "height", fl_value_new_int(height));
    fl_value_set_string_take(event, "duration", fl_value_new_int(duration));
    TellVideo(id, "ready", event);
  };
  listener.seeked = [this, id] { TellVideo(id, "seeked", fl_value_new_map()); };
  listener.completed = [this, id] {
    TellVideo(id, "completed", fl_value_new_map());
  };
  listener.failed = [this, id](const std::string& reason) {
    FlValue* event = fl_value_new_map();
    fl_value_set_string_take(event, "reason",
                             fl_value_new_string(reason.c_str()));
    TellVideo(id, "failed", event);
  };
  auto player =
      std::make_unique<VideoPlayer>(textures_, uri, std::move(listener));
  if (!player->usable()) {
    fl_method_call_respond_error(call, "codec", "GStreamer fehlt", nullptr,
                                 nullptr);
    return;
  }
  FlValue* result = fl_value_new_map();
  fl_value_set_string_take(result, "id", fl_value_new_int(id));
  fl_value_set_string_take(result, "texture",
                           fl_value_new_int(player->texture_id()));
  videos_[id] = std::move(player);
  Answer(call, result);
}

void NativeChannels::OnVideo(FlMethodChannel*,
                             FlMethodCall* call,
                             gpointer data) {
  auto* self = static_cast<NativeChannels*>(data);
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  if (strcmp(method, "init") == 0) {
    // Nach einem Neustart der Oberfläche kennt Dart die alten nicht mehr.
    self->videos_.clear();
    return Answer(call, fl_value_new_null());
  }
  if (fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  if (strcmp(method, "create") == 0) {
    return self->CreateVideo(call, Text(args, "uri"));
  }
  const auto found = self->videos_.find(Number(args, "id"));
  if (found == self->videos_.end()) {
    fl_method_call_respond_error(call, "gone", "Das Video ist schon zu",
                                 nullptr, nullptr);
    return;
  }
  VideoPlayer& player = *found->second;
  if (strcmp(method, "position") == 0) {
    return Answer(call, fl_value_new_int(player.PositionMs()));
  }
  if (strcmp(method, "snapshot") == 0) {
    VideoPlayer::Picture picture;
    if (!player.Snapshot(static_cast<int>(Number(args, "maxSide")), &picture)) {
      return Answer(call, fl_value_new_null());
    }
    FlValue* result = fl_value_new_map();
    fl_value_set_string_take(
        result, "jpeg",
        fl_value_new_uint8_list(picture.jpeg.data(), picture.jpeg.size()));
    fl_value_set_string_take(result, "width", fl_value_new_int(picture.width));
    fl_value_set_string_take(result, "height",
                             fl_value_new_int(picture.height));
    return Answer(call, result);
  }
  if (strcmp(method, "play") == 0) {
    player.Play();
  } else if (strcmp(method, "pause") == 0) {
    player.Pause();
  } else if (strcmp(method, "seek") == 0) {
    player.Seek(Number(args, "position"));
  } else if (strcmp(method, "speed") == 0) {
    player.SetSpeed(Decimal(args, "value"));
  } else if (strcmp(method, "volume") == 0) {
    player.SetVolume(Decimal(args, "value"));
  } else if (strcmp(method, "looping") == 0) {
    player.SetLooping(Flag(args, "value"));
  } else if (strcmp(method, "dispose") == 0) {
    self->videos_.erase(found);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  Answer(call, fl_value_new_null());
}
