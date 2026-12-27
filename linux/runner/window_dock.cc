#include "window_dock.h"

#include <gdk/gdkx.h>

#include <algorithm>
#include <cstring>

namespace {

// So nah am Rand rastet ein schmales Fenster ein.
constexpr int kSnapDistance = 12;
// Breitere Fenster rasten nicht ein.
constexpr int kSnapWidth = 480;
constexpr int kSmallestWidth = 200;
// So lange nach dem Erscheinen oder Lösen rastet nichts ein, in Mikrosekunden.
constexpr gint64 kQuiet = G_USEC_PER_SEC;

bool OnX11(GtkWindow* window) {
  return GDK_IS_X11_DISPLAY(gtk_widget_get_display(GTK_WIDGET(window)));
}

GdkMonitor* MonitorOf(GtkWindow* window) {
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
  return gdk_display_get_monitor_at_window(
      display, gtk_widget_get_window(GTK_WIDGET(window)));
}

// Zeiger auf dem Bildschirm und ob die linke Taste gedrückt ist.
bool PointerDown(GtkWindow* window, int* x) {
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
  GdkWindow* root = gdk_screen_get_root_window(gtk_window_get_screen(window));
  GdkDevice* pointer =
      gdk_seat_get_pointer(gdk_display_get_default_seat(display));
  GdkModifierType state;
  gdk_window_get_device_position(root, pointer, x, nullptr, &state);
  return state & GDK_BUTTON1_MASK;
}

bool Flag(FlValue* map, const char* key) {
  FlValue* value = fl_value_lookup_string(map, key);
  return value && fl_value_get_type(value) == FL_VALUE_TYPE_BOOL &&
         fl_value_get_bool(value);
}

int Size(FlValue* map, const char* key) {
  FlValue* value = fl_value_lookup_string(map, key);
  return value && fl_value_get_type(value) == FL_VALUE_TYPE_FLOAT
             ? static_cast<int>(fl_value_get_float(value) + 0.5)
             : 0;
}

void Answer(FlMethodCall* call, FlValue* value) {
  g_autoptr(FlValue) result = value;
  fl_method_call_respond_success(call, result, nullptr);
}

}  // namespace

WindowDock::WindowDock(GtkWindow* window, FlBinaryMessenger* messenger)
    : window_(GTK_WINDOW(g_object_ref(window))) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  channel_ = fl_method_channel_new(messenger, "app.simul/dock",
                                   FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel_, OnCall, this, nullptr);
  if (!OnX11(window_)) return;
  handlers_[0] =
      g_signal_connect(window_, "map-event", G_CALLBACK(OnMapped), this);
  handlers_[1] =
      g_signal_connect(window_, "focus-in-event", G_CALLBACK(OnFocus), this);
  handlers_[2] =
      g_signal_connect(window_, "focus-out-event", G_CALLBACK(OnFocus), this);
  handlers_[3] =
      g_signal_connect(window_, "configure-event", G_CALLBACK(OnConfigure), this);
  GdkScreen* screen = gtk_window_get_screen(window_);
  monitors_handler_ = g_signal_connect(screen, "monitors-changed",
                                       G_CALLBACK(OnMonitors), this);
  press_hook_ = g_signal_add_emission_hook(
      g_signal_lookup("button-press-event", GTK_TYPE_WIDGET), 0, OnPress, this,
      nullptr);
}

WindowDock::~WindowDock() {
  for (gulong handler : handlers_) {
    if (handler) g_signal_handler_disconnect(window_, handler);
  }
  if (monitors_handler_) {
    g_signal_handler_disconnect(gtk_window_get_screen(window_),
                                monitors_handler_);
    g_signal_remove_emission_hook(
        g_signal_lookup("button-press-event", GTK_TYPE_WIDGET), press_hook_);
  }
  if (settle_timer_) g_source_remove(settle_timer_);
  if (resize_timer_) g_source_remove(resize_timer_);
  if (monitors_timer_) g_source_remove(monitors_timer_);
  g_object_unref(channel_);
  g_object_unref(window_);
}

void WindowDock::OnCall(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  auto* self = static_cast<WindowDock*>(data);
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  const bool x11 = OnX11(self->window_);
  if (strcmp(method, "abilities") == 0) {
    FlValue* result = fl_value_new_map();
    fl_value_set_string_take(result, "dock", fl_value_new_bool(x11));
    fl_value_set_string_take(result, "reserve",
                             fl_value_new_bool(x11 && self->CanReserve()));
    fl_value_set_string_take(result, "framed", fl_value_new_bool(false));
    fl_value_set_string_take(result, "wayland", fl_value_new_bool(!x11));
    return Answer(call, result);
  }
  if (strcmp(method, "dock") == 0 &&
      fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
    Wish wish;
    wish.right = Flag(args, "right");
    wish.reserve = Flag(args, "reserve");
    wish.list = Size(args, "list");
    wish.total = Size(args, "total");
    const bool usable = x11 && wish.list > 0 && wish.total >= wish.list;
    if (usable) self->Dock(wish);
    return Answer(call, fl_value_new_bool(usable));
  }
  if (strcmp(method, "undock") == 0) {
    self->Undock();
  } else if (strcmp(method, "close") == 0) {
    gtk_window_close(self->window_);
  } else if (strcmp(method, "resize") == 0) {
    self->Resize();
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  Answer(call, fl_value_new_null());
}

bool WindowDock::CanReserve() const {
  return gdk_x11_screen_supports_net_wm_hint(
      gtk_window_get_screen(window_),
      gdk_atom_intern_static_string("_NET_WM_STRUT_PARTIAL"));
}

void WindowDock::Dock(const Wish& wish) {
  if (!docked_) {
    was_maximized_ = gtk_window_is_maximized(window_);
    if (was_maximized_) gtk_window_unmaximize(window_);
    gtk_window_get_position(window_, &before_.x, &before_.y);
    gtk_window_get_size(window_, &before_.width, &before_.height);
    Measure();
    docked_ = true;
    gtk_window_set_decorated(window_, FALSE);
    gtk_window_stick(window_);
  }
  wish_ = wish;
  SetType(wish.reserve ? GDK_WINDOW_TYPE_HINT_DOCK
                       : GDK_WINDOW_TYPE_HINT_NORMAL);
  Place();
}

void WindowDock::Undock() {
  if (!docked_) return;
  docked_ = false;
  quiet_until_ = g_get_monotonic_time() + kQuiet;
  SetStrut(0);
  gtk_window_set_keep_above(window_, FALSE);
  gtk_window_set_keep_below(window_, FALSE);
  gtk_window_unstick(window_);
  gtk_window_set_decorated(window_, TRUE);
  SetType(GDK_WINDOW_TYPE_HINT_NORMAL);
  // Nicht wieder an den Rand, wo es gleich von Neuem einrasten könnte.
  const int left = monitor_.x + 48;
  const int right = monitor_.x + monitor_.width - 48 - before_.width;
  const int x = std::max(left, std::min(before_.x, right));
  const int y = std::max(before_.y, free_.y);
  gtk_window_resize(window_, before_.width, before_.height);
  gtk_window_move(window_, x, y);
  if (was_maximized_) gtk_window_maximize(window_);
}

void WindowDock::SetType(GdkWindowTypeHint type) {
  if (type == type_) return;
  type_ = type;
  GtkWidget* widget = GTK_WIDGET(window_);
  const bool visible = gtk_widget_get_visible(widget);
  if (visible) gtk_widget_hide(widget);
  gtk_window_set_type_hint(window_, type);
  if (visible) gtk_window_present(window_);
}

void WindowDock::Measure() {
  GdkMonitor* monitor = MonitorOf(window_);
  gdk_monitor_get_geometry(monitor, &monitor_);
  gdk_monitor_get_workarea(monitor, &free_);
}

void WindowDock::Place() {
  const int width = std::min(wish_.total, free_.width);
  const int x = wish_.right ? free_.x + free_.width - width : free_.x;
  gtk_window_resize(window_, width, free_.height);
  gtk_window_move(window_, x, free_.y);

  // Freigehalten wird vom Rand des ganzen Bildschirms aus. Liegt daneben noch
  // ein Monitor, träfe das auch ihn.
  GdkRectangle all = {};
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window_));
  for (int i = 0; i < gdk_display_get_n_monitors(display); i++) {
    GdkRectangle one;
    gdk_monitor_get_geometry(gdk_display_get_monitor(display, i), &one);
    if (i == 0) {
      all = one;
    } else {
      gdk_rectangle_union(&all, &one, &all);
    }
  }
  const int gap = wish_.right ? all.x + all.width - (free_.x + free_.width)
                              : free_.x - all.x;
  const bool outside = wish_.right
                           ? monitor_.x + monitor_.width == all.x + all.width
                           : monitor_.x == all.x;
  SetStrut(wish_.reserve && outside ? gap + std::min(wish_.list, width) : 0);
  UpdateLayer();
}

void WindowDock::SetStrut(int pixels) {
  GdkWindow* window = gtk_widget_get_window(GTK_WIDGET(window_));
  if (!OnX11(window_) || !window) return;
  const GdkAtom full =
      gdk_atom_intern_static_string("_NET_WM_STRUT_PARTIAL");
  const GdkAtom simple = gdk_atom_intern_static_string("_NET_WM_STRUT");
  if (pixels <= 0) {
    if (!strut_set_) return;
    strut_set_ = false;
    gdk_property_delete(window, full);
    gdk_property_delete(window, simple);
    return;
  }
  strut_set_ = true;
  const int scale = gtk_widget_get_scale_factor(GTK_WIDGET(window_));
  // links, rechts, oben, unten, dann je Seite Anfang und Ende.
  gulong strut[12] = {};
  const int side = wish_.right ? 1 : 0;
  strut[side] = pixels * scale;
  strut[4 + 2 * side] = free_.y * scale;
  strut[5 + 2 * side] = (free_.y + free_.height) * scale - 1;
  const GdkAtom cardinal = gdk_atom_intern_static_string("CARDINAL");
  const auto* bytes = reinterpret_cast<const guchar*>(strut);
  gdk_property_change(window, full, cardinal, 32, GDK_PROP_MODE_REPLACE, bytes,
                      12);
  gdk_property_change(window, simple, cardinal, 32, GDK_PROP_MODE_REPLACE,
                      bytes, 4);
}

void WindowDock::UpdateLayer() {
  if (!docked_) return;
  // Aufgeklappt soll der Chat nichts verdecken, woran man gerade arbeitet.
  const bool open = wish_.total > wish_.list;
  if (type_ == GDK_WINDOW_TYPE_HINT_DOCK) {
    gtk_window_set_keep_above(window_, FALSE);
    gtk_window_set_keep_below(window_, open && !gtk_window_is_active(window_));
  } else {
    gtk_window_set_keep_below(window_, FALSE);
    gtk_window_set_keep_above(window_, !open);
  }
}

void WindowDock::TakeFocus() {
  GdkWindow* window = gtk_widget_get_window(GTK_WIDGET(window_));
  gdk_window_focus(window, gdk_x11_get_server_time(window));
}

void WindowDock::TellMoved(const char* edge, int width) {
  g_autoptr(FlValue) value = fl_value_new_map();
  fl_value_set_string_take(
      value, "edge", edge ? fl_value_new_string(edge) : fl_value_new_null());
  fl_value_set_string_take(value, "width", fl_value_new_float(width));
  fl_method_channel_invoke_method(channel_, "moved", value, nullptr, nullptr,
                                  nullptr);
}

void WindowDock::Resize() {
  if (!docked_ || resize_timer_) return;
  resize_timer_ = g_timeout_add(16, OnResizeTick, this);
}

gboolean WindowDock::OnResizeTick(gpointer data) {
  auto* self = static_cast<WindowDock*>(data);
  int x = 0;
  const bool down = PointerDown(self->window_, &x);
  const GdkRectangle& free = self->free_;
  const bool right = self->wish_.right;
  const int width = std::clamp(right ? free.x + free.width - x : x - free.x,
                               std::min(kSmallestWidth, free.width),
                               free.width);
  gtk_window_resize(self->window_, width, free.height);
  if (right) {
    gtk_window_move(self->window_, free.x + free.width - width, free.y);
  }
  if (down) return G_SOURCE_CONTINUE;
  self->resize_timer_ = 0;
  self->TellMoved(right ? "right" : "left", width);
  return G_SOURCE_REMOVE;
}

gboolean WindowDock::OnMapped(GtkWidget*, GdkEvent*, gpointer data) {
  auto* self = static_cast<WindowDock*>(data);
  // Manche Fensterverwalter suchen beim Erscheinen selbst einen Platz aus.
  if (self->docked_) {
    self->Place();
    self->TakeFocus();
  }
  self->quiet_until_ = g_get_monotonic_time() + kQuiet;
  return FALSE;
}

gboolean WindowDock::OnFocus(GtkWidget*, GdkEvent* event, gpointer data) {
  auto* self = static_cast<WindowDock*>(data);
  if (self->docked_ && self->type_ == GDK_WINDOW_TYPE_HINT_DOCK) {
    // Der Zustand des Fensters ändert sich erst nach diesem Ereignis.
    const bool open = self->wish_.total > self->wish_.list;
    gtk_window_set_keep_below(self->window_,
                              open && !event->focus_change.in);
  }
  return FALSE;
}

gboolean WindowDock::OnPress(GSignalInvocationHint*,
                             guint count,
                             const GValue* values,
                             gpointer data) {
  auto* self = static_cast<WindowDock*>(data);
  if (!self->docked_ || count < 2 || gtk_window_is_active(self->window_)) {
    return TRUE;
  }
  auto* widget = static_cast<GtkWidget*>(g_value_get_object(&values[0]));
  if (gtk_widget_get_toplevel(widget) != GTK_WIDGET(self->window_)) return TRUE;
  self->TakeFocus();
  return TRUE;
}

gboolean WindowDock::OnConfigure(GtkWidget*, GdkEvent* event, gpointer data) {
  auto* self = static_cast<WindowDock*>(data);
  const bool moved = event->configure.x != self->last_x_;
  self->last_x_ = event->configure.x;
  // Nur, was der Nutzer zieht, soll einrasten. Manche Fensterverwalter melden
  // das erst nach dem Loslassen, die Maustaste verrät es also nicht.
  if (!moved || self->docked_ || self->settle_timer_ ||
      g_get_monotonic_time() < self->quiet_until_) {
    return FALSE;
  }
  self->settle_timer_ = g_timeout_add(100, OnSettled, self);
  return FALSE;
}

gboolean WindowDock::OnSettled(gpointer data) {
  auto* self = static_cast<WindowDock*>(data);
  int pointer = 0;
  if (PointerDown(self->window_, &pointer)) return G_SOURCE_CONTINUE;
  self->settle_timer_ = 0;
  if (self->docked_ || gtk_window_is_maximized(self->window_)) {
    return G_SOURCE_REMOVE;
  }
  GdkRectangle frame;
  gdk_window_get_frame_extents(
      gtk_widget_get_window(GTK_WIDGET(self->window_)), &frame);
  if (frame.width > kSnapWidth) return G_SOURCE_REMOVE;
  self->Measure();
  const GdkRectangle& free = self->free_;
  int width = 0;
  gtk_window_get_size(self->window_, &width, nullptr);
  if (frame.x <= free.x + kSnapDistance) {
    self->TellMoved("left", width);
  } else if (frame.x + frame.width >= free.x + free.width - kSnapDistance) {
    self->TellMoved("right", width);
  }
  return G_SOURCE_REMOVE;
}

void WindowDock::OnMonitors(GdkScreen*, gpointer data) {
  auto* self = static_cast<WindowDock*>(data);
  if (!self->docked_) return;
  // Ohne eigenen Platz sieht man, was die anderen Leisten übrig lassen. Der
  // Fensterverwalter braucht einen Moment, das neu zu rechnen.
  self->SetStrut(0);
  if (self->monitors_timer_) g_source_remove(self->monitors_timer_);
  self->monitors_timer_ = g_timeout_add(500, OnMonitorsSettled, self);
}

gboolean WindowDock::OnMonitorsSettled(gpointer data) {
  auto* self = static_cast<WindowDock*>(data);
  self->monitors_timer_ = 0;
  if (self->docked_) {
    self->Measure();
    self->Place();
  }
  return G_SOURCE_REMOVE;
}
