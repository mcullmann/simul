#ifndef RUNNER_CLIPBOARD_H_
#define RUNNER_CLIPBOARD_H_

#include <windows.h>

#include <cstdint>
#include <optional>
#include <string>

struct ClipboardText {
  std::optional<std::string> text;
  // Die App, aus der es stammt, will es nicht weitergegeben haben.
  bool secret = false;
};

// Wechselt mit jedem Kopieren.
int64_t ClipboardChange();

// Leer, wenn eine andere App die Zwischenablage gerade belegt.
std::optional<ClipboardText> ReadClipboard(HWND window);

#endif  // RUNNER_CLIPBOARD_H_
