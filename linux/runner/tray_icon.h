#ifndef RUNNER_TRAY_ICON_H_
#define RUNNER_TRAY_ICON_H_

#include <gio/gio.h>

#include <functional>
#include <string>

// Symbol in der Leiste nach der Vorgabe „StatusNotifierItem“. KDE, Cinnamon,
// Xfce und Ubuntu zeigen es an, reines GNOME nicht; dort bleibt es unsichtbar.
class TrayIcon {
 public:
  explicit TrayIcon(std::function<void()> on_click);
  ~TrayIcon();
  TrayIcon(const TrayIcon&) = delete;
  TrayIcon& operator=(const TrayIcon&) = delete;

 private:
  static void OnBus(GObject* source, GAsyncResult* result, gpointer self);
  static void OnWatcher(GDBusConnection* bus,
                        const gchar* name,
                        const gchar* owner,
                        gpointer self);
  static void OnCall(GDBusConnection* bus,
                     const gchar* sender,
                     const gchar* path,
                     const gchar* interface,
                     const gchar* method,
                     GVariant* parameters,
                     GDBusMethodInvocation* invocation,
                     gpointer self);
  static GVariant* OnGet(GDBusConnection* bus,
                         const gchar* sender,
                         const gchar* path,
                         const gchar* interface,
                         const gchar* property,
                         GError** error,
                         gpointer self);
  void Start(GDBusConnection* bus);

  std::function<void()> on_click_;
  GCancellable* cancel_;
  GDBusConnection* bus_ = nullptr;
  GDBusNodeInfo* info_ = nullptr;
  guint object_ = 0;
  guint watch_ = 0;
};

#endif  // RUNNER_TRAY_ICON_H_
