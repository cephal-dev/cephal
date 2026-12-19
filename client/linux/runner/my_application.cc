#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  // Null until the first activation, and again once the window is destroyed.
  GtkWindow* window;
  // Tells Dart that `cephal --capture` was run (FR-9.9).
  FlMethodChannel* capture_channel;
  // Dart has asked for the captures; until then one waits in capture_pending.
  gboolean capture_listening;
  gboolean capture_pending;
  // The same for `cephal --voice-note`.
  gboolean voice_listening;
  gboolean voice_pending;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// The argument that asks for a new Inbox note, and the actions through which a
// second launch reaches the running instance.
static const char* const kCaptureArgument = "--capture";
static const char* const kCaptureAction = "capture";
// The argument and the action that start or stop a voice note: Dart shows its
// recorder, in a small window when the app's window is off screen.
static const char* const kVoiceArgument = "--voice-note";
static const char* const kVoiceAction = "voice-note";
static const char* const kPresentAction = "present";

// Brings the window forward for a second launch. [token] is the activation
// token that launch was given, empty when it had none.
static void present_window(MyApplication* self, const gchar* token) {
  if (self->window == nullptr) return;
  GtkWidget* widget = GTK_WIDGET(self->window);
  if (token != nullptr && token[0] != '\0') {
    gtk_window_set_startup_id(self->window, token);
  } else {
#ifdef GDK_WINDOWING_WAYLAND
    // Without a token (a GNOME custom shortcut gives none) Wayland refuses to
    // raise a window already there and only notifies that it is "ready". A
    // window mapped anew gets the focus.
    if (GDK_IS_WAYLAND_DISPLAY(gtk_widget_get_display(widget)) &&
        gtk_widget_get_visible(widget) &&
        !gtk_window_is_active(self->window)) {
      gtk_widget_hide(widget);
    }
#endif
  }
  gtk_window_present(self->window);
}

static void capture_activated(GSimpleAction* action, GVariant* parameter,
                              gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  present_window(self, g_variant_get_string(parameter, nullptr));
  if (self->capture_listening) {
    fl_method_channel_invoke_method(self->capture_channel, "capture", nullptr,
                                    nullptr, nullptr, nullptr);
  } else {
    self->capture_pending = TRUE;
  }
}

static void voice_activated(GSimpleAction* action, GVariant* parameter,
                            gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (self->voice_listening) {
    fl_method_channel_invoke_method(self->capture_channel, "voiceNote",
                                    nullptr, nullptr, nullptr, nullptr);
  } else {
    self->voice_pending = TRUE;
  }
}

static void present_activated(GSimpleAction* action, GVariant* parameter,
                              gpointer user_data) {
  present_window(MY_APPLICATION(user_data),
                 g_variant_get_string(parameter, nullptr));
}

// Asks [widget] and every widget inside it to be laid out again.
static void queue_resize_all(GtkWidget* widget, gpointer data) {
  gtk_widget_queue_resize(widget);
  if (GTK_IS_CONTAINER(widget)) {
    gtk_container_forall(GTK_CONTAINER(widget), queue_resize_all, nullptr);
  }
}

// Once the window is on screen again after being hidden (the tray), the
// Flutter view must be laid out again. On Wayland GTK destroys the window's
// surface when it is hidden and makes a new one when it is shown, after its
// children were mapped: Flutter's renderer, a widget inside the view, looks
// for the new surface only when it is mapped or allocated, finds none at map
// time, and stays black (#222). GTK allocates again only the widgets whose
// layout was asked for (the same size is not a change), so it is asked of
// every widget of the view, the renderer included: it then finds the surface
// and draws a frame.
static void window_mapped(GtkWidget* window, gpointer view) {
  queue_resize_all(GTK_WIDGET(view), nullptr);
}

// "listen" from Dart: captures are sent from now on; answers whether one is
// already waiting (`--capture` started the app, or came while it was starting).
// "listenVoice": the same for the voice notes.
// "present": brings the window forward and gives it the focus (the tray).
static void capture_method_call(FlMethodChannel* channel, FlMethodCall* call,
                                gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (g_strcmp0(fl_method_call_get_name(call), "listen") == 0) {
    g_autoptr(FlValue) pending = fl_value_new_bool(self->capture_pending);
    self->capture_listening = TRUE;
    self->capture_pending = FALSE;
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(pending));
  } else if (g_strcmp0(fl_method_call_get_name(call), "listenVoice") == 0) {
    g_autoptr(FlValue) pending = fl_value_new_bool(self->voice_pending);
    self->voice_listening = TRUE;
    self->voice_pending = FALSE;
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(pending));
  } else if (g_strcmp0(fl_method_call_get_name(call), "present") == 0) {
    present_window(self, nullptr);
    g_autoptr(FlValue) done = fl_value_new_bool(TRUE);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(done));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(call, response, nullptr);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  if (self->window != nullptr) {
    present_window(self, nullptr);
    return;
  }
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  g_object_add_weak_pointer(G_OBJECT(window),
                            reinterpret_cast<gpointer*>(&self->window));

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
    gtk_header_bar_set_title(header_bar, "Cephal");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "Cephal");
  }

  gtk_window_set_default_size(window, 1280, 720);
  gtk_widget_show(GTK_WIDGET(window));

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  g_signal_connect_after(window, "map", G_CALLBACK(window_mapped), view);

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->capture_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "cephal/capture", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->capture_channel, capture_method_call, self, nullptr);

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

  const gboolean capture =
      g_strv_contains(self->dart_entrypoint_arguments, kCaptureArgument);
  const gboolean voice =
      g_strv_contains(self->dart_entrypoint_arguments, kVoiceArgument);
  if (g_application_get_is_remote(application)) {
    // Cephal already runs (a single instance): hand the request over to it,
    // with the activation token this launch was given, and leave.
    const gchar* token = g_getenv("XDG_ACTIVATION_TOKEN");
    if (token == nullptr) token = g_getenv("DESKTOP_STARTUP_ID");
    g_action_group_activate_action(
        G_ACTION_GROUP(application),
        voice ? kVoiceAction : (capture ? kCaptureAction : kPresentAction),
        g_variant_new_string(token == nullptr ? "" : token));
    GDBusConnection* bus = g_application_get_dbus_connection(application);
    if (bus != nullptr) g_dbus_connection_flush_sync(bus, nullptr, nullptr);
  } else {
    self->capture_pending = capture;
    self->voice_pending = voice;
    g_application_activate(application);
  }
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);

  // Exported on D-Bus, for the instances launched while this one runs.
  const GActionEntry actions[] = {
      {kCaptureAction, capture_activated, "s", nullptr, nullptr, {0}},
      {kPresentAction, present_activated, "s", nullptr, nullptr, {0}},
      {kVoiceAction, voice_activated, "s", nullptr, nullptr, {0}},
  };
  g_action_map_add_action_entries(G_ACTION_MAP(application), actions,
                                  G_N_ELEMENTS(actions), application);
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
  g_clear_object(&self->capture_channel);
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

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID,
                                     "flags", G_APPLICATION_DEFAULT_FLAGS,
                                     nullptr));
}
