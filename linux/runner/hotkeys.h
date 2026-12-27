#ifndef RUNNER_HOTKEYS_H_
#define RUNNER_HOTKEYS_H_

#include <functional>
#include <string>
#include <vector>

// Tasten, die auch wirken, während ein anderes Programm vorne ist.
//
// Nutzt eine eigene Verbindung zum X-Server. Unter Wayland erreicht sie nur
// Programme, die über XWayland laufen, das sind die meisten Spiele.
class Hotkeys {
 public:
  struct Binding {
    std::string id;
    std::string key;  // Name der Taste wie in X11/keysymdef.h, ohne "XK_"
    bool control = false;
    bool alt = false;
    bool shift = false;
    bool meta = false;
  };

  using Callback = std::function<void(const std::string&)>;

  Hotkeys(Callback pressed, Callback released);
  ~Hotkeys();
  Hotkeys(const Hotkeys&) = delete;
  Hotkeys& operator=(const Hotkeys&) = delete;

  // Ersetzt alle Tasten. Liefert, was sich nicht belegen ließ.
  std::vector<std::string> Set(const std::vector<Binding>& bindings);

 private:
  struct Grab;
  struct Impl;
  void Release();

  Callback pressed_;
  Callback released_;
  Impl* impl_;
};

#endif  // RUNNER_HOTKEYS_H_
