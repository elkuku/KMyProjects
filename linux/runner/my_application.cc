#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  // GApplication can activate an already-running instance. Reuse its window
  // instead of building a second Flutter view.
  GtkWidget* window;
  // Last known normal (not maximized) geometry, saved when the window closes.
  gint x, y, width, height;
  gboolean has_position;
  gboolean maximized;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static void my_application_window_destroyed(GtkWidget* widget,
                                            gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (self->window == widget) self->window = nullptr;
}

// ---- Window geometry: remembered between runs ----------------------------
// Stored in <XDG_DATA_HOME>/<APPLICATION_ID>/window.ini next to the app's
// settings. Size and the maximized state are always restored. Position and
// screen are only available on X11: Wayland does not let a client read or
// choose where its window is placed, so there the compositor decides.

static gchar* window_state_path() {
  return g_build_filename(g_get_user_data_dir(), APPLICATION_ID, "window.ini",
                          nullptr);
}

static gboolean is_x11(GtkWindow* window) {
#ifdef GDK_WINDOWING_X11
  return GDK_IS_X11_DISPLAY(gtk_widget_get_display(GTK_WIDGET(window)));
#else
  return FALSE;
#endif
}

static gboolean my_application_window_configured(GtkWidget* widget,
                                                 GdkEvent* event,
                                                 gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  GtkWindow* window = GTK_WINDOW(widget);
  GdkWindow* gdk_window = gtk_widget_get_window(widget);
  const GdkWindowState state =
      gdk_window != nullptr ? gdk_window_get_state(gdk_window)
                            : static_cast<GdkWindowState>(0);
  // Only a normal window's geometry is worth restoring; maximized, fullscreen
  // and tiled sizes are the screen's, not the user's.
  const gboolean normal =
      (state & (GDK_WINDOW_STATE_MAXIMIZED | GDK_WINDOW_STATE_FULLSCREEN |
                GDK_WINDOW_STATE_TILED)) == 0;
  if (!self->maximized && normal) {
    gtk_window_get_size(window, &self->width, &self->height);
    if (is_x11(window)) {
      gtk_window_get_position(window, &self->x, &self->y);
      self->has_position = TRUE;
    }
  }
  return FALSE;
}

static gboolean my_application_window_state_changed(GtkWidget* widget,
                                                    GdkEventWindowState* event,
                                                    gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  self->maximized =
      (event->new_window_state & GDK_WINDOW_STATE_MAXIMIZED) != 0;
  return FALSE;
}

static void save_window_state(MyApplication* self, GtkWindow* window) {
  if (self->width <= 0 || self->height <= 0) return;
  g_autoptr(GKeyFile) file = g_key_file_new();
  g_key_file_set_integer(file, "window", "width", self->width);
  g_key_file_set_integer(file, "window", "height", self->height);
  g_key_file_set_boolean(file, "window", "maximized", self->maximized);
  if (self->has_position) {
    g_key_file_set_integer(file, "window", "x", self->x);
    g_key_file_set_integer(file, "window", "y", self->y);
    // Remember the screen by its model, and the offset within it, so the window
    // returns to that screen even when the monitor layout changed.
    GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
    GdkMonitor* monitor = gdk_display_get_monitor_at_point(
        display, self->x + self->width / 2, self->y + self->height / 2);
    if (monitor != nullptr) {
      GdkRectangle area;
      gdk_monitor_get_geometry(monitor, &area);
      const gchar* model = gdk_monitor_get_model(monitor);
      if (model != nullptr) g_key_file_set_string(file, "window", "monitor", model);
      g_key_file_set_integer(file, "window", "monitor_x", self->x - area.x);
      g_key_file_set_integer(file, "window", "monitor_y", self->y - area.y);
    }
  }
  g_autofree gchar* path = window_state_path();
  g_autofree gchar* dir = g_path_get_dirname(path);
  g_mkdir_with_parents(dir, 0700);
  g_autoptr(GError) error = nullptr;
  if (!g_key_file_save_to_file(file, path, &error)) {
    g_warning("Could not save window state: %s", error->message);
  }
}

static gboolean my_application_window_closing(GtkWidget* widget, GdkEvent* event,
                                              gpointer user_data) {
  save_window_state(MY_APPLICATION(user_data), GTK_WINDOW(widget));
  return FALSE;
}

// Keeps (x, y) such that the window's top-left part is on [area].
static gboolean fits_on(const GdkRectangle* area, gint x, gint y) {
  return x >= area->x - 50 && y >= area->y - 50 &&
         x + 100 <= area->x + area->width && y + 50 <= area->y + area->height;
}

static void restore_window_state(MyApplication* self, GtkWindow* window) {
  self->width = 1200;
  self->height = 800;
  g_autoptr(GKeyFile) file = g_key_file_new();
  g_autofree gchar* path = window_state_path();
  if (!g_key_file_load_from_file(file, path, G_KEY_FILE_NONE, nullptr)) {
    gtk_window_set_default_size(window, self->width, self->height);
    return;
  }
  gint width = g_key_file_get_integer(file, "window", "width", nullptr);
  gint height = g_key_file_get_integer(file, "window", "height", nullptr);
  if (width > 0 && height > 0) {
    self->width = width;
    self->height = height;
  }
  gtk_window_set_default_size(window, self->width, self->height);

  if (is_x11(window) && g_key_file_has_key(file, "window", "x", nullptr)) {
    GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
    gint x = g_key_file_get_integer(file, "window", "x", nullptr);
    gint y = g_key_file_get_integer(file, "window", "y", nullptr);
    gboolean placed = FALSE;
    g_autofree gchar* model =
        g_key_file_get_string(file, "window", "monitor", nullptr);
    if (model != nullptr) {
      gint dx = g_key_file_get_integer(file, "window", "monitor_x", nullptr);
      gint dy = g_key_file_get_integer(file, "window", "monitor_y", nullptr);
      for (int i = 0; i < gdk_display_get_n_monitors(display) && !placed; i++) {
        GdkMonitor* monitor = gdk_display_get_monitor(display, i);
        if (g_strcmp0(gdk_monitor_get_model(monitor), model) != 0) continue;
        GdkRectangle area;
        gdk_monitor_get_workarea(monitor, &area);
        GdkRectangle geometry;
        gdk_monitor_get_geometry(monitor, &geometry);
        gint mx = geometry.x + dx, my = geometry.y + dy;
        if (fits_on(&area, mx, my)) {
          x = mx;
          y = my;
          placed = TRUE;
        }
      }
    }
    if (!placed) {
      // Saved screen is gone: use the absolute position if it is on any screen.
      for (int i = 0; i < gdk_display_get_n_monitors(display) && !placed; i++) {
        GdkRectangle area;
        gdk_monitor_get_workarea(gdk_display_get_monitor(display, i), &area);
        placed = fits_on(&area, x, y);
      }
    }
    if (placed) {
      gtk_window_move(window, x, y);
      self->x = x;
      self->y = y;
      self->has_position = TRUE;
    }
  }

  if (g_key_file_get_boolean(file, "window", "maximized", nullptr)) {
    gtk_window_maximize(window);
  }
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  if (self->window != nullptr) {
    // A second launch asks the running instance to activate; raise its window
    // instead of opening another one.
    gtk_window_present(GTK_WINDOW(self->window));
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "KMyProjects");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "KMyProjects");
  }

  // The main screen keeps the server status beside the site list, so don't let the
  // window shrink below the width both panes need (see _body in lib/main.dart).
  gtk_widget_set_size_request(GTK_WIDGET(window), 1100, 600);
  restore_window_state(self, window);
  self->window = GTK_WIDGET(window);
  g_signal_connect(window, "destroy",
                   G_CALLBACK(my_application_window_destroyed), self);
  g_signal_connect(window, "configure-event",
                   G_CALLBACK(my_application_window_configured), self);
  g_signal_connect(window, "window-state-event",
                   G_CALLBACK(my_application_window_state_changed), self);
  g_signal_connect(window, "delete-event",
                   G_CALLBACK(my_application_window_closing), self);
  gtk_widget_show(GTK_WIDGET(window));

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application, gchar*** arguments, int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
     g_warning("Failed to register: %s", error->message);
     *exit_status = 1;
     return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  //MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  //MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line = my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  // Unique by default: a second launch is routed to this instance before any
  // Flutter/Dart work starts, so no short-lived extra window is shown.
  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID,
                                     nullptr));
}
