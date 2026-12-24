#include "native_channels.h"

#include <flutter/standard_method_codec.h>

#include <utility>
#include <variant>

namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

template <typename T>
T Read(const EncodableMap& map, const char* key, T fallback) {
  const auto found = map.find(EncodableValue(key));
  if (found == map.end()) return fallback;
  const T* value = std::get_if<T>(&found->second);
  return value ? *value : fallback;
}

}  // namespace

NativeChannels::NativeChannels(flutter::BinaryMessenger* messenger, HWND window)
    : window_(window) {
  const auto& codec = flutter::StandardMethodCodec::GetInstance();
  sound_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "app.simul/sound", &codec);
  sound_->SetMethodCallHandler([this](const Call& call, Result result) {
    OnSound(call, std::move(result));
  });
  keys_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "app.simul/hotkeys", &codec);
  keys_->SetMethodCallHandler([this](const Call& call, Result result) {
    OnHotkeys(call, std::move(result));
  });
}

NativeChannels::~NativeChannels() {
  Release();
}

void NativeChannels::Release() {
  for (size_t i = 0; i < hotkeys_.size(); i++) {
    ::UnregisterHotKey(window_, static_cast<int>(i) + 1);
  }
  hotkeys_.clear();
}

void NativeChannels::OnHotkey(int number) {
  if (number < 1 || static_cast<size_t>(number) > hotkeys_.size()) return;
  keys_->InvokeMethod("pressed",
                      std::make_unique<EncodableValue>(hotkeys_[number - 1]));
}

void NativeChannels::OnSound(const Call& call, Result result) {
  if (call.method_name() == "apps") {
    EncodableList list;
    for (const AudioMixer::App& app : mixer_.Apps()) {
      list.push_back(EncodableValue(EncodableMap{
          {EncodableValue("id"), EncodableValue(app.id)},
          {EncodableValue("name"), EncodableValue(app.name)},
          {EncodableValue("volume"), EncodableValue(app.volume)},
          {EncodableValue("muted"), EncodableValue(app.muted)},
      }));
    }
    result->Success(EncodableValue(list));
    return;
  }
  const EncodableMap* args =
      call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr;
  if (args && call.method_name() == "setVolume") {
    const double volume = Read<double>(*args, "volume", -1);
    if (volume >= 0) {
      mixer_.SetVolume(Read<std::string>(*args, "id", ""), volume);
    }
    result->Success();
  } else if (args && call.method_name() == "setMuted") {
    mixer_.SetMuted(Read<std::string>(*args, "id", ""),
                    Read<bool>(*args, "muted", false));
    result->Success();
  } else {
    result->NotImplemented();
  }
}

void NativeChannels::OnHotkeys(const Call& call, Result result) {
  const EncodableList* args =
      call.arguments() ? std::get_if<EncodableList>(call.arguments()) : nullptr;
  if (!args || call.method_name() != "set") {
    result->NotImplemented();
    return;
  }
  Release();
  EncodableList failed;
  for (const EncodableValue& item : *args) {
    const EncodableMap* key = std::get_if<EncodableMap>(&item);
    if (!key) continue;
    const std::string id = Read<std::string>(*key, "id", "");
    const UINT modifiers = (Read<bool>(*key, "control", false) ? MOD_CONTROL : 0) |
                           (Read<bool>(*key, "alt", false) ? MOD_ALT : 0) |
                           (Read<bool>(*key, "shift", false) ? MOD_SHIFT : 0) |
                           (Read<bool>(*key, "meta", false) ? MOD_WIN : 0);
    const UINT code = static_cast<UINT>(Read<int32_t>(*key, "windows", 0));
    if (code != 0 &&
        ::RegisterHotKey(window_, static_cast<int>(hotkeys_.size()) + 1,
                         modifiers, code)) {
      hotkeys_.push_back(id);
    } else {
      failed.push_back(EncodableValue(id));
    }
  }
  result->Success(EncodableValue(failed));
}
