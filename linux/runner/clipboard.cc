#include "clipboard.h"

#include <cstring>

namespace {

// So kennzeichnen KeePassXC und andere ein Passwort, mit dem Inhalt „secret“.
constexpr char kSecretHint[] = "x-kde-passwordManagerHint";

// Antwortet und gibt den Aufruf frei.
void Finish(gpointer data, bool secret, const gchar* text) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  g_autoptr(FlValue) found = fl_value_new_map();
  fl_value_set_string_take(found, "secret", fl_value_new_bool(secret));
  if (text != nullptr) {
    fl_value_set_string_take(found, "text", fl_value_new_string(text));
  }
  fl_method_call_respond_success(call, found, nullptr);
}

void OnText(GtkClipboard*, const gchar* text, gpointer data) {
  Finish(data, false, text);
}

void OnHint(GtkClipboard* clipboard, GtkSelectionData* hint, gpointer data) {
  const gint length = gtk_selection_data_get_length(hint);
  if (length >= 6 &&
      memcmp(gtk_selection_data_get_data(hint), "secret", 6) == 0) {
    Finish(data, true, nullptr);
    return;
  }
  gtk_clipboard_request_text(clipboard, OnText, data);
}

}  // namespace

ClipboardWatch::ClipboardWatch()
    : clipboard_(gtk_clipboard_get(GDK_SELECTION_CLIPBOARD)) {
  handler_ = g_signal_connect(
      clipboard_, "owner-change",
      G_CALLBACK(+[](GtkClipboard*, GdkEvent*, gpointer self) {
        static_cast<ClipboardWatch*>(self)->change_++;
      }),
      this);
}

ClipboardWatch::~ClipboardWatch() {
  g_signal_handler_disconnect(clipboard_, handler_);
}

void ClipboardWatch::Read(FlMethodCall* call) {
  gtk_clipboard_request_contents(gtk_clipboard_get(GDK_SELECTION_CLIPBOARD),
                                 gdk_atom_intern_static_string(kSecretHint),
                                 OnHint, g_object_ref(call));
}
