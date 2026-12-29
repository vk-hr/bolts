// Winit ignores output off. Deliver the registry event to Bolts alone, on
// the same dispatch thread as a real pointer event, leaving the editor up.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <wayland-client.h>
enum { WL_REGISTRY_GLOBAL, WL_REGISTRY_GLOBAL_REMOVE };

static wl_dispatcher_func_t dispatch;
static void *registry;
static const void *queue;
static unsigned output;

static int event(const void *data, void *target, uint32_t opcode,
                 const struct wl_message *msg, union wl_argument *args) {
  if (registry == target && opcode == WL_REGISTRY_GLOBAL &&
      !strcmp(args[1].s, "wl_output"))
    output = args[0].u;
  if (output && !strcmp(wl_proxy_get_class(target), "wl_pointer") &&
      !access(getenv("REMOVE_OUTPUT"), F_OK)) {
    union wl_argument name = {.u = output};
    fprintf(stderr, "global_remove,%u\n", output);
    output = 0;
    dispatch(queue, registry, WL_REGISTRY_GLOBAL_REMOVE,
             &wl_registry_interface.events[WL_REGISTRY_GLOBAL_REMOVE], &name);
  }
  return dispatch(data, target, opcode, msg, args);
}

int wl_proxy_add_dispatcher(struct wl_proxy *p, wl_dispatcher_func_t fn,
                            const void *data, void *user) {
  typeof(&wl_proxy_add_dispatcher) real = dlsym(RTLD_NEXT, "wl_proxy_add_dispatcher");
  const char *type = wl_proxy_get_class(p);
  if (!registry && !strcmp(type, "wl_registry")) {
    registry = p;
    queue = data;
    dispatch = fn;
  }
  if (fn == dispatch && (registry == p || !strcmp(type, "wl_pointer")))
    fn = event;
  return real(p, fn, data, user);
}
