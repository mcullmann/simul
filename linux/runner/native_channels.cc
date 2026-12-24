#include "native_channels.h"

#include <cstring>
#include <set>
#include <string>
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

void Answer(FlMethodCall* call, FlValue* value) {
  g_autoptr(FlValue) result = value;
  fl_method_call_respond_success(call, result, nullptr);
}

}  // namespace

NativeChannels::NativeChannels(FlBinaryMessenger* messenger)
    : hotkeys_([this](const std::string& id) {
        g_autoptr(FlValue) value = fl_value_new_string(id.c_str());
        fl_method_channel_invoke_method(keys_, "pressed", value, nullptr,
                                        nullptr, nullptr);
      }) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  sound_ = fl_method_channel_new(messenger, "app.simul/sound",
                                 FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(sound_, OnSound, this, nullptr);
  keys_ = fl_method_channel_new(messenger, "app.simul/hotkeys",
                                FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(keys_, OnHotkeys, this, nullptr);
}

NativeChannels::~NativeChannels() {
  g_object_unref(sound_);
  g_object_unref(keys_);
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
