#ifndef RUNNER_CLIPBOARD_H_
#define RUNNER_CLIPBOARD_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#include <cstdint>

// Zählt, wie oft etwas kopiert wurde, und liest Text. Unter Wayland erfährt eine
// App davon nur, während ihr Fenster vorne ist.
class ClipboardWatch {
 public:
  ClipboardWatch();
  ~ClipboardWatch();
  ClipboardWatch(const ClipboardWatch&) = delete;
  ClipboardWatch& operator=(const ClipboardWatch&) = delete;

  int64_t change() const { return change_; }

  // Beantwortet `call`, sobald die App, aus der der Inhalt stammt, ihn liefert.
  static void Read(FlMethodCall* call);

  // Legt Text mit der Kennzeichnung als Passwort hinein.
  static bool WriteSecret(const gchar* text);

 private:
  GtkClipboard* clipboard_;
  gulong handler_;
  int64_t change_ = 0;
};

#endif  // RUNNER_CLIPBOARD_H_
