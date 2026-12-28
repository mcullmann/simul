#include "audio_mixer.h"

#include <windows.h>

#include <audiopolicy.h>
#include <mmdeviceapi.h>
#include <wrl/client.h>

#include <algorithm>
#include <cmath>

#include "utils.h"

namespace {

using Microsoft::WRL::ComPtr;

// Pfad des Programms hinter einer Prozessnummer, oder leer.
std::wstring ProcessPath(DWORD pid) {
  HANDLE process = ::OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (!process) return L"";
  wchar_t path[MAX_PATH];
  DWORD size = MAX_PATH;
  const BOOL ok = ::QueryFullProcessImageNameW(process, 0, path, &size);
  ::CloseHandle(process);
  return ok ? std::wstring(path, size) : L"";
}

}  // namespace

void AudioMixer::ForEach(
    const std::function<void(const std::string&,
                             const std::string&,
                             ISimpleAudioVolume*)>& visit) {
  ComPtr<IMMDeviceEnumerator> devices;
  ComPtr<IMMDevice> device;
  ComPtr<IAudioSessionManager2> manager;
  ComPtr<IAudioSessionEnumerator> sessions;
  int count = 0;
  if (FAILED(::CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                                CLSCTX_ALL, IID_PPV_ARGS(&devices))) ||
      FAILED(devices->GetDefaultAudioEndpoint(eRender, eConsole, &device)) ||
      FAILED(device->Activate(
          __uuidof(IAudioSessionManager2), CLSCTX_ALL, nullptr,
          reinterpret_cast<void**>(manager.GetAddressOf()))) ||
      FAILED(manager->GetSessionEnumerator(&sessions)) ||
      FAILED(sessions->GetCount(&count))) {
    return;
  }
  for (int i = 0; i < count; i++) {
    ComPtr<IAudioSessionControl> control;
    ComPtr<IAudioSessionControl2> details;
    ComPtr<ISimpleAudioVolume> volume;
    AudioSessionState state = AudioSessionStateExpired;
    DWORD pid = 0;
    if (FAILED(sessions->GetSession(i, &control)) ||
        FAILED(control.As(&details)) || FAILED(control.As(&volume)) ||
        FAILED(control->GetState(&state)) ||
        state == AudioSessionStateExpired ||
        details->IsSystemSoundsSession() == S_OK ||
        FAILED(details->GetProcessId(&pid)) || pid == 0 ||
        pid == ::GetCurrentProcessId()) {
      continue;
    }
    const std::wstring path = ProcessPath(pid);
    if (path.empty()) continue;
    std::wstring name = path.substr(path.find_last_of(L'\\') + 1);
    const std::string id = Utf8FromUtf16(name.c_str());
    if (name.size() > 4 &&
        ::_wcsicmp(name.c_str() + name.size() - 4, L".exe") == 0) {
      name.resize(name.size() - 4);
    }
    visit(id, Utf8FromUtf16(name.c_str()), volume.Get());
  }
}

std::vector<AudioMixer::App> AudioMixer::Apps() {
  std::vector<App> apps;
  ForEach([&apps](const std::string& id, const std::string& name,
                  ISimpleAudioVolume* volume) {
    float level = 0;
    BOOL muted = FALSE;
    if (FAILED(volume->GetMasterVolume(&level)) ||
        FAILED(volume->GetMute(&muted))) {
      return;
    }
    for (App& app : apps) {
      if (app.id != id) continue;
      // Ein Programm mit mehreren Tonströmen erscheint nur einmal.
      app.volume = std::max(app.volume, static_cast<double>(level));
      app.muted = app.muted && muted;
      return;
    }
    apps.push_back({id, name, level, muted != FALSE});
  });
  return apps;
}

void AudioMixer::SetVolume(const std::string& id, double volume) {
  if (!std::isfinite(volume)) return;
  const float level = static_cast<float>(std::clamp(volume, 0.0, 1.0));
  ForEach([&](const std::string& app, const std::string&,
              ISimpleAudioVolume* control) {
    if (app == id) control->SetMasterVolume(level, nullptr);
  });
}

void AudioMixer::SetMuted(const std::string& id, bool muted) {
  ForEach([&](const std::string& app, const std::string&,
              ISimpleAudioVolume* control) {
    if (app == id) control->SetMute(muted ? TRUE : FALSE, nullptr);
  });
}
