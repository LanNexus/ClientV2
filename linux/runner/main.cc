#include "my_application.h"

int main(int argc, char** argv) {
  const gchar* activation_token = g_getenv("XDG_ACTIVATION_TOKEN");
  if (activation_token == nullptr || *activation_token == '\0') {
    activation_token = g_getenv("DESKTOP_STARTUP_ID");
  }
  if (activation_token != nullptr && *activation_token != '\0') {
    g_setenv("LAN_NEXUS_ACTIVATION_TOKEN", activation_token, TRUE);
  }
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
