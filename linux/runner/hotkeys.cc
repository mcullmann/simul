#include "hotkeys.h"

#include <X11/XKBlib.h>
#include <X11/Xlib.h>
#include <glib-unix.h>
#include <glib.h>

#include <utility>

namespace {

// Feststell- und Zahlentaste dürfen den Druck nicht verhindern.
constexpr unsigned int kIgnored[] = {0, LockMask, Mod2Mask,
                                     LockMask | Mod2Mask};
constexpr unsigned int kUsed = ControlMask | Mod1Mask | ShiftMask | Mod4Mask;

bool grab_failed = false;

int OnGrabError(Display*, XErrorEvent*) {
  grab_failed = true;
  return 0;
}

}  // namespace

struct Hotkeys::Grab {
  std::string id;
  int code;
  unsigned int modifiers;
};

struct Hotkeys::Impl {
  Display* display = nullptr;
  guint watch = 0;
  std::vector<Grab> grabs;
  // Welche Taste gerade gehalten wird, 0 heißt keine.
  unsigned int held_code = 0;
  std::string held_id;
};

Hotkeys::Hotkeys(Callback pressed, Callback released)
    : pressed_(std::move(pressed)),
      released_(std::move(released)),
      impl_(new Impl) {}

Hotkeys::~Hotkeys() {
  Release();
  if (impl_->watch) g_source_remove(impl_->watch);
  if (impl_->display) XCloseDisplay(impl_->display);
  delete impl_;
}

void Hotkeys::Release() {
  if (!impl_->display) return;
  const Window root = DefaultRootWindow(impl_->display);
  for (const Grab& grab : impl_->grabs) {
    for (unsigned int ignored : kIgnored) {
      XUngrabKey(impl_->display, grab.code, grab.modifiers | ignored, root);
    }
  }
  impl_->grabs.clear();
  impl_->held_code = 0;
  XSync(impl_->display, False);
}

std::vector<std::string> Hotkeys::Set(const std::vector<Binding>& bindings) {
  Release();
  std::vector<std::string> failed;
  if (bindings.empty()) return failed;

  if (!impl_->display) {
    impl_->display = XOpenDisplay(nullptr);
    if (impl_->display) {
      // Gedrückt halten soll fortlaufend wirken, ohne scheinbares Loslassen.
      XkbSetDetectableAutoRepeat(impl_->display, True, nullptr);
      impl_->watch = g_unix_fd_add(
          ConnectionNumber(impl_->display), G_IO_IN,
          [](gint, GIOCondition, gpointer data) -> gboolean {
            auto* self = static_cast<Hotkeys*>(data);
            while (XPending(self->impl_->display) > 0) {
              XEvent event;
              XNextEvent(self->impl_->display, &event);
              Impl* impl = self->impl_;
              // Die Zusatztasten können vorher losgelassen worden sein, es
              // zählt nur die Haupttaste.
              if (event.type == KeyRelease && impl->held_code != 0 &&
                  event.xkey.keycode == impl->held_code) {
                impl->held_code = 0;
                self->released_(impl->held_id);
                continue;
              }
              if (event.type != KeyPress) continue;
              for (const Grab& grab : self->impl_->grabs) {
                if (static_cast<unsigned int>(grab.code) ==
                        event.xkey.keycode &&
                    grab.modifiers == (event.xkey.state & kUsed)) {
                  impl->held_code = event.xkey.keycode;
                  impl->held_id = grab.id;
                  self->pressed_(grab.id);
                  break;
                }
              }
            }
            return G_SOURCE_CONTINUE;
          },
          this);
    }
  }
  if (!impl_->display) {
    for (const Binding& binding : bindings) failed.push_back(binding.id);
    return failed;
  }

  const Window root = DefaultRootWindow(impl_->display);
  // Ist eine Taste schon vergeben, meldet X das als Fehler. Ohne eigene
  // Behandlung würde GTK das Programm beenden.
  XSync(impl_->display, False);
  XErrorHandler previous = XSetErrorHandler(OnGrabError);
  for (const Binding& binding : bindings) {
    const KeySym symbol = XStringToKeysym(binding.key.c_str());
    const int code =
        symbol == NoSymbol ? 0 : XKeysymToKeycode(impl_->display, symbol);
    if (code == 0) {
      failed.push_back(binding.id);
      continue;
    }
    const unsigned int modifiers =
        (binding.control ? ControlMask : 0u) | (binding.alt ? Mod1Mask : 0u) |
        (binding.shift ? ShiftMask : 0u) | (binding.meta ? Mod4Mask : 0u);
    grab_failed = false;
    for (unsigned int ignored : kIgnored) {
      XGrabKey(impl_->display, code, modifiers | ignored, root, False,
               GrabModeAsync, GrabModeAsync);
    }
    XSync(impl_->display, False);
    if (grab_failed) {
      for (unsigned int ignored : kIgnored) {
        XUngrabKey(impl_->display, code, modifiers | ignored, root);
      }
      XSync(impl_->display, False);
      failed.push_back(binding.id);
    } else {
      impl_->grabs.push_back({binding.id, code, modifiers});
    }
  }
  XSetErrorHandler(previous);
  return failed;
}
