#ifndef RUNNER_AUDIO_MIXER_H_
#define RUNNER_AUDIO_MIXER_H_

#include <functional>
#include <string>
#include <vector>

struct ISimpleAudioVolume;

// Lautstärke anderer Programme, wie im Lautstärkemixer von Windows.
// Alle Aufrufe kommen vom Hauptthread, dort ist COM schon gestartet.
class AudioMixer {
 public:
  struct App {
    std::string id;
    std::string name;
    double volume = 0;
    bool muted = false;
  };

  std::vector<App> Apps();
  void SetVolume(const std::string& id, double volume);
  void SetMuted(const std::string& id, bool muted);

 private:
  // Geht die Tonausgaben aller anderen Programme auf dem Standardgerät durch.
  static void ForEach(
      const std::function<void(const std::string& id,
                               const std::string& name,
                               ISimpleAudioVolume* volume)>& visit);
};

#endif  // RUNNER_AUDIO_MIXER_H_
