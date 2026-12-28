#include "my_application.h"

#include <dlfcn.h>
#include <glib.h>

#include <cstdlib>

using GLFunction = void (*)(void);

// Flutter looks up OpenGL functions through libepoxy, which ends the process
// when it can't tell that one is supported. It also can't tell when no OpenGL
// context is current, which Flutter doesn't check for: activating the window's
// context fails when, for example, graphics memory is full. Ask the driver for
// the function instead. Without a context the call then does nothing, and the
// next frame tries again.
static GLFunction find_gl_function(const char* name) {
  static auto get_proc_address = reinterpret_cast<GLFunction (*)(const char*)>(
      dlsym(dlopen("libEGL.so.1", RTLD_LAZY), "eglGetProcAddress"));
  GLFunction function =
      get_proc_address != nullptr ? get_proc_address(name) : nullptr;
  if (function == nullptr) {
    g_printerr("OpenGL function %s is not available.\n", name);
    abort();
  }
  g_warning("Looked up %s without an OpenGL context. Is graphics memory full?",
            name);
  return function;
}

static void keep_running_without_gl_context() {
  // libepoxy is loaded by Flutter; the runner doesn't link to it itself.
  using SetHandler = void* (*)(GLFunction (*)(const char*));
  auto set_handler = reinterpret_cast<SetHandler>(
      dlsym(RTLD_DEFAULT, "epoxy_set_resolver_failure_handler"));
  if (set_handler != nullptr) {
    set_handler(find_gl_function);
  }
}

int main(int argc, char** argv) {
  // file_selector_linux uses GtkFileChooserNative, which in GTK3 only routes
  // through the XDG Desktop Portal (org.freedesktop.portal.FileChooser) when
  // sandboxed or when GTK_USE_PORTAL=1. Opt in so unsandboxed builds get the
  // desktop's native picker (GNOME/KDE/etc.). GTK falls back to its built-in
  // dialog if no portal is available. Must be set before GTK initializes;
  // `overwrite = FALSE` keeps any user-provided value (e.g. GTK_USE_PORTAL=0).
  g_setenv("GTK_USE_PORTAL", "1", FALSE);

  keep_running_without_gl_context();

  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
