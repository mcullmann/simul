#include "tray_icon.h"

#include <cairo.h>

#include <cstdint>
#include <cstring>
#include <utility>

namespace {

constexpr char kPath[] = "/StatusNotifierItem";
constexpr char kWatcher[] = "org.kde.StatusNotifierWatcher";
constexpr int kSize = 48;

constexpr char kInterface[] = R"XML(
<node>
  <interface name="org.kde.StatusNotifierItem">
    <property name="Category" type="s" access="read"/>
    <property name="Id" type="s" access="read"/>
    <property name="Title" type="s" access="read"/>
    <property name="Status" type="s" access="read"/>
    <property name="WindowId" type="i" access="read"/>
    <property name="IconName" type="s" access="read"/>
    <property name="IconPixmap" type="a(iiay)" access="read"/>
    <property name="ItemIsMenu" type="b" access="read"/>
    <method name="Activate">
      <arg type="i" direction="in"/>
      <arg type="i" direction="in"/>
    </method>
    <method name="SecondaryActivate">
      <arg type="i" direction="in"/>
      <arg type="i" direction="in"/>
    </method>
    <method name="ContextMenu">
      <arg type="i" direction="in"/>
      <arg type="i" direction="in"/>
    </method>
    <method name="Scroll">
      <arg type="i" direction="in"/>
      <arg type="s" direction="in"/>
    </method>
  </interface>
</node>)XML";

// Eine Sprechblase in der Akzentfarbe, als ARGB in Netzwerk-Reihenfolge.
GVariant* Picture() {
  cairo_surface_t* surface =
      cairo_image_surface_create(CAIRO_FORMAT_ARGB32, kSize, kSize);
  cairo_t* cr = cairo_create(surface);
  cairo_set_source_rgb(cr, 0x2F / 255.0, 0x6F / 255.0, 0xED / 255.0);
  cairo_arc(cr, 24, 22, 19, 0, 2 * G_PI);
  cairo_fill(cr);
  cairo_move_to(cr, 8, 30);
  cairo_line_to(cr, 6, 46);
  cairo_line_to(cr, 24, 39);
  cairo_close_path(cr);
  cairo_fill(cr);
  cairo_set_source_rgb(cr, 1, 1, 1);
  for (int i = 0; i < 3; i++) {
    cairo_arc(cr, 15 + i * 9, 22, 3, 0, 2 * G_PI);
    cairo_fill(cr);
  }
  cairo_destroy(cr);
  cairo_surface_flush(surface);

  GVariantBuilder bytes;
  g_variant_builder_init(&bytes, G_VARIANT_TYPE("ay"));
  const unsigned char* data = cairo_image_surface_get_data(surface);
  const int stride = cairo_image_surface_get_stride(surface);
  for (int y = 0; y < kSize; y++) {
    for (int x = 0; x < kSize; x++) {
      uint32_t pixel;
      memcpy(&pixel, data + y * stride + x * 4, 4);
      for (int shift = 24; shift >= 0; shift -= 8) {
        g_variant_builder_add(&bytes, "y",
                              static_cast<guchar>((pixel >> shift) & 0xFF));
      }
    }
  }
  cairo_surface_destroy(surface);

  GVariantBuilder list;
  g_variant_builder_init(&list, G_VARIANT_TYPE("a(iiay)"));
  g_variant_builder_add(&list, "(iiay)", kSize, kSize, &bytes);
  return g_variant_builder_end(&list);
}

}  // namespace

TrayIcon::TrayIcon(std::function<void()> on_click)
    : on_click_(std::move(on_click)), cancel_(g_cancellable_new()) {
  g_autofree gchar* address =
      g_dbus_address_get_for_bus_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (address == nullptr) return;
  // Eine eigene Verbindung: Erst an deren Ende merkt die Leiste, dass das
  // Symbol weg ist. Die geteilte endet mit dem Programm.
  g_dbus_connection_new_for_address(
      address,
      static_cast<GDBusConnectionFlags>(
          G_DBUS_CONNECTION_FLAGS_AUTHENTICATION_CLIENT |
          G_DBUS_CONNECTION_FLAGS_MESSAGE_BUS_CONNECTION),
      nullptr, cancel_, OnBus, this);
}

TrayIcon::~TrayIcon() {
  g_cancellable_cancel(cancel_);
  g_object_unref(cancel_);
  if (watch_ != 0) g_bus_unwatch_name(watch_);
  if (object_ != 0) g_dbus_connection_unregister_object(bus_, object_);
  if (info_ != nullptr) g_dbus_node_info_unref(info_);
  if (bus_ != nullptr) {
    g_dbus_connection_close(bus_, nullptr, nullptr, nullptr);
    g_object_unref(bus_);
  }
}

void TrayIcon::OnBus(GObject*, GAsyncResult* result, gpointer data) {
  GDBusConnection* bus =
      g_dbus_connection_new_for_address_finish(result, nullptr);
  // Nach einem Abbruch gibt es `data` nicht mehr.
  if (bus != nullptr) static_cast<TrayIcon*>(data)->Start(bus);
}

void TrayIcon::Start(GDBusConnection* bus) {
  bus_ = bus;
  g_dbus_connection_set_exit_on_close(bus_, FALSE);
  info_ = g_dbus_node_info_new_for_xml(kInterface, nullptr);
  static const GDBusInterfaceVTable table = {OnCall, OnGet, nullptr, {}};
  object_ = g_dbus_connection_register_object(
      bus_, kPath, info_->interfaces[0], &table, this, nullptr, nullptr);
  // Meldet das Symbol auch dann an, wenn die Leiste später oder neu startet.
  watch_ = g_bus_watch_name_on_connection(bus_, kWatcher,
                                          G_BUS_NAME_WATCHER_FLAGS_NONE,
                                          OnWatcher, nullptr, this, nullptr);
}

void TrayIcon::OnWatcher(GDBusConnection* bus,
                         const gchar*,
                         const gchar*,
                         gpointer) {
  g_dbus_connection_call(
      bus, kWatcher, "/StatusNotifierWatcher", kWatcher,
      "RegisterStatusNotifierItem",
      g_variant_new("(s)", g_dbus_connection_get_unique_name(bus)), nullptr,
      G_DBUS_CALL_FLAGS_NONE, -1, nullptr, nullptr, nullptr);
}

void TrayIcon::OnCall(GDBusConnection*,
                      const gchar*,
                      const gchar*,
                      const gchar*,
                      const gchar* method,
                      GVariant*,
                      GDBusMethodInvocation* invocation,
                      gpointer data) {
  g_dbus_method_invocation_return_value(invocation, nullptr);
  if (strcmp(method, "Scroll") != 0) static_cast<TrayIcon*>(data)->on_click_();
}

GVariant* TrayIcon::OnGet(GDBusConnection*,
                          const gchar*,
                          const gchar*,
                          const gchar*,
                          const gchar* property,
                          GError**,
                          gpointer) {
  if (strcmp(property, "Category") == 0) {
    return g_variant_new_string("Communications");
  }
  if (strcmp(property, "Id") == 0) {
    return g_variant_new_string("app.simul.client");
  }
  if (strcmp(property, "Title") == 0) return g_variant_new_string("Simul");
  if (strcmp(property, "Status") == 0) return g_variant_new_string("Active");
  if (strcmp(property, "WindowId") == 0) return g_variant_new_int32(0);
  if (strcmp(property, "IconPixmap") == 0) return Picture();
  if (strcmp(property, "ItemIsMenu") == 0) return g_variant_new_boolean(FALSE);
  return g_variant_new_string("");
}
