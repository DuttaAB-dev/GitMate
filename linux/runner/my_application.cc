#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <gio/gio.h>
#include <cctype>
#include <cstring>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* window;
  FlView* view;
  FlMethodChannel* window_controls_channel;
  FlMethodChannel* linux_decoration_channel;
  GtkWindow* settings_window;
  FlView* settings_view;
  FlMethodChannel* settings_controls_channel;
  FlMethodChannel* settings_linux_decoration_channel;
  gulong decoration_layout_handler_id;
  gulong icon_theme_handler_id;
  // Copy of the most recent button press on either Flutter view. GTK needs the
  // originating event (button, timestamp, Wayland serial) to start an
  // interactive move/resize or to show the window manager menu.
  GdkEvent* last_button_event;
  gboolean is_fullscreen;
  gboolean settings_is_fullscreen;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Strips a trailing Pango font size and common weight suffix (e.g. "Ubuntu 11" -> "Ubuntu").
static gchar* strip_pango_font_size(const gchar* raw) {
  if (raw == nullptr || raw[0] == '\0') {
    return g_strdup("");
  }
  gchar* copy = g_strdup(raw);
  g_strstrip(copy);

  // Remove trailing comma-separated or space-separated point size token.
  gsize len = strlen(copy);
  while (len > 0 && (std::isdigit(static_cast<unsigned char>(copy[len - 1])) ||
                     copy[len - 1] == '.')) {
    len--;
  }
  while (len > 0 && std::isspace(static_cast<unsigned char>(copy[len - 1]))) {
    len--;
  }
  copy[len] = '\0';

  // Strip trailing comma if present (e.g. "Ubuntu, 11").
  if (len > 0 && copy[len - 1] == ',') {
    copy[len - 1] = '\0';
    g_strstrip(copy);
  }
  return copy;
}

static gchar* read_fc_match_family(const gchar* pattern) {
  g_autofree gchar* cmd =
      g_strdup_printf("fc-match -f '%%{family}' %s", pattern);
  g_autofree gchar* out = nullptr;
  gint exit_status = 0;
  if (g_spawn_command_line_sync(cmd, &out, nullptr, &exit_status, nullptr) &&
      exit_status == 0 && out != nullptr) {
    g_strstrip(out);
    if (out[0] != '\0') {
      return g_strdup(out);
    }
  }
  return g_strdup("");
}

static gchar* read_system_ui_font() {
  g_autofree gchar* raw = nullptr;
  GtkSettings* settings = gtk_settings_get_default();
  if (settings != nullptr) {
    g_object_get(settings, "gtk-font-name", &raw, nullptr);
  }
  if (raw != nullptr && raw[0] != '\0') {
    gchar* parsed = strip_pango_font_size(raw);
    if (parsed[0] != '\0') {
      return parsed;
    }
    g_free(parsed);
  }

  GSettingsSchemaSource* source = g_settings_schema_source_get_default();
  if (source != nullptr) {
    GSettingsSchema* schema = g_settings_schema_source_lookup(
        source, "org.gnome.desktop.interface", TRUE);
    if (schema != nullptr) {
      if (g_settings_schema_has_key(schema, "font-name")) {
        GSettings* gs = g_settings_new("org.gnome.desktop.interface");
        g_autofree gchar* gs_font = g_settings_get_string(gs, "font-name");
        g_object_unref(gs);
        gchar* parsed = strip_pango_font_size(gs_font);
        if (parsed[0] != '\0') {
          g_settings_schema_unref(schema);
          return parsed;
        }
        g_free(parsed);
      }
      g_settings_schema_unref(schema);
    }
  }
  return read_fc_match_family("sans-serif");
}

static gchar* read_system_monospace_font() {
  GSettingsSchemaSource* source = g_settings_schema_source_get_default();
  if (source != nullptr) {
    GSettingsSchema* schema = g_settings_schema_source_lookup(
        source, "org.gnome.desktop.interface", TRUE);
    if (schema != nullptr) {
      if (g_settings_schema_has_key(schema, "monospace-font-name")) {
        GSettings* gs = g_settings_new("org.gnome.desktop.interface");
        g_autofree gchar* gs_font =
            g_settings_get_string(gs, "monospace-font-name");
        g_object_unref(gs);
        gchar* parsed = strip_pango_font_size(gs_font);
        if (parsed[0] != '\0') {
          g_settings_schema_unref(schema);
          return parsed;
        }
        g_free(parsed);
      }
      g_settings_schema_unref(schema);
    }
  }
  return read_fc_match_family("monospace");
}

static gchar* read_gtk_decoration_layout() {
  gchar* layout = nullptr;
  GtkSettings* settings = gtk_settings_get_default();
  if (settings != nullptr) {
    g_object_get(settings, "gtk-decoration-layout", &layout, nullptr);
  }
  if (layout != nullptr && layout[0] != '\0') {
    return layout;
  }
  g_clear_pointer(&layout, g_free);

  GSettingsSchemaSource* source = g_settings_schema_source_get_default();
  if (source != nullptr) {
    GSettingsSchema* schema = g_settings_schema_source_lookup(
        source, "org.gnome.desktop.wm.preferences", TRUE);
    if (schema != nullptr) {
      if (g_settings_schema_has_key(schema, "button-layout")) {
        GSettings* gsettings =
            g_settings_new("org.gnome.desktop.wm.preferences");
        layout = g_settings_get_string(gsettings, "button-layout");
        g_object_unref(gsettings);
      }
      g_settings_schema_unref(schema);
    }
  }
  return layout != nullptr ? layout : g_strdup(":minimize,maximize,close");
}

static GtkWindow* resolve_target_window(MyApplication* self,
                                        FlMethodChannel* channel) {
  if (channel != nullptr &&
      (channel == self->settings_controls_channel ||
       channel == self->settings_linux_decoration_channel) &&
      self->settings_window != nullptr) {
    return self->settings_window;
  }
  return self->window;
}

static FlValue* build_window_capabilities_value(MyApplication* self,
                                                GtkWindow* target_window) {
  const gchar* desktop_env = g_getenv("XDG_CURRENT_DESKTOP");
  g_autofree gchar* layout = read_gtk_decoration_layout();
  g_autofree gchar* ui_font = read_system_ui_font();
  g_autofree gchar* mono_font = read_system_monospace_font();

  gboolean is_maximized =
      target_window != nullptr && gtk_window_is_maximized(target_window);
  gboolean is_focused =
      target_window != nullptr && gtk_window_is_active(target_window);
  gboolean is_fs = (target_window == self->settings_window)
                       ? self->settings_is_fullscreen
                       : self->is_fullscreen;

  FlValue* map = fl_value_new_map();
  fl_value_set_string_take(map, "platform", fl_value_new_string("linux"));
  fl_value_set_string_take(
      map, "desktopEnvironment",
      fl_value_new_string(desktop_env != nullptr ? desktop_env : ""));
  fl_value_set_string_take(map, "decorationLayout",
                           fl_value_new_string(layout));
  fl_value_set_string_take(map, "isMaximized",
                           fl_value_new_bool(is_maximized));
  fl_value_set_string_take(map, "isFullScreen", fl_value_new_bool(is_fs));
  fl_value_set_string_take(map, "isFocused", fl_value_new_bool(is_focused));
  fl_value_set_string_take(map, "systemUiFont", fl_value_new_string(ui_font));
  fl_value_set_string_take(map, "systemMonospaceFont",
                           fl_value_new_string(mono_font));
  return map;
}

static void emit_window_state_changed(MyApplication* self,
                                      GtkWindow* target_window,
                                      FlMethodChannel* channel) {
  if (channel == nullptr || target_window == nullptr) {
    return;
  }
  g_autoptr(FlValue) args = build_window_capabilities_value(self, target_window);
  fl_method_channel_invoke_method(channel, "onWindowStateChanged", args,
                                  nullptr, nullptr, nullptr);
}

static void emit_decoration_layout_changed(MyApplication* self) {
  if (self->window_controls_channel != nullptr && self->window != nullptr) {
    g_autoptr(FlValue) args =
        build_window_capabilities_value(self, self->window);
    fl_method_channel_invoke_method(self->window_controls_channel,
                                    "onDecorationLayoutChanged", args, nullptr,
                                    nullptr, nullptr);
  }
  if (self->settings_controls_channel != nullptr &&
      self->settings_window != nullptr) {
    g_autoptr(FlValue) args =
        build_window_capabilities_value(self, self->settings_window);
    fl_method_channel_invoke_method(self->settings_controls_channel,
                                    "onDecorationLayoutChanged", args, nullptr,
                                    nullptr, nullptr);
  }
}

static void on_notify_is_maximized(GObject* object,
                                   GParamSpec* pspec,
                                   gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  GtkWindow* win = GTK_WINDOW(object);
  FlMethodChannel* ch = (win == self->settings_window)
                            ? self->settings_controls_channel
                            : self->window_controls_channel;
  emit_window_state_changed(self, win, ch);
}

static void on_notify_is_active(GObject* object,
                                GParamSpec* pspec,
                                gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  GtkWindow* win = GTK_WINDOW(object);
  FlMethodChannel* ch = (win == self->settings_window)
                            ? self->settings_controls_channel
                            : self->window_controls_channel;
  emit_window_state_changed(self, win, ch);
}

static gboolean on_window_state_event(GtkWidget* widget,
                                      GdkEventWindowState* event,
                                      gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  GtkWindow* win = GTK_WINDOW(widget);
  gboolean fullscreen_now =
      (event->new_window_state & GDK_WINDOW_STATE_FULLSCREEN) != 0;
  if (win == self->settings_window) {
    if (fullscreen_now != self->settings_is_fullscreen) {
      self->settings_is_fullscreen = fullscreen_now;
      emit_window_state_changed(self, win, self->settings_controls_channel);
    }
  } else if (fullscreen_now != self->is_fullscreen) {
    self->is_fullscreen = fullscreen_now;
    emit_window_state_changed(self, win, self->window_controls_channel);
  }
  return FALSE;
}

static void on_notify_decoration_layout(GObject* object,
                                        GParamSpec* pspec,
                                        gpointer user_data) {
  emit_decoration_layout_changed(MY_APPLICATION(user_data));
}

// Emission hook for "button-press-event" on every widget: records the press
// even when Flutter's own input widget handles it and stops propagation.
static gboolean button_press_emission_hook(GSignalInvocationHint* hint,
                                           guint n_param_values,
                                           const GValue* param_values,
                                           gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (n_param_values < 2) {
    return TRUE;
  }
  GdkEvent* event = static_cast<GdkEvent*>(g_value_get_boxed(&param_values[1]));
  if (event == nullptr || event->type != GDK_BUTTON_PRESS ||
      event == self->last_button_event) {
    return TRUE;
  }
  if (self->last_button_event != nullptr &&
      self->last_button_event->button.time == event->button.time &&
      self->last_button_event->any.window == event->any.window) {
    return TRUE;  // Same press propagating to a parent widget.
  }
  g_clear_pointer(&self->last_button_event, gdk_event_free);
  self->last_button_event = gdk_event_copy(event);
  return TRUE;  // Keep the hook installed.
}

// Returns the last button press if it happened inside [target_window].
static GdkEventButton* last_button_for(MyApplication* self,
                                       GtkWindow* target_window) {
  GdkEvent* event = self->last_button_event;
  if (event == nullptr || target_window == nullptr) {
    return nullptr;
  }
  GdkWindow* toplevel = gtk_widget_get_window(GTK_WIDGET(target_window));
  if (toplevel == nullptr || event->any.window == nullptr ||
      gdk_window_is_destroyed(event->any.window) ||
      gdk_window_get_toplevel(event->any.window) != toplevel) {
    return nullptr;
  }
  return &event->button;
}

// Once the window manager takes over a move/resize grab, the matching button
// release never reaches Flutter, which would leave its pointer "down" (the
// next click on the title bar then gets ignored). Deliver a synthetic release
// to the widget that received the press.
static void emit_synthetic_release(GdkEventButton* press) {
  GtkWidget* target = gtk_get_event_widget(reinterpret_cast<GdkEvent*>(press));
  if (target == nullptr) {
    return;
  }
  GdkEvent* release = gdk_event_copy(reinterpret_cast<GdkEvent*>(press));
  release->type = GDK_BUTTON_RELEASE;
  gboolean handled = FALSE;
  g_signal_emit_by_name(target, "button-release-event", release, &handled);
  gdk_event_free(release);
}

static void on_settings_window_destroy(GtkWidget* widget, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  g_clear_object(&self->settings_linux_decoration_channel);
  g_clear_object(&self->settings_controls_channel);
  self->settings_view = nullptr;
  self->settings_window = nullptr;
  self->settings_is_fullscreen = FALSE;
  // The stored press may reference this window's surfaces; drop it.
  g_clear_pointer(&self->last_button_event, gdk_event_free);
}

// FlView turns a toplevel "delete-event" into a Flutter app-exit request, and
// the engine answers by quitting the whole GApplication (every window). The
// Settings window is secondary, so only hide it here. (Destroying it is not an
// option either: tearing down a secondary engine's implicit FlView fails in
// the embedder — "The implicit view cannot be removed" — and ends in a fatal
// GLX BadAccess.) Hiding keeps its engine warm, so reopening is instant.
// This handler is connected before the FlView is added, so it runs first and
// stops the emission.
static gboolean on_settings_window_delete(GtkWidget* widget,
                                          GdkEvent* event,
                                          gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  gtk_widget_hide(widget);
  if (self->window != nullptr) {
    gtk_window_present(self->window);
  }
  return TRUE;
}

static void settings_first_frame_cb(MyApplication* self, FlView* view) {
  if (self->settings_window != nullptr) {
    gtk_window_present(self->settings_window);
  }
}

// Renders a symbolic icon from the current GTK icon theme to PNG bytes.
static FlValue* load_symbolic_icon_png(const gchar* icon_name,
                                       gint size,
                                       gint scale) {
  GtkIconTheme* theme = gtk_icon_theme_get_default();
  if (theme == nullptr) {
    return nullptr;
  }
  g_autoptr(GtkIconInfo) info = gtk_icon_theme_lookup_icon_for_scale(
      theme, icon_name, size, scale,
      static_cast<GtkIconLookupFlags>(GTK_ICON_LOOKUP_FORCE_SYMBOLIC |
                                      GTK_ICON_LOOKUP_FORCE_SIZE));
  if (info == nullptr) {
    return nullptr;
  }
  GdkRGBA black = {0.0, 0.0, 0.0, 1.0};
  g_autoptr(GError) error = nullptr;
  g_autoptr(GdkPixbuf) pixbuf = gtk_icon_info_load_symbolic(
      info, &black, nullptr, nullptr, nullptr, nullptr, &error);
  if (pixbuf == nullptr) {
    return nullptr;
  }
  g_autofree gchar* buffer = nullptr;
  gsize buffer_size = 0;
  if (!gdk_pixbuf_save_to_buffer(pixbuf, &buffer, &buffer_size, "png", nullptr,
                                 nullptr)) {
    return nullptr;
  }
  return fl_value_new_uint8_list(reinterpret_cast<const uint8_t*>(buffer),
                                 buffer_size);
}

static FlValue* build_window_button_icons(gint size, gint scale) {
  static const gchar* const kIconNames[] = {
      "window-close-symbolic",
      "window-minimize-symbolic",
      "window-maximize-symbolic",
      "window-restore-symbolic",
  };
  FlValue* map = fl_value_new_map();
  for (const gchar* name : kIconNames) {
    FlValue* png = load_symbolic_icon_png(name, size, scale);
    if (png != nullptr) {
      fl_value_set_string_take(map, name, png);
    }
  }
  return map;
}

static void on_icon_theme_changed(GtkIconTheme* theme, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  FlMethodChannel* channels[] = {self->window_controls_channel,
                                 self->settings_controls_channel};
  for (FlMethodChannel* channel : channels) {
    if (channel != nullptr) {
      fl_method_channel_invoke_method(channel, "onIconThemeChanged", nullptr,
                                      nullptr, nullptr, nullptr);
    }
  }
}

static GdkWindowEdge parse_resize_edge(const gchar* edge_str, gboolean* valid) {
  *valid = TRUE;
  if (g_strcmp0(edge_str, "top") == 0) return GDK_WINDOW_EDGE_NORTH;
  if (g_strcmp0(edge_str, "bottom") == 0) return GDK_WINDOW_EDGE_SOUTH;
  if (g_strcmp0(edge_str, "left") == 0) return GDK_WINDOW_EDGE_WEST;
  if (g_strcmp0(edge_str, "right") == 0) return GDK_WINDOW_EDGE_EAST;
  if (g_strcmp0(edge_str, "topLeft") == 0) return GDK_WINDOW_EDGE_NORTH_WEST;
  if (g_strcmp0(edge_str, "topRight") == 0) return GDK_WINDOW_EDGE_NORTH_EAST;
  if (g_strcmp0(edge_str, "bottomLeft") == 0) return GDK_WINDOW_EDGE_SOUTH_WEST;
  if (g_strcmp0(edge_str, "bottomRight") == 0) {
    return GDK_WINDOW_EDGE_SOUTH_EAST;
  }
  *valid = FALSE;
  return GDK_WINDOW_EDGE_SOUTH_EAST;
}

static void apply_frameless_rgba(GtkWindow* window) {
  gtk_window_set_decorated(window, FALSE);
  GdkScreen* screen = gtk_widget_get_screen(GTK_WIDGET(window));
  if (screen != nullptr) {
    GdkVisual* visual = gdk_screen_get_rgba_visual(screen);
    if (visual != nullptr && gdk_screen_is_composited(screen)) {
      gtk_widget_set_visual(GTK_WIDGET(window), visual);
    }
  }
  gtk_widget_set_app_paintable(GTK_WIDGET(window), TRUE);
}

static void apply_min_window_size(GtkWindow* window, gint min_w, gint min_h) {
  GdkGeometry hints;
  std::memset(&hints, 0, sizeof(hints));
  hints.min_width = min_w;
  hints.min_height = min_h;
  gtk_window_set_geometry_hints(window, nullptr, &hints, GDK_HINT_MIN_SIZE);
}

static void window_controls_method_call_cb(FlMethodChannel* channel,
                                           FlMethodCall* method_call,
                                           gpointer user_data);

static void open_or_focus_settings_window(MyApplication* self) {
  if (self->settings_window != nullptr) {
    if (!gtk_widget_get_visible(GTK_WIDGET(self->settings_window)) &&
        self->settings_controls_channel != nullptr) {
      // Reopened after being hidden: let it reload persisted preferences.
      fl_method_channel_invoke_method(self->settings_controls_channel,
                                      "onSettingsWindowShown", nullptr,
                                      nullptr, nullptr, nullptr);
    }
    gtk_window_present(self->settings_window);
    return;
  }

  GtkWindow* win = GTK_WINDOW(
      gtk_application_window_new(GTK_APPLICATION(self)));
  self->settings_window = win;
  self->settings_is_fullscreen = FALSE;

  gtk_window_set_default_size(win, 1000, 620);  // 8 settings tabs need ~1000px
  apply_min_window_size(win, 760, 520);
  apply_frameless_rgba(win);
  gtk_window_set_title(win, "Settings — Smart Git Client");
  if (self->window != nullptr) {
    gtk_window_set_transient_for(win, self->window);
    gtk_window_set_position(win, GTK_WIN_POS_CENTER_ON_PARENT);
  }
  gtk_window_set_type_hint(win, GDK_WINDOW_TYPE_HINT_DIALOG);
  // Must be connected before the FlView is added (see handler comment).
  g_signal_connect(win, "delete-event", G_CALLBACK(on_settings_window_delete),
                   self);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  const gchar* settings_args[] = {"--window=settings", nullptr};
  fl_dart_project_set_dart_entrypoint_arguments(
      project, const_cast<char**>(settings_args));

  FlView* view = fl_view_new(project);
  self->settings_view = view;
  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, "#00000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(win), GTK_WIDGET(view));

  g_signal_connect(win, "notify::is-maximized",
                   G_CALLBACK(on_notify_is_maximized), self);
  g_signal_connect(win, "notify::is-active",
                   G_CALLBACK(on_notify_is_active), self);
  g_signal_connect(win, "window-state-event",
                   G_CALLBACK(on_window_state_event), self);
  g_signal_connect(win, "destroy",
                   G_CALLBACK(on_settings_window_destroy), self);
  // Map the window once Flutter has rendered, avoiding a blank first frame.
  g_signal_connect_swapped(view, "first-frame",
                           G_CALLBACK(settings_first_frame_cb), self);

  gtk_widget_realize(GTK_WIDGET(view));
  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  FlEngine* engine = fl_view_get_engine(view);
  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(engine);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->settings_controls_channel = fl_method_channel_new(
      messenger, "smart_git_client/window_controls", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->settings_controls_channel, window_controls_method_call_cb, self,
      nullptr);
  self->settings_linux_decoration_channel = fl_method_channel_new(
      messenger, "smart_git_client/linux_decoration", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->settings_linux_decoration_channel, window_controls_method_call_cb,
      self, nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

static void window_controls_method_call_cb(FlMethodChannel* channel,
                                           FlMethodCall* method_call,
                                           gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  GtkWindow* target_window = resolve_target_window(self, channel);
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);
  g_autoptr(FlMethodResponse) response = nullptr;

  if (g_strcmp0(method, "getWindowCapabilities") == 0 ||
      g_strcmp0(method, "getDecorationLayout") == 0) {
    g_autoptr(FlValue) result =
        build_window_capabilities_value(self, target_window);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (g_strcmp0(method, "startDrag") == 0) {
    GdkEventButton* press = last_button_for(self, target_window);
    if (press != nullptr) {
      gtk_window_begin_move_drag(target_window, static_cast<gint>(press->button),
                                 static_cast<gint>(press->x_root),
                                 static_cast<gint>(press->y_root), press->time);
      emit_synthetic_release(press);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "startResize") == 0) {
    GdkEventButton* press = last_button_for(self, target_window);
    if (press != nullptr && args != nullptr &&
        fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* edge_val = fl_value_lookup_string(args, "edge");
      if (edge_val != nullptr &&
          fl_value_get_type(edge_val) == FL_VALUE_TYPE_STRING) {
        gboolean valid = FALSE;
        GdkWindowEdge edge =
            parse_resize_edge(fl_value_get_string(edge_val), &valid);
        if (valid) {
          gtk_window_begin_resize_drag(
              target_window, edge, static_cast<gint>(press->button),
              static_cast<gint>(press->x_root),
              static_cast<gint>(press->y_root), press->time);
          emit_synthetic_release(press);
        }
      }
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "showWindowMenu") == 0) {
    GdkEventButton* press = last_button_for(self, target_window);
    gboolean shown = FALSE;
    if (press != nullptr) {
      GdkWindow* gdk_window = gtk_widget_get_window(GTK_WIDGET(target_window));
      if (gdk_window != nullptr) {
        shown = gdk_window_show_window_menu(
            gdk_window, reinterpret_cast<GdkEvent*>(press));
      }
    }
    g_autoptr(FlValue) result = fl_value_new_bool(shown);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (g_strcmp0(method, "getWindowButtonIcons") == 0) {
    gint size = 16;
    gint scale = 1;
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* size_val = fl_value_lookup_string(args, "size");
      if (size_val != nullptr &&
          fl_value_get_type(size_val) == FL_VALUE_TYPE_INT) {
        size = CLAMP(static_cast<gint>(fl_value_get_int(size_val)), 8, 64);
      }
      FlValue* scale_val = fl_value_lookup_string(args, "scale");
      if (scale_val != nullptr &&
          fl_value_get_type(scale_val) == FL_VALUE_TYPE_INT) {
        scale = CLAMP(static_cast<gint>(fl_value_get_int(scale_val)), 1, 4);
      }
    }
    g_autoptr(FlValue) result = build_window_button_icons(size, scale);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (g_strcmp0(method, "minimize") == 0) {
    if (target_window != nullptr) {
      gtk_window_iconify(target_window);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "toggleMaximize") == 0) {
    if (target_window != nullptr) {
      if (gtk_window_is_maximized(target_window)) {
        gtk_window_unmaximize(target_window);
      } else {
        gtk_window_maximize(target_window);
      }
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "close") == 0) {
    if (target_window != nullptr) {
      gtk_window_close(target_window);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "setWindowBrightness") == 0) {
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* is_dark_val = fl_value_lookup_string(args, "isDark");
      if (is_dark_val != nullptr &&
          fl_value_get_type(is_dark_val) == FL_VALUE_TYPE_BOOL) {
        GtkSettings* settings = gtk_settings_get_default();
        if (settings != nullptr) {
          g_object_set(settings, "gtk-application-prefer-dark-theme",
                       fl_value_get_bool(is_dark_val), nullptr);
        }
      }
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "setNativeTrafficLightsVisible") == 0) {
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "openSettingsWindow") == 0) {
    open_or_focus_settings_window(self);
    g_autoptr(FlValue) result = fl_value_new_bool(TRUE);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (g_strcmp0(method, "notifySettingsChanged") == 0) {
    if (self->window_controls_channel != nullptr) {
      fl_method_channel_invoke_method(self->window_controls_channel,
                                      "onSettingsChanged", nullptr, nullptr,
                                      nullptr, nullptr);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  fl_method_call_respond(method_call, response, nullptr);
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  gtk_window_set_default_size(window, 1360, 820);
  apply_min_window_size(window, 960, 620);
  gtk_window_set_position(window, GTK_WIN_POS_CENTER);

  guint press_signal = g_signal_lookup("button-press-event", GTK_TYPE_WIDGET);
  g_signal_add_emission_hook(press_signal, 0, button_press_emission_hook,
                             self, nullptr);

  // Configure frameless RGBA window before FlView realization so
  // window_manager / VirtualWindowFrame renders rounded corners without a
  // GTK titlebar artifact or opaque corner boxes.
  apply_frameless_rgba(window);
  gtk_window_set_title(window, "Smart Git Client");

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  self->view = view;
  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, "#00000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  g_signal_connect(window, "notify::is-maximized",
                   G_CALLBACK(on_notify_is_maximized), self);
  g_signal_connect(window, "notify::is-active",
                   G_CALLBACK(on_notify_is_active), self);
  g_signal_connect(window, "window-state-event",
                   G_CALLBACK(on_window_state_event), self);

  GtkSettings* settings = gtk_settings_get_default();
  if (settings != nullptr) {
    self->decoration_layout_handler_id = g_signal_connect(
        settings, "notify::gtk-decoration-layout",
        G_CALLBACK(on_notify_decoration_layout), self);
  }
  GtkIconTheme* icon_theme = gtk_icon_theme_get_default();
  if (icon_theme != nullptr) {
    self->icon_theme_handler_id = g_signal_connect(
        icon_theme, "changed", G_CALLBACK(on_icon_theme_changed), self);
  }

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  FlEngine* engine = fl_view_get_engine(view);
  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(engine);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->window_controls_channel = fl_method_channel_new(
      messenger, "smart_git_client/window_controls", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->window_controls_channel, window_controls_method_call_cb, self,
      nullptr);
  self->linux_decoration_channel = fl_method_channel_new(
      messenger, "smart_git_client/linux_decoration", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->linux_decoration_channel, window_controls_method_call_cb, self,
      nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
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
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  if (self->decoration_layout_handler_id != 0) {
    GtkSettings* settings = gtk_settings_get_default();
    if (settings != nullptr) {
      g_signal_handler_disconnect(settings, self->decoration_layout_handler_id);
    }
    self->decoration_layout_handler_id = 0;
  }
  if (self->icon_theme_handler_id != 0) {
    GtkIconTheme* icon_theme = gtk_icon_theme_get_default();
    if (icon_theme != nullptr) {
      g_signal_handler_disconnect(icon_theme, self->icon_theme_handler_id);
    }
    self->icon_theme_handler_id = 0;
  }
  g_clear_pointer(&self->last_button_event, gdk_event_free);
  g_clear_object(&self->settings_linux_decoration_channel);
  g_clear_object(&self->settings_controls_channel);
  g_clear_object(&self->linux_decoration_channel);
  g_clear_object(&self->window_controls_channel);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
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
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
