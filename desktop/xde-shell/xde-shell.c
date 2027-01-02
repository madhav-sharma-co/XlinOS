// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0
//
// xde-shell: the wallpaper and the status bar of XDE, the Xlin Desktop Environment.
// One process draws both on every screen, as "layer" surfaces that the window manager keeps behind the windows
// (wallpaper) and above them (status bar, which windows do not cover). The status bar shows XDE, the date and time,
// the person signed in and, on a laptop, the battery. Nothing here needs a privilege.
//
//   xde-shell              run on the current desktop
//   xde-shell --version
#define _GNU_SOURCE
#include <errno.h>
#include <poll.h>
#include <pwd.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#include <pango/pangocairo.h>
#include <wayland-client.h>

#include "wlr-layer-shell-unstable-v1-client-protocol.h"

#define BAR_HEIGHT 32
#define FONT "DejaVu Sans 10.5"

struct surface {
    struct wl_surface *wl;
    struct zwlr_layer_surface_v1 *layer;
    int width, height, is_bar;
};

struct screen {
    struct wl_output *output;
    uint32_t id;
    struct surface wallpaper, bar;
    struct screen *next;
};

struct buffer {
    void *data;
    size_t size;
};

static struct wl_compositor *compositor;
static struct wl_shm *shm;
static struct zwlr_layer_shell_v1 *layer_shell;
static struct screen *screens;
static char shown[256]; // what the status bars show now

// ---- what the status bar says ----

static int battery_percent(void) {
    for (int i = 0; i < 4; i++) {
        char path[64];
        int percent = -1;
        snprintf(path, sizeof path, "/sys/class/power_supply/BAT%d/capacity", i);
        FILE *f = fopen(path, "re");
        if (!f)
            continue;
        if (fscanf(f, "%d", &percent) != 1)
            percent = -1;
        fclose(f);
        if (percent >= 0 && percent <= 100)
            return percent;
    }
    return -1;
}

static void clock_text(char *out, size_t size) {
    time_t now = time(NULL);
    struct tm local;
    tzset(); // a changed time zone shows without signing in again
    if (!localtime_r(&now, &local) || !strftime(out, size, "%a %-d %b   %H:%M", &local))
        snprintf(out, size, "--:--");
}

static void status_text(char *out, size_t size) {
    const struct passwd *user = getpwuid(getuid());
    const char *name = user ? user->pw_name : "";
    int battery = battery_percent();
    if (battery >= 0)
        snprintf(out, size, "%s   Battery %d%%", name, battery);
    else
        snprintf(out, size, "%s", name);
}

// ---- drawing ----

static void buffer_release(void *data, struct wl_buffer *wl_buffer) {
    struct buffer *buffer = data;
    wl_buffer_destroy(wl_buffer);
    munmap(buffer->data, buffer->size);
    free(buffer);
}

static const struct wl_buffer_listener buffer_listener = {.release = buffer_release};

// align: 0 left, 1 centre, 2 right
static void text(cairo_t *cr, const char *words, const char *font, int align, int width, double alpha) {
    PangoLayout *layout = pango_cairo_create_layout(cr);
    PangoFontDescription *description = pango_font_description_from_string(font);
    int w, h;
    pango_layout_set_font_description(layout, description);
    pango_layout_set_text(layout, words, -1);
    pango_layout_get_pixel_size(layout, &w, &h);
    double x = align == 0 ? 14 : align == 1 ? (width - w) / 2.0 : width - w - 14;
    cairo_set_source_rgba(cr, 0.95, 0.96, 0.98, alpha);
    cairo_move_to(cr, x, (BAR_HEIGHT - h) / 2.0);
    pango_cairo_show_layout(cr, layout);
    pango_font_description_free(description);
    g_object_unref(layout);
}

static void paint_bar(cairo_t *cr, int width) {
    char date[64], status[128];
    clock_text(date, sizeof date);
    status_text(status, sizeof status);
    cairo_set_source_rgb(cr, 0x15 / 255.0, 0x1a / 255.0, 0x24 / 255.0);
    cairo_paint(cr);
    cairo_set_source_rgb(cr, 0x2a / 255.0, 0x30 / 255.0, 0x40 / 255.0);
    cairo_rectangle(cr, 0, BAR_HEIGHT - 1, width, 1);
    cairo_fill(cr);
    text(cr, "XDE", "DejaVu Sans Bold 10.5", 0, width, 1.0);
    text(cr, date, FONT, 1, width, 1.0);
    text(cr, status, FONT, 2, width, 0.8);
}

// a dark blue night sky with two soft lights
static void paint_wallpaper(cairo_t *cr, int width, int height) {
    cairo_pattern_t *sky = cairo_pattern_create_linear(0, 0, width * 0.35, height);
    cairo_pattern_add_color_stop_rgb(sky, 0.0, 0.043, 0.063, 0.125);
    cairo_pattern_add_color_stop_rgb(sky, 0.55, 0.075, 0.106, 0.220);
    cairo_pattern_add_color_stop_rgb(sky, 1.0, 0.145, 0.110, 0.290);
    cairo_set_source(cr, sky);
    cairo_paint(cr);
    cairo_pattern_destroy(sky);
    const double lights[2][6] = {{0.80, 0.22, 0.55, 0.23, 0.51, 0.96}, {0.16, 0.92, 0.60, 0.55, 0.36, 0.96}};
    for (int i = 0; i < 2; i++) {
        double x = width * lights[i][0], y = height * lights[i][1], radius = width * lights[i][2];
        cairo_pattern_t *light = cairo_pattern_create_radial(x, y, 0, x, y, radius);
        cairo_pattern_add_color_stop_rgba(light, 0.0, lights[i][3], lights[i][4], lights[i][5], 0.26);
        cairo_pattern_add_color_stop_rgba(light, 1.0, lights[i][3], lights[i][4], lights[i][5], 0.0);
        cairo_set_source(cr, light);
        cairo_paint(cr);
        cairo_pattern_destroy(light);
    }
}

static void draw(struct surface *surface) {
    if (!surface->wl || surface->width <= 0 || surface->height <= 0)
        return;
    int stride = surface->width * 4;
    size_t size = (size_t)stride * surface->height;
    int fd = memfd_create("xde-shell", MFD_CLOEXEC);
    if (fd < 0 || ftruncate(fd, (off_t)size) < 0) {
        perror("xde-shell: buffer");
        if (fd >= 0)
            close(fd);
        return;
    }
    struct buffer *buffer = calloc(1, sizeof *buffer);
    void *data = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (!buffer || data == MAP_FAILED) {
        perror("xde-shell: buffer");
        if (data != MAP_FAILED)
            munmap(data, size);
        free(buffer);
        close(fd);
        return;
    }
    buffer->data = data;
    buffer->size = size;
    cairo_surface_t *image =
        cairo_image_surface_create_for_data(data, CAIRO_FORMAT_ARGB32, surface->width, surface->height, stride);
    cairo_t *cr = cairo_create(image);
    if (surface->is_bar)
        paint_bar(cr, surface->width);
    else
        paint_wallpaper(cr, surface->width, surface->height);
    cairo_destroy(cr);
    cairo_surface_destroy(image);

    struct wl_shm_pool *pool = wl_shm_create_pool(shm, fd, (int32_t)size);
    struct wl_buffer *wl_buffer =
        wl_shm_pool_create_buffer(pool, 0, surface->width, surface->height, stride, WL_SHM_FORMAT_ARGB8888);
    wl_shm_pool_destroy(pool);
    close(fd);
    wl_buffer_add_listener(wl_buffer, &buffer_listener, buffer);
    wl_surface_attach(surface->wl, wl_buffer, 0, 0);
    wl_surface_damage_buffer(surface->wl, 0, 0, surface->width, surface->height);
    wl_surface_commit(surface->wl);
}

// ---- surfaces ----

static void destroy_surface(struct surface *surface) {
    if (surface->layer)
        zwlr_layer_surface_v1_destroy(surface->layer);
    if (surface->wl)
        wl_surface_destroy(surface->wl);
    surface->layer = NULL;
    surface->wl = NULL;
}

static void configure(void *data, struct zwlr_layer_surface_v1 *layer, uint32_t serial, uint32_t width,
                      uint32_t height) {
    struct surface *surface = data;
    zwlr_layer_surface_v1_ack_configure(layer, serial);
    surface->width = width < 16384 ? (int)width : 16384;
    surface->height = height < 16384 ? (int)height : 16384;
    draw(surface);
}

static void closed(void *data, struct zwlr_layer_surface_v1 *layer) {
    (void)layer;
    destroy_surface(data);
}

static const struct zwlr_layer_surface_v1_listener layer_listener = {.configure = configure, .closed = closed};

static void create_surface(struct surface *surface, struct wl_output *output, int is_bar) {
    surface->is_bar = is_bar;
    surface->wl = wl_compositor_create_surface(compositor);
    surface->layer = zwlr_layer_shell_v1_get_layer_surface(
        layer_shell, surface->wl, output,
        is_bar ? ZWLR_LAYER_SHELL_V1_LAYER_TOP : ZWLR_LAYER_SHELL_V1_LAYER_BACKGROUND,
        is_bar ? "xde-statusbar" : "xde-wallpaper");
    uint32_t sides = ZWLR_LAYER_SURFACE_V1_ANCHOR_TOP | ZWLR_LAYER_SURFACE_V1_ANCHOR_LEFT |
                     ZWLR_LAYER_SURFACE_V1_ANCHOR_RIGHT;
    if (!is_bar)
        sides |= ZWLR_LAYER_SURFACE_V1_ANCHOR_BOTTOM;
    zwlr_layer_surface_v1_set_anchor(surface->layer, sides);
    zwlr_layer_surface_v1_set_size(surface->layer, 0, is_bar ? BAR_HEIGHT : 0);
    zwlr_layer_surface_v1_set_exclusive_zone(surface->layer, is_bar ? BAR_HEIGHT : -1);
    // clicks go through to the window manager, so a right click on the wallpaper still opens the menu
    struct wl_region *nothing = wl_compositor_create_region(compositor);
    wl_surface_set_input_region(surface->wl, nothing);
    wl_region_destroy(nothing);
    zwlr_layer_surface_v1_add_listener(surface->layer, &layer_listener, surface);
    wl_surface_commit(surface->wl);
}

static void create_screen_surfaces(struct screen *screen) {
    if (!compositor || !shm || !layer_shell || screen->wallpaper.wl)
        return;
    create_surface(&screen->wallpaper, screen->output, 0);
    create_surface(&screen->bar, screen->output, 1);
}

// ---- what the window manager offers ----

static void global_add(void *data, struct wl_registry *registry, uint32_t id, const char *name, uint32_t version) {
    (void)data;
    if (!strcmp(name, wl_compositor_interface.name) && version >= 4) {
        compositor = wl_registry_bind(registry, id, &wl_compositor_interface, 4);
    } else if (!strcmp(name, wl_shm_interface.name)) {
        shm = wl_registry_bind(registry, id, &wl_shm_interface, 1);
    } else if (!strcmp(name, zwlr_layer_shell_v1_interface.name)) {
        layer_shell = wl_registry_bind(registry, id, &zwlr_layer_shell_v1_interface, 1);
    } else if (!strcmp(name, wl_output_interface.name)) {
        struct screen *screen = calloc(1, sizeof *screen);
        if (!screen)
            return;
        screen->id = id;
        screen->output = wl_registry_bind(registry, id, &wl_output_interface, 1);
        screen->next = screens;
        screens = screen;
        create_screen_surfaces(screen); // a screen plugged in later
    }
}

static void global_remove(void *data, struct wl_registry *registry, uint32_t id) {
    (void)data;
    (void)registry;
    for (struct screen **link = &screens; *link; link = &(*link)->next) {
        struct screen *screen = *link;
        if (screen->id != id)
            continue;
        destroy_surface(&screen->wallpaper);
        destroy_surface(&screen->bar);
        wl_output_destroy(screen->output);
        *link = screen->next;
        free(screen);
        return;
    }
}

static const struct wl_registry_listener registry_listener = {.global = global_add, .global_remove = global_remove};

int main(int argc, char **argv) {
    if (argc > 1) {
        if (!strcmp(argv[1], "--version")) {
            puts("xde-shell (XDE, the Xlin Desktop Environment) 0.1.0");
            return 0;
        }
        fputs("usage: xde-shell [--version]\n", stderr);
        return 2;
    }
    struct wl_display *display = wl_display_connect(NULL);
    if (!display) {
        fputs("xde-shell: no desktop to draw on; start the desktop with: xde\n", stderr);
        return 1;
    }
    struct wl_registry *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &registry_listener, NULL);
    wl_display_roundtrip(display);
    if (!compositor || !shm || !layer_shell) {
        fputs("xde-shell: this window manager cannot hold a wallpaper and a status bar\n", stderr);
        return 1;
    }
    for (struct screen *screen = screens; screen; screen = screen->next)
        create_screen_surfaces(screen);

    struct pollfd events = {.fd = wl_display_get_fd(display), .events = POLLIN};
    for (;;) {
        while (wl_display_prepare_read(display) != 0)
            if (wl_display_dispatch_pending(display) < 0)
                return 0;
        if (wl_display_flush(display) < 0 && errno != EAGAIN) {
            wl_display_cancel_read(display);
            break;
        }
        int ready = poll(&events, 1, 2000);
        if (ready > 0) {
            if (wl_display_read_events(display) < 0)
                break;
        } else {
            wl_display_cancel_read(display);
            if (ready < 0 && errno != EINTR)
                break;
        }
        if (wl_display_dispatch_pending(display) < 0)
            break;

        char date[64], status[128], now[256];
        clock_text(date, sizeof date);
        status_text(status, sizeof status);
        snprintf(now, sizeof now, "%s|%s", date, status);
        if (strcmp(now, shown)) {
            memcpy(shown, now, sizeof shown);
            for (struct screen *screen = screens; screen; screen = screen->next)
                draw(&screen->bar);
        }
    }
    return 0; // the desktop was closed
}
