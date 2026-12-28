#define _GNU_SOURCE
#include "sc.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>
static struct wl_shm *shm;
static struct wl_output *out;
static struct zwlr_screencopy_manager_v1 *mgr;
static struct wl_buffer *buf;
static unsigned *pixels;
static int done, len, width;
typedef struct zwlr_screencopy_frame_v1 Frame;
static void global(void *d, struct wl_registry *r, unsigned n, const char *i,
                   unsigned v) {
#define BIND(x, t, k)                                                          \
  if (!strcmp(i, #t))                                                          \
  x = wl_registry_bind(r, n, &t##_interface, k)
  BIND(shm, wl_shm, 1);
  BIND(out, wl_output, 1);
  BIND(mgr, zwlr_screencopy_manager_v1, 2);
}
static void buffer(void *d, Frame *f, unsigned fmt, unsigned w, unsigned h,
                   unsigned stride) {
  if (!buf) {
    len = h * stride;
    width = w;
    fprintf(stderr, "fmt=%u w=%u h=%u stride=%u\n", fmt, w, h, stride);
    int fd = memfd_create("frame", 0);
    if (fd < 0 || ftruncate(fd, len) < 0)
      exit(2);
    pixels = mmap(NULL, len, PROT_READ, MAP_SHARED, fd, 0);
    struct wl_shm_pool *p = wl_shm_create_pool(shm, fd, len);
    buf = wl_shm_pool_create_buffer(p, 0, w, h, stride, fmt);
    wl_shm_pool_destroy(p);
    close(fd);
  }
  zwlr_screencopy_frame_v1_copy_with_damage(f, buf);
}
static void flags(void *d, Frame *f, unsigned x) {}
static void damage(void *d, Frame *f, unsigned x, unsigned y, unsigned w,
                   unsigned h) {}
static void failed(void *d, Frame *f) { exit(2); }
static void ready(void *d, Frame *f, unsigned hi, unsigned lo, unsigned ns) {
  int x = width / 2;
  while (x < width && pixels[x] == pixels[width / 2])
    x++;
  fprintf(stderr, "%u%09u,%d\n", lo, ns, x);

  done = 1;
}
int main(int argc, char **argv) {
  if (argc != 2)
    return 1;
  struct wl_display *d = wl_display_connect(NULL);
  if (!d)
    return 2;
  struct wl_registry *r = wl_display_get_registry(d);
  struct wl_registry_listener rl = {.global = global};
  wl_registry_add_listener(r, &rl, NULL);
  wl_display_roundtrip(d);
  struct zwlr_screencopy_frame_v1_listener l = {.buffer = buffer,
                                                .flags = flags,
                                                .ready = ready,
                                                .damage = damage,
                                                .failed = failed};
  for (int i = 0; i < 65; i++) {
    Frame *f = zwlr_screencopy_manager_v1_capture_output_region(
        mgr, 0, out, 0, 26, atoi(argv[1]), 2);
    zwlr_screencopy_frame_v1_add_listener(f, &l, NULL);
    done = 0;
    while (!done)
      if (wl_display_dispatch(d) < 0)
        return 3;
    zwlr_screencopy_frame_v1_destroy(f);
  }
}
