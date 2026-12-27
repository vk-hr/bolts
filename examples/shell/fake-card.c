/* Stands in for a sound card in a private PipeWire: two profiles besides "Off", a port for speakers and one for
 * headphones, and a microphone that hears a 440 Hz tone. It says on standard output what it is told. It has no
 * hardware, so nothing can be heard. For the part `sound` of try.sh, which builds it with `cc`.
 *
 * As with a real card, the volume belongs to the port that is in use, and each port remembers its own.
 *
 *     PIPEWIRE_REMOTE=/tmp/private/pipewire-0 fake-card */
#include <math.h>
#include <stdio.h>
#include <string.h>

#include <pipewire/pipewire.h>
#include <pipewire/extensions/client-node.h>
#include <spa/monitor/device.h>
#include <spa/monitor/utils.h>
#include <spa/param/audio/raw.h>
#include <spa/param/param.h>
#include <spa/param/props.h>
#include <spa/param/profile.h>
#include <spa/param/route.h>
#include <spa/pod/builder.h>
#include <spa/pod/filter.h>
#include <spa/pod/parser.h>

enum { MIC = 3, OUT = 4 };

struct route {
    const char *name, *description;
    enum spa_direction direction;
    int part;
    float volumes[2];
    bool mute;
};
static struct route routes[] = {
    {"analog-input-mic", "Microphone", SPA_DIRECTION_INPUT, MIC, {1.0f, 1.0f}, false},
    {"analog-output-speaker", "Speakers", SPA_DIRECTION_OUTPUT, OUT, {1.0f, 1.0f}, false},
    {"analog-output-headphones", "Headphones", SPA_DIRECTION_OUTPUT, OUT, {0.125f, 0.125f}, false},
};
static const char *profiles[][2] = {
    {"off", "Off"},
    {"output:analog-stereo", "Analog Stereo Output"},
    {"output:analog-stereo+input:analog-stereo", "Analog Stereo Duplex"},
};

static struct {
    struct pw_main_loop *loop;
    struct pw_core *core;
    struct pw_proxy *exported, *sink, *mic;
    struct spa_hook exported_listener, core_listener;
    struct spa_device device;
    struct spa_hook_list hooks;
    struct spa_param_info params[4];
    uint32_t id;
    int profile, output;
} card = {.profile = 2, .output = 1, .id = SPA_ID_INVALID};

static bool there(int part) { return part == OUT ? card.profile > 0 : card.profile == 2; }

static struct spa_pod *props_of(struct spa_pod_builder *b, const struct route *r, uint32_t id) {
    uint32_t map[] = {SPA_AUDIO_CHANNEL_FL, SPA_AUDIO_CHANNEL_FR};
    return spa_pod_builder_add_object(b, SPA_TYPE_OBJECT_Props, id,
        SPA_PROP_mute, SPA_POD_Bool(r->mute),
        SPA_PROP_channelVolumes, SPA_POD_Array(sizeof(float), SPA_TYPE_Float, 2, r->volumes),
        SPA_PROP_channelMap, SPA_POD_Array(sizeof(uint32_t), SPA_TYPE_Id, 2, map));
}

/* The node only follows the port. */
static void tell_node(const struct route *r) {
    struct pw_proxy *node = r->part == OUT ? card.sink : card.mic;
    uint8_t buffer[1024];
    struct spa_pod_builder b = SPA_POD_BUILDER_INIT(buffer, sizeof(buffer));
    if (node) pw_node_set_param((struct pw_node *)node, SPA_PARAM_Props, 0, props_of(&b, r, SPA_PARAM_Props));
}

static struct pw_proxy *node(const char *factory, const char *name, const char *description, const char *class, int part) {
    struct pw_properties *p = pw_properties_new(
        "factory.name", factory, "node.name", name, "node.description", description, "media.class", class,
        "priority.session", "1000", "audio.position", "FL,FR", "audio.channels", "2", "audio.rate", "48000", NULL);
    pw_properties_setf(p, "device.id", "%u", card.id);
    pw_properties_setf(p, "card.profile.device", "%d", part);
    struct pw_proxy *made = pw_core_create_object(card.core, "adapter", PW_TYPE_INTERFACE_Node, PW_VERSION_NODE, &p->dict, 0);
    pw_properties_free(p);
    return made;
}

static void nodes(void) {
    if (card.id == SPA_ID_INVALID) return;
    if (there(OUT) && !card.sink) { card.sink = node("support.null-audio-sink", "fake.output", "Fake Card Output", "Audio/Sink", OUT); tell_node(&routes[card.output]); }
    if (!there(OUT) && card.sink) { pw_proxy_destroy(card.sink); card.sink = NULL; }
    if (there(MIC) && !card.mic) { card.mic = node("audiotestsrc", "fake.input", "Fake Card Input", "Audio/Source", MIC); tell_node(&routes[0]); }
    if (!there(MIC) && card.mic) { pw_proxy_destroy(card.mic); card.mic = NULL; }
}

static void emit_info(bool changed) {
    static const struct spa_dict_item items[] = {
        {"device.name", "fake_card"}, {"device.description", "Fake Card"}, {"device.api", "fake"}, {"media.class", "Audio/Device"}};
    const struct spa_dict dict = SPA_DICT_INIT_ARRAY(items);
    static const uint32_t ids[] = {SPA_PARAM_EnumProfile, SPA_PARAM_Profile, SPA_PARAM_EnumRoute, SPA_PARAM_Route};
    for (int i = 0; i < 4; i++) {
        uint32_t flags = card.params[i].flags;
        card.params[i] = SPA_PARAM_INFO(ids[i], ids[i] == SPA_PARAM_Profile || ids[i] == SPA_PARAM_Route ? SPA_PARAM_INFO_READWRITE : SPA_PARAM_INFO_READ);
        /* This bit flips when the parameter did change. */
        if (changed && i != 0) flags ^= SPA_PARAM_INFO_SERIAL;
        card.params[i].flags |= flags & SPA_PARAM_INFO_SERIAL;
    }
    struct spa_device_info info = SPA_DEVICE_INFO_INIT();
    info.change_mask = SPA_DEVICE_CHANGE_MASK_PROPS | SPA_DEVICE_CHANGE_MASK_PARAMS;
    info.props = &dict; info.params = card.params; info.n_params = 4;
    spa_device_emit_info(&card.hooks, &info);
}

static int add_listener(void *o, struct spa_hook *listener, const struct spa_device_events *events, void *data) {
    struct spa_hook_list save;
    (void)o;
    spa_hook_list_isolate(&card.hooks, &save, listener, events, data);
    emit_info(false);
    spa_hook_list_join(&card.hooks, &save);
    return 0;
}

static int answer_sync(void *o, int seq) { (void)o; spa_device_emit_result(&card.hooks, seq, 0, 0, NULL); return 0; }

static struct spa_pod *profile(struct spa_pod_builder *b, uint32_t id, int i) {
    return spa_pod_builder_add_object(b, SPA_TYPE_OBJECT_ParamProfile, id,
        SPA_PARAM_PROFILE_index, SPA_POD_Int(i), SPA_PARAM_PROFILE_name, SPA_POD_String(profiles[i][0]),
        SPA_PARAM_PROFILE_description, SPA_POD_String(profiles[i][1]), SPA_PARAM_PROFILE_priority, SPA_POD_Int(i * 100),
        SPA_PARAM_PROFILE_available, SPA_POD_Id(SPA_PARAM_AVAILABILITY_yes));
}

static struct spa_pod *route(struct spa_pod_builder *b, uint32_t id, int i) {
    const struct route *r = &routes[i];
    int32_t in[] = {2}, out[] = {1, 2}, part[] = {r->part};
    struct spa_pod_frame f;
    spa_pod_builder_push_object(b, &f, SPA_TYPE_OBJECT_ParamRoute, id);
    spa_pod_builder_add(b,
        SPA_PARAM_ROUTE_index, SPA_POD_Int(i), SPA_PARAM_ROUTE_direction, SPA_POD_Id(r->direction),
        SPA_PARAM_ROUTE_name, SPA_POD_String(r->name), SPA_PARAM_ROUTE_description, SPA_POD_String(r->description),
        SPA_PARAM_ROUTE_priority, SPA_POD_Int(100 - i), SPA_PARAM_ROUTE_available, SPA_POD_Id(SPA_PARAM_AVAILABILITY_yes),
        SPA_PARAM_ROUTE_profiles, SPA_POD_Array(sizeof(int32_t), SPA_TYPE_Int, r->part == OUT ? 2 : 1, r->part == OUT ? out : in),
        SPA_PARAM_ROUTE_devices, SPA_POD_Array(sizeof(int32_t), SPA_TYPE_Int, 1, part), 0);
    if (id == SPA_PARAM_Route) {
        spa_pod_builder_add(b, SPA_PARAM_ROUTE_device, SPA_POD_Int(r->part), SPA_PARAM_ROUTE_profile, SPA_POD_Int(card.profile), 0);
        spa_pod_builder_prop(b, SPA_PARAM_ROUTE_props, 0);
        props_of(b, r, id);
    }
    return spa_pod_builder_pop(b, &f);
}

/* The parameter number `i` of this kind, or none. */
static struct spa_pod *param(struct spa_pod_builder *b, uint32_t id, uint32_t i) {
    if (id == SPA_PARAM_EnumProfile) return i < 3 ? profile(b, id, i) : NULL;
    if (id == SPA_PARAM_Profile) return i < 1 ? profile(b, id, card.profile) : NULL;
    if (id == SPA_PARAM_EnumRoute) return i < 3 ? route(b, id, i) : NULL;
    int active[2], n = 0;
    if (there(OUT)) active[n++] = card.output;
    if (there(MIC)) active[n++] = 0;
    return (int)i < n ? route(b, id, active[i]) : NULL;
}

static int enum_params(void *o, int seq, uint32_t id, uint32_t start, uint32_t num, const struct spa_pod *filter) {
    (void)o;
    if (id != SPA_PARAM_EnumProfile && id != SPA_PARAM_Profile && id != SPA_PARAM_EnumRoute && id != SPA_PARAM_Route) return -ENOENT;
    for (uint32_t i = start, sent = 0; sent < num; i++) {
        uint8_t buffer[4096];
        struct spa_pod_builder b = SPA_POD_BUILDER_INIT(buffer, sizeof(buffer));
        struct spa_result_device_params result = {.id = id, .index = i, .next = i + 1};
        struct spa_pod *p = param(&b, id, i);
        if (!p) break;
        if (spa_pod_filter(&b, &result.param, p, filter) < 0) continue;
        spa_device_emit_result(&card.hooks, seq, 0, SPA_RESULT_TYPE_DEVICE_PARAMS, &result);
        sent++;
    }
    return 0;
}

static int set_param(void *o, uint32_t id, uint32_t flags, const struct spa_pod *pod) {
    (void)o; (void)flags;
    int32_t index = -1, part = -1;
    struct spa_pod *props = NULL;
    if (id == SPA_PARAM_Profile) {
        if (!pod || spa_pod_parse_object(pod, SPA_TYPE_OBJECT_ParamProfile, NULL, SPA_PARAM_PROFILE_index, SPA_POD_Int(&index)) < 0) return -EINVAL;
        if (index < 0 || index > 2) return -EINVAL;
        printf("profile %d\n", index);
        card.profile = index;
        nodes();
    } else if (id == SPA_PARAM_Route) {
        if (!pod || spa_pod_parse_object(pod, SPA_TYPE_OBJECT_ParamRoute, NULL, SPA_PARAM_ROUTE_index, SPA_POD_Int(&index),
                SPA_PARAM_ROUTE_device, SPA_POD_Int(&part), SPA_PARAM_ROUTE_props, SPA_POD_OPT_Pod(&props)) < 0) return -EINVAL;
        if (index < 0 || index > 2 || part != routes[index].part || !there(part)) { printf("refused route %d on %d\n", index, part); return -EINVAL; }
        struct route *r = &routes[index];
        if (part == OUT) card.output = index;
        float volumes[2]; bool mute = r->mute;
        const struct spa_pod *array = NULL;
        if (props) spa_pod_parse_object(props, SPA_TYPE_OBJECT_Props, NULL, SPA_PROP_mute, SPA_POD_OPT_Bool(&mute), SPA_PROP_channelVolumes, SPA_POD_OPT_Pod(&array));
        r->mute = mute;
        if (array && spa_pod_copy_array(array, SPA_TYPE_Float, volumes, 2) == 2) memcpy(r->volumes, volumes, sizeof(volumes));
        printf("route %d on %d volumes %.3f %.3f mute %d\n", index, part, r->volumes[0], r->volumes[1], r->mute);
        tell_node(r);
    } else return -ENOENT;
    emit_info(true);
    return 0;
}

static const struct spa_device_methods methods = {SPA_VERSION_DEVICE_METHODS, .add_listener = add_listener, .sync = answer_sync, .enum_params = enum_params, .set_param = set_param};

static void on_bound(void *data, uint32_t id) { (void)data; card.id = id; nodes(); }
static const struct pw_proxy_events exported_events = {PW_VERSION_PROXY_EVENTS, .bound = on_bound};

static void on_error(void *data, uint32_t id, int seq, int res, const char *message) {
    (void)data; (void)seq;
    fprintf(stderr, "error on %u: %d %s\n", id, res, message);
    if (id == PW_ID_CORE && res == -EPIPE) pw_main_loop_quit(card.loop);
}
static const struct pw_core_events core_events = {PW_VERSION_CORE_EVENTS, .error = on_error};

int main(int argc, char **argv) {
    pw_init(&argc, &argv);
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (!getenv("PIPEWIRE_REMOTE")) { fprintf(stderr, "set PIPEWIRE_REMOTE to a private PipeWire\n"); return 2; }
    card.loop = pw_main_loop_new(NULL);
    struct pw_context *context = pw_context_new(pw_main_loop_get_loop(card.loop), NULL, 0);
    card.core = pw_context_connect(context, NULL, 0);
    if (!card.core) { perror("connect"); return 1; }
    pw_core_add_listener(card.core, &card.core_listener, &core_events, NULL);
    spa_hook_list_init(&card.hooks);
    card.device.iface = SPA_INTERFACE_INIT(SPA_TYPE_INTERFACE_Device, SPA_VERSION_DEVICE, &methods, NULL);
    const struct spa_dict_item items[] = {{"device.name", "fake_card"}, {"device.description", "Fake Card"}, {"device.api", "fake"}, {"media.class", "Audio/Device"}};
    const struct spa_dict dict = SPA_DICT_INIT_ARRAY(items);
    card.exported = pw_core_export(card.core, SPA_TYPE_INTERFACE_Device, &dict, &card.device, 0);
    if (!card.exported) { perror("export"); return 1; }
    pw_proxy_add_listener(card.exported, &card.exported_listener, &exported_events, NULL);
    pw_main_loop_run(card.loop);
    return 0;
}
