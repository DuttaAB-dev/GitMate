#include "my_application.h"

#include <glib.h>

int main(int argc, char** argv) {
  // file_selector_linux uses GtkFileChooserNative, which in GTK3 only routes
  // through the XDG Desktop Portal (org.freedesktop.portal.FileChooser) when
  // sandboxed or when GTK_USE_PORTAL=1. Opt in so unsandboxed builds get the
  // desktop's native picker (GNOME/KDE/etc.). GTK falls back to its built-in
  // dialog if no portal is available. Must be set before GTK initializes;
  // `overwrite = FALSE` keeps any user-provided value (e.g. GTK_USE_PORTAL=0).
  g_setenv("GTK_USE_PORTAL", "1", FALSE);

  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
