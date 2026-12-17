/* gobo-wayland-bar (GoboRefined 0.14.01): lightweight Gobo11-styled bottom taskbar
 * for the optional Wayland Preview session (labwc + gtk-layer-shell + GTK 3). */
#include <gtk/gtk.h>
#include <gtk-layer-shell.h>
#include <stdlib.h>
#include <time.h>

static void spawn_sh(const char *cmd) {
   char *argv[] = { "/bin/sh", "-c", (char *)cmd, NULL };
   g_spawn_async(NULL, argv, NULL, G_SPAWN_SEARCH_PATH, NULL, NULL, NULL, NULL);
}

static void on_launch(GtkButton *btn, gpointer data) {
   (void)btn;
   spawn_sh((const char *)data);
}

static gboolean update_clock(gpointer data) {
   GtkLabel *lbl = GTK_LABEL(data);
   time_t now = time(NULL);
   struct tm *tm = localtime(&now);
   char buf[64];
   if (tm) {
      strftime(buf, sizeof(buf), "%H:%M\n%d.%m.%Y", tm);
      gtk_label_set_text(lbl, buf);
   }
   return G_SOURCE_CONTINUE;
}

static GtkWidget *make_app_btn(const char *icon_name, const char *tip, const char *cmd) {
   GtkWidget *btn = gtk_button_new();
   GtkWidget *img = gtk_image_new_from_icon_name(icon_name, GTK_ICON_SIZE_LARGE_TOOLBAR);
   gtk_button_set_image(GTK_BUTTON(btn), img);
   gtk_button_set_relief(GTK_BUTTON(btn), GTK_RELIEF_NONE);
   gtk_widget_set_tooltip_text(btn, tip);
   gtk_style_context_add_class(gtk_widget_get_style_context(btn), "bar-btn");
   g_signal_connect(btn, "clicked", G_CALLBACK(on_launch), (gpointer)cmd);
   return btn;
}

int main(int argc, char **argv) {
   gtk_init(&argc, &argv);

   GtkCssProvider *css = gtk_css_provider_new();
   gtk_css_provider_load_from_data(css,
      "window { background-color: rgba(24, 28, 36, 0.92); color: #eef2f7; border-top: 1px solid rgba(255,255,255,0.10); }"
      ".bar-btn { padding: 4px 10px; border-radius: 6px; color: #eef2f7; background: transparent; border: none; }"
      ".bar-btn:hover { background-color: rgba(255, 255, 255, 0.14); }"
      ".exit-btn { padding: 4px 12px; border-radius: 6px; color: #eef2f7; background: rgba(255,255,255,0.08); border: 1px solid rgba(255,255,255,0.15); font-size: 12px; }"
      ".exit-btn:hover { background-color: rgba(220, 60, 60, 0.75); }"
      ".badge { color: #8ab4f8; font-size: 11px; font-weight: bold; padding: 0 10px; }"
      ".clock { color: #eef2f7; font-size: 11px; padding: 0 12px; }",
      -1, NULL);
   gtk_style_context_add_provider_for_screen(gdk_screen_get_default(),
      GTK_STYLE_PROVIDER(css), GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);

   GtkWidget *win = gtk_window_new(GTK_WINDOW_TOPLEVEL);
   gtk_layer_init_for_window(GTK_WINDOW(win));
   gtk_layer_set_layer(GTK_WINDOW(win), GTK_LAYER_SHELL_LAYER_TOP);
   gtk_layer_set_anchor(GTK_WINDOW(win), GTK_LAYER_SHELL_EDGE_BOTTOM, TRUE);
   gtk_layer_set_anchor(GTK_WINDOW(win), GTK_LAYER_SHELL_EDGE_LEFT, TRUE);
   gtk_layer_set_anchor(GTK_WINDOW(win), GTK_LAYER_SHELL_EDGE_RIGHT, TRUE);
   gtk_layer_auto_exclusive_zone_enable(GTK_WINDOW(win));
   gtk_widget_set_size_request(win, -1, 44);

   GtkWidget *root = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 6);
   gtk_container_add(GTK_CONTAINER(win), root);

   /* Left: Preview badge */
   GtkWidget *badge = gtk_label_new("Wayland Preview (F8)");
   gtk_style_context_add_class(gtk_widget_get_style_context(badge), "badge");
   gtk_box_pack_start(GTK_BOX(root), badge, FALSE, FALSE, 4);

   /* Center: native Wayland apps */
   GtkWidget *center = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 4);
   gtk_box_set_center_widget(GTK_BOX(root), center);

   const char *chrome_cmd =
      "CHROME=$(command -v google-chrome || command -v google-chrome-stable); "
      "[ -n \"$CHROME\" ] && exec \"$CHROME\" --ozone-platform=wayland --enable-features=TouchpadOverscrollHistoryNavigation --user-data-dir=\"$HOME/.config/google-chrome-wayland\"";
   const char *ff_cmd = "MOZ_ENABLE_WAYLAND=1 exec firefox";
   const char *files_cmd = "exec pcmanfm";
   const char *notes_cmd = "exec l3afpad";
   const char *settings_cmd = "exec /System/Index/bin/gobo-settings";

   gtk_box_pack_start(GTK_BOX(center), make_app_btn("google-chrome", "Google Chrome (Wayland)", chrome_cmd), FALSE, FALSE, 0);
   gtk_box_pack_start(GTK_BOX(center), make_app_btn("firefox", "Firefox (Wayland)", ff_cmd), FALSE, FALSE, 0);
   gtk_box_pack_start(GTK_BOX(center), make_app_btn("system-file-manager", "Files (PCManFM)", files_cmd), FALSE, FALSE, 0);
   gtk_box_pack_start(GTK_BOX(center), make_app_btn("accessories-text-editor", "Text Editor (L3afpad)", notes_cmd), FALSE, FALSE, 0);
   gtk_box_pack_start(GTK_BOX(center), make_app_btn("preferences-system", "Settings", settings_cmd), FALSE, FALSE, 0);

   /* Right: Clock + Exit back to X11 (F7) */
   GtkWidget *clock_lbl = gtk_label_new("");
   gtk_label_set_justify(GTK_LABEL(clock_lbl), GTK_JUSTIFY_RIGHT);
   gtk_style_context_add_class(gtk_widget_get_style_context(clock_lbl), "clock");
   update_clock(clock_lbl);
   g_timeout_add_seconds(10, update_clock, clock_lbl);

   GtkWidget *exit_btn = gtk_button_new_with_label("Exit to X11");
   gtk_style_context_add_class(gtk_widget_get_style_context(exit_btn), "exit-btn");
   g_signal_connect(exit_btn, "clicked", G_CALLBACK(on_launch), (gpointer)"labwc --exit");

   gtk_box_pack_end(GTK_BOX(root), clock_lbl, FALSE, FALSE, 4);
   gtk_box_pack_end(GTK_BOX(root), exit_btn, FALSE, FALSE, 4);

   gtk_widget_show_all(win);
   gtk_main();
   return 0;
}
