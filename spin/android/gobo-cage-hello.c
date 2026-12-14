/* gobo-cage-hello: the GoboRefined Android stage-1 test client (docs/android-plan.md, stage 1).
 *
 * A tiny Wayland client for Cage: one full-screen window drawn in shared memory (no GPU needed), that
 * shows what the keyboard and the mouse/touchpad send, so the owner can check them on screen 8:
 *   - the text typed so far (UTF-8 from the compositor's keymap: Polish letters must appear as typed),
 *   - the last key's name, pointer position, clicks and scroll steps, the window size.
 * Every event is also printed to stdout (one line each), which the lab test reads.
 * Text is drawn with FreeType from the font given in GOBO_HELLO_FONT (a .ttf/.otf file); without a
 * font the window still shows the coloured areas and the pointer cross.
 *
 * Build (spin/build-programs.sh, step cage):
 *   wayland-scanner client-header/private-code xdg-shell.xml; gcc gobo-cage-hello.c xdg-shell-protocol.c
 *   $(pkg-config --cflags --libs wayland-client xkbcommon freetype2)
 */
#define _GNU_SOURCE
#include <errno.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>
#include <xkbcommon/xkbcommon.h>
#include <ft2build.h>
#include FT_FREETYPE_H
#include "xdg-shell-client-protocol.h"

struct app {
	struct wl_display *display;
	struct wl_registry *registry;
	struct wl_compositor *compositor;
	struct wl_shm *shm;
	struct wl_seat *seat;
	struct xdg_wm_base *wm_base;
	struct wl_surface *surface;
	struct xdg_surface *xdg_surface;
	struct xdg_toplevel *toplevel;
	struct wl_keyboard *keyboard;
	struct wl_pointer *pointer;
	struct wl_callback *frame;
	struct xkb_context *xkb;
	struct xkb_keymap *keymap;
	struct xkb_state *state;
	FT_Library ft;
	FT_Face face;
	int have_font;
	int width, height;
	int configured, dirty, running;
	char typed[256];
	char lastkey[64];
	double px, py;
	int clicks, scrolls, keys;
};

static void say(const char *fmt, ...)
{
	va_list ap;
	va_start(ap, fmt);
	vprintf(fmt, ap);
	va_end(ap);
	putchar('\n');
	fflush(stdout);
}

/* ---- drawing ---------------------------------------------------------------------------------- */

static void fill(uint32_t *px, int w, int h, int x0, int y0, int x1, int y1, uint32_t c)
{
	if (x0 < 0) x0 = 0;
	if (y0 < 0) y0 = 0;
	if (x1 > w) x1 = w;
	if (y1 > h) y1 = h;
	for (int y = y0; y < y1; y++)
		for (int x = x0; x < x1; x++)
			px[y * w + x] = c;
}

/* draw UTF-8 text with its baseline at (x, y); returns the advance in pixels */
static int text(struct app *a, uint32_t *px, int x, int y, const char *s, uint32_t color)
{
	if (!a->have_font)
		return 0;
	int x0 = x;
	const unsigned char *p = (const unsigned char *)s;
	while (*p) {
		uint32_t cp;
		int n;
		if (*p < 0x80) { cp = *p; n = 1; }
		else if ((*p & 0xe0) == 0xc0) { cp = *p & 0x1f; n = 2; }
		else if ((*p & 0xf0) == 0xe0) { cp = *p & 0x0f; n = 3; }
		else { cp = *p & 0x07; n = 4; }
		for (int i = 1; i < n; i++) {
			if ((p[i] & 0xc0) != 0x80) { n = i; cp = '?'; break; }
			cp = (cp << 6) | (p[i] & 0x3f);
		}
		p += n;
		if (FT_Load_Char(a->face, cp, FT_LOAD_RENDER))
			continue;
		FT_GlyphSlot g = a->face->glyph;
		for (unsigned int r = 0; r < g->bitmap.rows; r++) {
			int yy = y - g->bitmap_top + (int)r;
			if (yy < 0 || yy >= a->height)
				continue;
			for (unsigned int c = 0; c < g->bitmap.width; c++) {
				int xx = x + g->bitmap_left + (int)c;
				if (xx < 0 || xx >= a->width)
					continue;
				unsigned int al = g->bitmap.buffer[r * g->bitmap.pitch + c];
				if (!al)
					continue;
				uint32_t bg = px[yy * a->width + xx], out = 0xff000000;
				for (int sh = 0; sh < 24; sh += 8) {
					unsigned int fc = (color >> sh) & 0xff, bc = (bg >> sh) & 0xff;
					out |= ((fc * al + bc * (255 - al)) / 255) << sh;
				}
				px[yy * a->width + xx] = out;
			}
		}
		x += (int)(g->advance.x >> 6);
	}
	return x - x0;
}

static const struct wl_buffer_listener buffer_listener;

static void buffer_release(void *data, struct wl_buffer *buffer)
{
	(void)data;
	wl_buffer_destroy(buffer);
}
static const struct wl_buffer_listener buffer_listener = { .release = buffer_release };

static const struct wl_callback_listener frame_listener;

static void draw(struct app *a)
{
	int w = a->width, h = a->height, stride = w * 4, size = stride * h;
	int fd = memfd_create("gobo-cage-hello", MFD_CLOEXEC);
	if (fd < 0 || ftruncate(fd, size) < 0) {
		say("ERROR memfd: %s", strerror(errno));
		exit(1);
	}
	uint32_t *px = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (px == MAP_FAILED) {
		say("ERROR mmap: %s", strerror(errno));
		exit(1);
	}
	struct wl_shm_pool *pool = wl_shm_create_pool(a->shm, fd, size);
	struct wl_buffer *buf = wl_shm_pool_create_buffer(pool, 0, w, h, stride, WL_SHM_FORMAT_XRGB8888);
	wl_shm_pool_destroy(pool);
	close(fd);
	wl_buffer_add_listener(buf, &buffer_listener, NULL);

	fill(px, w, h, 0, 0, w, h, 0xff1e2a38);            /* background */
	fill(px, w, h, 0, 0, w, h / 8, 0xff2f6fb0);        /* title band */
	fill(px, w, h, 0, h - h / 10, w, h, 0xff283848);   /* bottom band */
	int big = h / 24 > 14 ? h / 24 : 14, line = big * 2;
	char s[512];
	if (a->have_font) {
		FT_Set_Pixel_Sizes(a->face, 0, big);
		text(a, px, line / 2, h / 16 + big / 2, "GoboRefined - Cage test (screen 8)", 0xffffffff);
		int y = h / 8 + line;
		snprintf(s, sizeof s, "Typed: %s_", a->typed);
		text(a, px, line / 2, y, s, 0xffffffff); y += line;
		snprintf(s, sizeof s, "Last key: %s   (keys pressed: %d)", a->lastkey[0] ? a->lastkey : "-", a->keys);
		text(a, px, line / 2, y, s, 0xffd0e0f0); y += line;
		snprintf(s, sizeof s, "Pointer: %d, %d   clicks: %d   scroll steps: %d", (int)a->px, (int)a->py, a->clicks, a->scrolls);
		text(a, px, line / 2, y, s, 0xffd0e0f0); y += line;
		snprintf(s, sizeof s, "Screen: %d x %d", w, h);
		text(a, px, line / 2, y, s, 0xffd0e0f0);
		text(a, px, line / 2, h - h / 20 + big / 3, "Back to the desktop: Ctrl+Alt+F7    (sudo ./kit stop ends this test)", 0xffffe080);
	}
	/* pointer cross */
	int cx = (int)a->px, cy = (int)a->py;
	fill(px, w, h, cx - 12, cy - 1, cx + 13, cy + 2, 0xffff5050);
	fill(px, w, h, cx - 1, cy - 12, cx + 2, cy + 13, 0xffff5050);
	munmap(px, size);

	wl_surface_attach(a->surface, buf, 0, 0);
	wl_surface_damage_buffer(a->surface, 0, 0, w, h);
	a->frame = wl_surface_frame(a->surface);
	wl_callback_add_listener(a->frame, &frame_listener, a);
	wl_surface_commit(a->surface);
	a->dirty = 0;
}

static void frame_done(void *data, struct wl_callback *cb, uint32_t time)
{
	struct app *a = data;
	(void)time;
	wl_callback_destroy(cb);
	a->frame = NULL;
	if (a->dirty && a->configured)
		draw(a);
}
static const struct wl_callback_listener frame_listener = { .done = frame_done };

static void redraw(struct app *a)
{
	a->dirty = 1;
	if (!a->frame && a->configured)
		draw(a);
}

/* ---- xdg-shell ---------------------------------------------------------------------------------- */

static void wm_ping(void *data, struct xdg_wm_base *b, uint32_t serial)
{
	(void)data;
	xdg_wm_base_pong(b, serial);
}
static const struct xdg_wm_base_listener wm_listener = { .ping = wm_ping };

static void xs_configure(void *data, struct xdg_surface *s, uint32_t serial)
{
	struct app *a = data;
	xdg_surface_ack_configure(s, serial);
	if (!a->configured)
		say("configured %dx%d", a->width, a->height);
	a->configured = 1;
	redraw(a);
}
static const struct xdg_surface_listener xs_listener = { .configure = xs_configure };

static void tl_configure(void *data, struct xdg_toplevel *t, int32_t w, int32_t h, struct wl_array *states)
{
	struct app *a = data;
	(void)t; (void)states;
	if (w > 0 && h > 0 && (w != a->width || h != a->height)) {
		a->width = w;
		a->height = h;
		if (a->configured)
			say("resized %dx%d", w, h);
	}
}
static void tl_close(void *data, struct xdg_toplevel *t)
{
	struct app *a = data;
	(void)t;
	say("close requested");
	a->running = 0;
}
static void tl_bounds(void *data, struct xdg_toplevel *t, int32_t w, int32_t h)
{
	(void)data; (void)t; (void)w; (void)h;
}
static void tl_caps(void *data, struct xdg_toplevel *t, struct wl_array *caps)
{
	(void)data; (void)t; (void)caps;
}
static const struct xdg_toplevel_listener tl_listener = {
	.configure = tl_configure, .close = tl_close, .configure_bounds = tl_bounds, .wm_capabilities = tl_caps,
};

/* ---- keyboard ----------------------------------------------------------------------------------- */

static void kb_keymap(void *data, struct wl_keyboard *k, uint32_t format, int32_t fd, uint32_t size)
{
	struct app *a = data;
	(void)k;
	if (format != WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1) {
		close(fd);
		return;
	}
	char *map = mmap(NULL, size, PROT_READ, MAP_PRIVATE, fd, 0);
	close(fd);
	if (map == MAP_FAILED)
		return;
	struct xkb_keymap *km = xkb_keymap_new_from_string(a->xkb, map, XKB_KEYMAP_FORMAT_TEXT_V1, XKB_KEYMAP_COMPILE_NO_FLAGS);
	munmap(map, size);
	if (!km) {
		say("ERROR keymap could not be compiled");
		return;
	}
	xkb_state_unref(a->state);
	xkb_keymap_unref(a->keymap);
	a->keymap = km;
	a->state = xkb_state_new(km);
	say("keymap layouts=%u first=%s", xkb_keymap_num_layouts(km), xkb_keymap_layout_get_name(km, 0) ? xkb_keymap_layout_get_name(km, 0) : "?");
}
static void kb_enter(void *data, struct wl_keyboard *k, uint32_t serial, struct wl_surface *s, struct wl_array *keys)
{
	(void)data; (void)k; (void)serial; (void)s; (void)keys;
	say("keyboard focus");
}
static void kb_leave(void *data, struct wl_keyboard *k, uint32_t serial, struct wl_surface *s)
{
	(void)data; (void)k; (void)serial; (void)s;
}
static void kb_key(void *data, struct wl_keyboard *k, uint32_t serial, uint32_t time, uint32_t key, uint32_t st)
{
	struct app *a = data;
	(void)k; (void)serial; (void)time;
	if (st != WL_KEYBOARD_KEY_STATE_PRESSED || !a->state)
		return;
	xkb_keycode_t code = key + 8;
	xkb_keysym_t sym = xkb_state_key_get_one_sym(a->state, code);
	char name[64], utf8[16];
	xkb_keysym_get_name(sym, name, sizeof name);
	int n = xkb_state_key_get_utf8(a->state, code, utf8, sizeof utf8);
	a->keys++;
	snprintf(a->lastkey, sizeof a->lastkey, "%s", name);
	if (sym == XKB_KEY_BackSpace) {
		size_t l = strlen(a->typed);
		while (l > 0 && (a->typed[l - 1] & 0xc0) == 0x80)
			l--;
		if (l > 0)
			l--;
		a->typed[l] = 0;
	} else if (n > 0 && (unsigned char)utf8[0] >= 0x20 && utf8[0] != 0x7f) {
		if (strlen(a->typed) + (size_t)n >= 80) {
			memmove(a->typed, a->typed + 20, strlen(a->typed + 20) + 1);
			while ((a->typed[0] & 0xc0) == 0x80)
				memmove(a->typed, a->typed + 1, strlen(a->typed));
		}
		strcat(a->typed, utf8);
	}
	say("key %s utf8=%s", name, n > 0 ? utf8 : "");
	redraw(a);
}
static void kb_mods(void *data, struct wl_keyboard *k, uint32_t serial, uint32_t dep, uint32_t lat, uint32_t lock, uint32_t group)
{
	struct app *a = data;
	(void)k; (void)serial;
	if (a->state)
		xkb_state_update_mask(a->state, dep, lat, lock, 0, 0, group);
}
static void kb_repeat(void *data, struct wl_keyboard *k, int32_t rate, int32_t delay)
{
	(void)data; (void)k; (void)rate; (void)delay;
}
static const struct wl_keyboard_listener kb_listener = {
	.keymap = kb_keymap, .enter = kb_enter, .leave = kb_leave, .key = kb_key, .modifiers = kb_mods, .repeat_info = kb_repeat,
};

/* ---- pointer ------------------------------------------------------------------------------------ */

static void pt_enter(void *data, struct wl_pointer *p, uint32_t serial, struct wl_surface *s, wl_fixed_t x, wl_fixed_t y)
{
	struct app *a = data;
	(void)p; (void)serial; (void)s;
	a->px = wl_fixed_to_double(x);
	a->py = wl_fixed_to_double(y);
	say("pointer enter %d,%d", (int)a->px, (int)a->py);
	redraw(a);
}
static void pt_leave(void *data, struct wl_pointer *p, uint32_t serial, struct wl_surface *s)
{
	(void)data; (void)p; (void)serial; (void)s;
}
static void pt_motion(void *data, struct wl_pointer *p, uint32_t time, wl_fixed_t x, wl_fixed_t y)
{
	struct app *a = data;
	(void)p; (void)time;
	a->px = wl_fixed_to_double(x);
	a->py = wl_fixed_to_double(y);
	redraw(a);
}
static void pt_button(void *data, struct wl_pointer *p, uint32_t serial, uint32_t time, uint32_t button, uint32_t st)
{
	struct app *a = data;
	(void)p; (void)serial; (void)time;
	if (st != WL_POINTER_BUTTON_STATE_PRESSED)
		return;
	a->clicks++;
	say("button %u at %d,%d", button, (int)a->px, (int)a->py);
	redraw(a);
}
static void pt_axis(void *data, struct wl_pointer *p, uint32_t time, uint32_t axis, wl_fixed_t v)
{
	struct app *a = data;
	(void)p; (void)time;
	a->scrolls++;
	say("scroll axis=%u %.1f", axis, wl_fixed_to_double(v));
	redraw(a);
}
static void pt_frame(void *data, struct wl_pointer *p) { (void)data; (void)p; }
static void pt_axis_source(void *data, struct wl_pointer *p, uint32_t s) { (void)data; (void)p; (void)s; }
static void pt_axis_stop(void *data, struct wl_pointer *p, uint32_t t, uint32_t ax) { (void)data; (void)p; (void)t; (void)ax; }
static void pt_axis_discrete(void *data, struct wl_pointer *p, uint32_t ax, int32_t d) { (void)data; (void)p; (void)ax; (void)d; }
static const struct wl_pointer_listener pt_listener = {
	.enter = pt_enter, .leave = pt_leave, .motion = pt_motion, .button = pt_button, .axis = pt_axis,
	.frame = pt_frame, .axis_source = pt_axis_source, .axis_stop = pt_axis_stop, .axis_discrete = pt_axis_discrete,
};

/* ---- seat and registry -------------------------------------------------------------------------- */

static void seat_caps(void *data, struct wl_seat *seat, uint32_t caps)
{
	struct app *a = data;
	say("seat keyboard=%d pointer=%d", !!(caps & WL_SEAT_CAPABILITY_KEYBOARD), !!(caps & WL_SEAT_CAPABILITY_POINTER));
	if ((caps & WL_SEAT_CAPABILITY_KEYBOARD) && !a->keyboard) {
		a->keyboard = wl_seat_get_keyboard(seat);
		wl_keyboard_add_listener(a->keyboard, &kb_listener, a);
	} else if (!(caps & WL_SEAT_CAPABILITY_KEYBOARD) && a->keyboard) {
		wl_keyboard_release(a->keyboard);
		a->keyboard = NULL;
	}
	if ((caps & WL_SEAT_CAPABILITY_POINTER) && !a->pointer) {
		a->pointer = wl_seat_get_pointer(seat);
		wl_pointer_add_listener(a->pointer, &pt_listener, a);
	} else if (!(caps & WL_SEAT_CAPABILITY_POINTER) && a->pointer) {
		wl_pointer_release(a->pointer);
		a->pointer = NULL;
	}
}
static void seat_name(void *data, struct wl_seat *seat, const char *name) { (void)data; (void)seat; (void)name; }
static const struct wl_seat_listener seat_listener = { .capabilities = seat_caps, .name = seat_name };

static void reg_global(void *data, struct wl_registry *r, uint32_t name, const char *iface, uint32_t version)
{
	struct app *a = data;
	if (!strcmp(iface, wl_compositor_interface.name))
		a->compositor = wl_registry_bind(r, name, &wl_compositor_interface, 4);
	else if (!strcmp(iface, wl_shm_interface.name))
		a->shm = wl_registry_bind(r, name, &wl_shm_interface, 1);
	else if (!strcmp(iface, xdg_wm_base_interface.name)) {
		a->wm_base = wl_registry_bind(r, name, &xdg_wm_base_interface, version < 4 ? version : 4);
		xdg_wm_base_add_listener(a->wm_base, &wm_listener, a);
	} else if (!strcmp(iface, wl_seat_interface.name) && !a->seat) {
		a->seat = wl_registry_bind(r, name, &wl_seat_interface, version < 5 ? version : 5);
		wl_seat_add_listener(a->seat, &seat_listener, a);
	}
}
static void reg_remove(void *data, struct wl_registry *r, uint32_t name) { (void)data; (void)r; (void)name; }
static const struct wl_registry_listener reg_listener = { .global = reg_global, .global_remove = reg_remove };

int main(void)
{
	static struct app a;
	a.width = 800;
	a.height = 600;
	a.running = 1;
	const char *font = getenv("GOBO_HELLO_FONT");
	if (font && *font && !FT_Init_FreeType(&a.ft) && !FT_New_Face(a.ft, font, 0, &a.face))
		a.have_font = 1;
	say("font %s", a.have_font ? font : "(none: no text)");
	a.xkb = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
	a.display = wl_display_connect(NULL);
	if (!a.display || !a.xkb) {
		say("ERROR cannot connect to the Wayland display");
		return 1;
	}
	a.registry = wl_display_get_registry(a.display);
	wl_registry_add_listener(a.registry, &reg_listener, &a);
	wl_display_roundtrip(a.display);
	if (!a.compositor || !a.shm || !a.wm_base) {
		say("ERROR compositor lacks wl_compositor/wl_shm/xdg_wm_base");
		return 1;
	}
	a.surface = wl_compositor_create_surface(a.compositor);
	a.xdg_surface = xdg_wm_base_get_xdg_surface(a.wm_base, a.surface);
	xdg_surface_add_listener(a.xdg_surface, &xs_listener, &a);
	a.toplevel = xdg_surface_get_toplevel(a.xdg_surface);
	xdg_toplevel_add_listener(a.toplevel, &tl_listener, &a);
	xdg_toplevel_set_title(a.toplevel, "GoboRefined Cage test");
	xdg_toplevel_set_app_id(a.toplevel, "gobo-cage-hello");
	wl_surface_commit(a.surface);
	say("started");
	while (a.running && wl_display_dispatch(a.display) != -1)
		;
	say("exit");
	wl_display_disconnect(a.display);
	return 0;
}
