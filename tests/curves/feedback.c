// Test-only probe for Bolts' libwayland array requests.
#define _GNU_SOURCE
#include "presentation.h"
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static struct wp_presentation *presentation;
static void global(void *data, struct wl_registry *registry, unsigned name,
                   const char *interface, unsigned version) {
  if (!strcmp(interface, "wp_presentation"))
    presentation =
        wl_registry_bind(registry, name, &wp_presentation_interface, 1);
}
static void removed(void *data, struct wl_registry *registry, unsigned name) {}
static const struct wl_registry_listener globals = {global, removed};

static void bind_feedback(struct wl_display *display) {
  struct wl_event_queue *queue = wl_display_create_queue(display);
  struct wl_registry *registry = wl_display_get_registry(display);
  wl_proxy_set_queue((struct wl_proxy *)registry, queue);
  wl_registry_add_listener(registry, &globals, NULL);
  wl_display_roundtrip_queue(display, queue);
  wl_registry_destroy(registry);
  if (presentation)
    wl_proxy_set_queue((struct wl_proxy *)presentation, NULL);
  wl_event_queue_destroy(queue);
}

typedef struct wp_presentation_feedback Feedback;
static void sync_output(void *data, Feedback *feedback,
                        struct wl_output *output) {}
static void presented(void *data, Feedback *feedback, unsigned hi, unsigned lo,
                      unsigned ns, unsigned refresh, unsigned seq_hi,
                      unsigned seq_lo, unsigned flags) {
  fprintf(stderr, "present,%u,%llu%09u,%u,%u\n", wl_proxy_get_id(data),
          ((unsigned long long)hi << 32) | lo, ns, refresh, flags);
  wp_presentation_feedback_destroy(feedback);
}
static void discarded(void *data, Feedback *feedback) {
  fprintf(stderr, "discard,%u\n", wl_proxy_get_id(data));
  wp_presentation_feedback_destroy(feedback);
}
static const struct wp_presentation_feedback_listener listener = {
    sync_output, presented, discarded};

struct wl_proxy *
wl_proxy_marshal_array_flags(struct wl_proxy *proxy, unsigned opcode,
                             const struct wl_interface *interface,
                             unsigned version, unsigned flags,
                             union wl_argument *args) {
  typeof(&wl_proxy_marshal_array_flags) send_real =
      dlsym(RTLD_NEXT, "wl_proxy_marshal_array_flags");
#ifdef TRACE_MOTION
  if (opcode == WL_SURFACE_FRAME && !strcmp(wl_proxy_get_class(proxy), "wl_surface"))
    fprintf(stderr, "frame,%u\n", wl_proxy_get_id(proxy));
  if (opcode == WL_REGION_ADD && !strcmp(wl_proxy_get_class(proxy), "wl_region") &&
      args[1].i == 0 && args[3].i == 32)
    fprintf(stderr, "mask,%d,%d\n", args[0].i, args[2].i);
#endif
  if (opcode == WL_SURFACE_COMMIT &&
      !strcmp(wl_proxy_get_class(proxy), "wl_surface")) {
    if (!presentation)
      bind_feedback(wl_proxy_get_display(proxy));
    if (!presentation)
      abort();
    Feedback *feedback =
        wp_presentation_feedback(presentation, (struct wl_surface *)proxy);
    wp_presentation_feedback_add_listener(feedback, &listener, proxy);
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    fprintf(stderr, "request,%u,%ld%09ld\n", wl_proxy_get_id(proxy), now.tv_sec,
            now.tv_nsec);
  }
  return send_real(proxy, opcode, interface, version, flags, args);
}
