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

// Die Kennzeichnung unter den angebotenen Formaten, alles andere ist Text.
constexpr guint kHintInfo = 1;

void OnGet(GtkClipboard*, GtkSelectionData* data, guint info, gpointer text) {
  if (info == kHintInfo) {
    gtk_selection_data_set(data, gtk_selection_data_get_target(data), 8,
                           reinterpret_cast<const guchar*>("secret"), 6);
    return;
  }
  gtk_selection_data_set_text(data, static_cast<const gchar*>(text), -1);
}

void OnClear(GtkClipboard*, gpointer text) {
  g_free(text);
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

bool ClipboardWatch::WriteSecret(const gchar* text) {
  GtkTargetList* list = gtk_target_list_new(nullptr, 0);
  gtk_target_list_add_text_targets(list, 0);
  gtk_target_list_add(list, gdk_atom_intern_static_string(kSecretHint), 0,
                      kHintInfo);
  gint count = 0;
  GtkTargetEntry* targets = gtk_target_table_new_from_list(list, &count);
  gchar* copy = g_strdup(text);
  const gboolean done = gtk_clipboard_set_with_data(
      gtk_clipboard_get(GDK_SELECTION_CLIPBOARD), targets, count, OnGet,
      OnClear, copy);
  if (!done) g_free(copy);
  gtk_target_table_free(targets, count);
  gtk_target_list_unref(list);
  return done;
}
