#ifndef RUNNER_WINDOW_DOCK_H_
#define RUNNER_WINDOW_DOCK_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

// Heftet das Fenster an den linken oder rechten Bildschirmrand. Das geht nur
// unter X11: Unter Wayland erfährt kein Programm, wo sein Fenster steht, und
// darf es auch nicht verschieben.
class WindowDock {
 public:
  WindowDock(GtkWindow* window, FlBinaryMessenger* messenger);
  ~WindowDock();
  WindowDock(const WindowDock&) = delete;
  WindowDock& operator=(const WindowDock&) = delete;

 private:
  struct Wish {
    bool right = false;
    bool reserve = false;
    int list = 0;
    int total = 0;
  };

  static void OnCall(FlMethodChannel* channel,
                     FlMethodCall* call,
                     gpointer self);
  static void OnMonitors(GdkScreen* screen, gpointer self);
  static gboolean OnMapped(GtkWidget* window, GdkEvent* event, gpointer self);
  static gboolean OnFocus(GtkWidget* window, GdkEvent* event, gpointer self);
  static gboolean OnConfigure(GtkWidget* window,
                              GdkEvent* event,
                              gpointer self);
  static gboolean OnPress(GSignalInvocationHint* hint,
                          guint count,
                          const GValue* values,
                          gpointer self);
  static gboolean OnSettled(gpointer self);
  static gboolean OnResizeTick(gpointer self);
  static gboolean OnMonitorsSettled(gpointer self);

  bool CanReserve() const;
  void Dock(const Wish& wish);
  void Undock();
  void Resize();
  // Wechselt zwischen gewöhnlichem Fenster und Leiste. Fensterverwalter lesen
  // die Art nur, wenn ein Fenster erscheint.
  void SetType(GdkWindowTypeHint type);
  // Merkt sich, was fremde Leisten vom Bildschirm belegen.
  void Measure();
  void Place();
  void SetStrut(int pixels);
  void UpdateLayer();
  // Holt die Tastatur. Leisten bekommen sie nicht von selbst.
  void TakeFocus();
  // `edge` ist „left“, „right“ oder null für weg vom Rand.
  void TellMoved(const char* edge, int width);

  GtkWindow* window_;
  FlMethodChannel* channel_;
  gulong handlers_[4] = {};
  gulong monitors_handler_ = 0;
  gulong press_hook_ = 0;
  guint settle_timer_ = 0;
  guint resize_timer_ = 0;
  guint monitors_timer_ = 0;

  bool docked_ = false;
  bool strut_set_ = false;
  Wish wish_;
  GdkWindowTypeHint type_ = GDK_WINDOW_TYPE_HINT_NORMAL;
  // Bildschirm, an dem Simul hängt, und der Platz darauf ohne Simul.
  GdkRectangle monitor_ = {};
  GdkRectangle free_ = {};
  // Größe und Ort vor dem Anheften.
  GdkRectangle before_ = {};
  bool was_maximized_ = false;
  // Wo das Fenster zuletzt stand, und bis wann Bewegungen von Simul selbst
  // stammen können.
  int last_x_ = 0;
  gint64 quiet_until_ = 0;
};

#endif  // RUNNER_WINDOW_DOCK_H_
