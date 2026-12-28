#include "native_channels.h"

#include <flutter/standard_method_codec.h>

#include <utility>
#include <variant>

#include "clipboard.h"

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

// So oft wird gefragt, ob die Taste noch gehalten wird. Die Nummer darf sich
// nicht mit Zeitgebern von Flutter überschneiden.
constexpr UINT_PTR kReleaseTimer = 0x51;
constexpr UINT kReleaseInterval = 30;

// Der Eintrag für den Start mit dem Rechner, nur für diesen Benutzer.
constexpr wchar_t kRunKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kRunName[] = L"Simul";

std::wstring RunCommand() {
  std::wstring path(32768, L'\0');
  const DWORD length = ::GetModuleFileNameW(nullptr, path.data(),
                                            static_cast<DWORD>(path.size()));
  path.resize(length);
  return L"\"" + path + L"\" --hidden";
}

bool Autostart() {
  return ::RegGetValueW(HKEY_CURRENT_USER, kRunKey, kRunName, RRF_RT_REG_SZ,
                        nullptr, nullptr, nullptr) == ERROR_SUCCESS;
}

bool SetAutostart(bool on) {
  if (!on) {
    return !Autostart() || ::RegDeleteKeyValueW(HKEY_CURRENT_USER, kRunKey,
                                                kRunName) == ERROR_SUCCESS;
  }
  const std::wstring command = RunCommand();
  return ::RegSetKeyValueW(
             HKEY_CURRENT_USER, kRunKey, kRunName, REG_SZ, command.c_str(),
             static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t))) ==
         ERROR_SUCCESS;
}

}  // namespace

NativeChannels::NativeChannels(flutter::BinaryMessenger* messenger,
                               HWND window,
                               WindowActions actions)
    : window_(window), actions_(std::move(actions)) {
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
  window_channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "app.simul/window", &codec);
  window_channel_->SetMethodCallHandler([this](const Call& call, Result result) {
    OnWindow(call, std::move(result));
  });
  clipboard_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "app.simul/clipboard", &codec);
  clipboard_->SetMethodCallHandler([this](const Call& call, Result result) {
    OnClipboard(call, std::move(result));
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
  TellReleased();
}

void NativeChannels::OnHotkey(int number) {
  if (number < 1 || static_cast<size_t>(number) > hotkeys_.size()) return;
  const Hotkey& key = hotkeys_[number - 1];
  if (held_.id != key.id) {
    TellReleased();
    held_ = key;
    ::SetTimer(window_, kReleaseTimer, kReleaseInterval, nullptr);
  }
  keys_->InvokeMethod("pressed", std::make_unique<EncodableValue>(key.id));
}

bool NativeChannels::OnTimer(WPARAM timer) {
  if (timer != kReleaseTimer) return false;
  if ((::GetAsyncKeyState(held_.code) & 0x8000) == 0) TellReleased();
  return true;
}

void NativeChannels::TellReleased() {
  if (held_.id.empty()) return;
  ::KillTimer(window_, kReleaseTimer);
  const std::string id = held_.id;
  held_ = {"", 0};
  keys_->InvokeMethod("released", std::make_unique<EncodableValue>(id));
}

void NativeChannels::TellHidden() {
  window_channel_->InvokeMethod("hidden", nullptr);
}

void NativeChannels::OnWindow(const Call& call, Result result) {
  const std::string& method = call.method_name();
  const bool* on =
      call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
  if (method == "keepRunning" && on) {
    actions_.keep_running(*on);
    result->Success();
  } else if (method == "show") {
    actions_.show();
    result->Success();
  } else if (method == "quit") {
    // Erst antworten, denn danach gibt es diesen Kanal nicht mehr.
    result->Success();
    actions_.quit();
  } else if (method == "autostart") {
    result->Success(EncodableValue(Autostart()));
  } else if (method == "setAutostart" && on) {
    result->Success(EncodableValue(SetAutostart(*on)));
  } else {
    result->NotImplemented();
  }
}

void NativeChannels::OnClipboard(const Call& call, Result result) {
  if (call.method_name() == "change") {
    result->Success(EncodableValue(ClipboardChange()));
  } else if (call.method_name() == "read") {
    const std::optional<ClipboardText> found = ReadClipboard(window_);
    if (!found) {
      result->Success();
      return;
    }
    result->Success(EncodableValue(EncodableMap{
        {EncodableValue("text"),
         found->text ? EncodableValue(*found->text) : EncodableValue()},
        {EncodableValue("secret"), EncodableValue(found->secret)},
    }));
  } else if (const std::string* text =
                 call.arguments() ? std::get_if<std::string>(call.arguments())
                                  : nullptr;
             text && call.method_name() == "writeSecret") {
    result->Success(EncodableValue(WriteSecretClipboard(window_, *text)));
  } else {
    result->NotImplemented();
  }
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
      hotkeys_.push_back({id, static_cast<int>(code)});
    } else {
      failed.push_back(EncodableValue(id));
    }
  }
  result->Success(EncodableValue(failed));
}
