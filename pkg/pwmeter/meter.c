/* Threads: the caller's, and the loop's (`pw_thread_loop`), which runs every callback here. A stream is made
 * and destroyed with the loop's lock held, so no callback runs meanwhile or later. Without
 * PW_STREAM_FLAG_RT_PROCESS the loop is an ordinary thread, and the stream takes part in the graph
 * asynchronously: nobody waits for it, however late it is. The caller reads levels without the lock, so those are
 * atomic. */
#define _GNU_SOURCE

#include <errno.h>
#include <math.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/eventfd.h>
#include <time.h>
#include <unistd.h>

#include <pipewire/pipewire.h>
#include <spa/param/audio/raw-utils.h>

#define MAX_PEAK_STREAMS 8
#define NOTIFY_MIN_INTERVAL_NS 40000000LL
#define PEAK_DELTA_THRESHOLD 0.005f

struct bolts_pwmeter;

struct peak_slot {
    struct bolts_pwmeter *owner;
    struct pw_stream *stream;
    struct spa_hook listener;
    _Atomic bool active;
    _Atomic uint32_t node_id;
    _Atomic uint32_t peak_bits;
    _Atomic uint32_t last_sent_bits;
};

struct bolts_pwmeter {
    struct pw_thread_loop *loop;
    struct pw_context *context;
    struct pw_core *core;
    struct spa_hook core_listener;
    _Atomic bool lost;
    int wake_fd;
    _Atomic int64_t last_notify_ns;
    struct peak_slot slots[MAX_PEAK_STREAMS];
};

static pthread_once_t g_pw_init_once = PTHREAD_ONCE_INIT;

static void init_pipewire_once(void) {
    pw_init(NULL, NULL);
}

static inline uint32_t f32_to_bits(float v) {
    uint32_t bits = 0;
    memcpy(&bits, &v, sizeof(bits));
    return bits;
}

static inline float bits_to_f32(uint32_t bits) {
    float v = 0.0f;
    memcpy(&v, &bits, sizeof(v));
    return v;
}

static inline float clamp_peak(float v) {
    if (isnan(v) || v < 0.0f) {
        return 0.0f;
    }
    if (v > 1.0f) {
        return 1.0f;
    }
    return v;
}

static int64_t monotonic_ns(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        return 0;
    }
    return (int64_t)ts.tv_sec * 1000000000LL + (int64_t)ts.tv_nsec;
}

static void wake(struct bolts_pwmeter *m) {
    uint64_t one = 1;
    ssize_t wr = write(m->wake_fd, &one, sizeof(one));
    (void)wr;
}

/* Whoever played may be gone, and then nothing is processed any more. The last level would stay. */
static void on_state_changed(void *userdata, enum pw_stream_state old, enum pw_stream_state state, const char *error) {
    struct peak_slot *slot = (struct peak_slot *)userdata;
    (void)old;
    (void)error;
    if (state == PW_STREAM_STATE_STREAMING || !atomic_load_explicit(&slot->active, memory_order_acquire)) {
        return;
    }
    atomic_store_explicit(&slot->last_sent_bits, 0, memory_order_relaxed);
    if (atomic_exchange_explicit(&slot->peak_bits, 0, memory_order_acq_rel) != 0) {
        wake(slot->owner);
    }
}

static void on_core_error(void *userdata, uint32_t id, int seq, int res, const char *message) {
    struct bolts_pwmeter *m = (struct bolts_pwmeter *)userdata;
    (void)seq;
    (void)message;
    if (id == PW_ID_CORE && (res == -EPIPE || res == -ECONNRESET)) {
        atomic_store_explicit(&m->lost, true, memory_order_release);
        wake(m);
    }
}

static const struct pw_core_events g_core_events = {
    .version = PW_VERSION_CORE_EVENTS,
    .error = on_core_error,
};

static void on_process(void *userdata) {
    struct peak_slot *slot = (struct peak_slot *)userdata;
    if (slot == NULL || slot->stream == NULL) {
        return;
    }

    struct pw_buffer *pw_buf = pw_stream_dequeue_buffer(slot->stream);
    if (pw_buf == NULL) {
        return;
    }

    float peak = 0.0f;
    size_t n_samples = 0;
    struct spa_buffer *buf = pw_buf->buffer;
    if (buf != NULL && buf->n_datas > 0) {
        const struct spa_data *d = &buf->datas[0];
        if (d->data != NULL && d->chunk != NULL && d->chunk->offset < d->maxsize) {
            uint32_t avail = d->maxsize - d->chunk->offset;
            uint32_t bytes = d->chunk->size < avail ? d->chunk->size : avail;
            n_samples = bytes / sizeof(float);
            const uint8_t *base = (const uint8_t *)d->data + d->chunk->offset;
            for (size_t i = 0; i < n_samples; i++) {
                float sample = 0.0f;
                memcpy(&sample, base + i * sizeof(float), sizeof(float));
                if (isnan(sample)) {
                    continue;
                }
                float mag = fabsf(sample);
                if (mag > peak) {
                    peak = mag;
                }
            }
        }
    }
    pw_stream_queue_buffer(slot->stream, pw_buf);

    /* A cycle of the graph can be shorter than one of our 25 samples a second. That isn't silence. */
    if (n_samples == 0 || !atomic_load_explicit(&slot->active, memory_order_acquire)) {
        return;
    }

    peak = clamp_peak(peak);
    uint32_t peak_bits = f32_to_bits(peak);
    atomic_store_explicit(&slot->peak_bits, peak_bits, memory_order_release);

    float last_sent = bits_to_f32(atomic_load_explicit(&slot->last_sent_bits, memory_order_relaxed));
    bool changed = (fabsf(peak - last_sent) >= PEAK_DELTA_THRESHOLD) ||
                   (peak == 0.0f && last_sent > 0.0f);
    if (!changed) {
        return;
    }

    int64_t now = monotonic_ns();
    int64_t prev = atomic_load_explicit(&slot->owner->last_notify_ns, memory_order_relaxed);
    if (prev != 0 && (now - prev) < NOTIFY_MIN_INTERVAL_NS) {
        return;
    }
    if (atomic_compare_exchange_strong_explicit(
            &slot->owner->last_notify_ns,
            &prev,
            now,
            memory_order_acq_rel,
            memory_order_relaxed)) {
        atomic_store_explicit(&slot->last_sent_bits, peak_bits, memory_order_relaxed);
        wake(slot->owner);
    }
}

static const struct pw_stream_events g_stream_events = {
    .version = PW_VERSION_STREAM_EVENTS,
    .state_changed = on_state_changed,
    .process = on_process,
};

void *bolts_pwmeter_open(const uint8_t *remote, uint64_t remote_len) {
    char name[4096];
    if (remote_len == 0 || remote_len >= sizeof(name)) {
        return NULL;
    }
    memcpy(name, remote, remote_len);
    name[remote_len] = '\0';

    pthread_once(&g_pw_init_once, init_pipewire_once);

    struct bolts_pwmeter *m = (struct bolts_pwmeter *)calloc(1, sizeof(*m));
    if (m == NULL) {
        return NULL;
    }
    m->wake_fd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
    if (m->wake_fd < 0) {
        free(m);
        return NULL;
    }

    m->loop = pw_thread_loop_new("bolts-pwmeter", NULL);
    if (m->loop == NULL) {
        close(m->wake_fd);
        free(m);
        return NULL;
    }

    /* No real-time thread, so no need to ask RTKit for one over D-Bus. */
    m->context = pw_context_new(
        pw_thread_loop_get_loop(m->loop), pw_properties_new("module.rt", "false", NULL), 0);
    if (m->context == NULL) {
        pw_thread_loop_destroy(m->loop);
        close(m->wake_fd);
        free(m);
        return NULL;
    }

    m->core = pw_context_connect(m->context, pw_properties_new(PW_KEY_REMOTE_NAME, name, NULL), 0);
    if (m->core == NULL) {
        pw_context_destroy(m->context);
        pw_thread_loop_destroy(m->loop);
        close(m->wake_fd);
        free(m);
        return NULL;
    }

    pw_core_add_listener(m->core, &m->core_listener, &g_core_events, m);

    if (pw_thread_loop_start(m->loop) < 0) {
        pw_core_disconnect(m->core);
        pw_context_destroy(m->context);
        pw_thread_loop_destroy(m->loop);
        close(m->wake_fd);
        free(m);
        return NULL;
    }

    return m;
}

void bolts_pwmeter_close(void *ctx) {
    struct bolts_pwmeter *m = (struct bolts_pwmeter *)ctx;
    if (m == NULL) {
        return;
    }

    pw_thread_loop_stop(m->loop);

    for (size_t i = 0; i < MAX_PEAK_STREAMS; i++) {
        if (m->slots[i].stream != NULL) {
            atomic_store_explicit(&m->slots[i].active, false, memory_order_release);
            pw_stream_destroy(m->slots[i].stream);
            m->slots[i].stream = NULL;
        }
    }

    pw_core_disconnect(m->core);
    pw_context_destroy(m->context);
    pw_thread_loop_destroy(m->loop);
    close(m->wake_fd);
    free(m);
}

int32_t bolts_pwmeter_wakeup_fd(void *ctx) {
    struct bolts_pwmeter *m = (struct bolts_pwmeter *)ctx;
    if (m == NULL) {
        return -1;
    }
    return m->wake_fd;
}

int32_t bolts_pwmeter_lost(void *ctx) {
    struct bolts_pwmeter *m = (struct bolts_pwmeter *)ctx;
    return m == NULL || atomic_load_explicit(&m->lost, memory_order_acquire);
}

int32_t bolts_pwmeter_watch(void *ctx, uint32_t node_id, int32_t is_sink, int32_t keep_awake) {
    struct bolts_pwmeter *m = (struct bolts_pwmeter *)ctx;
    if (m == NULL) {
        return 0;
    }

    pw_thread_loop_lock(m->loop);

    struct peak_slot *free_slot = NULL;
    for (size_t i = 0; i < MAX_PEAK_STREAMS; i++) {
        if (atomic_load_explicit(&m->slots[i].active, memory_order_relaxed)) {
            if (atomic_load_explicit(&m->slots[i].node_id, memory_order_relaxed) == node_id) {
                pw_thread_loop_unlock(m->loop);
                return 1;
            }
        } else if (free_slot == NULL) {
            free_slot = &m->slots[i];
        }
    }

    if (free_slot == NULL) {
        pw_thread_loop_unlock(m->loop);
        return 0;
    }

    struct pw_properties *props = pw_properties_new(
        PW_KEY_NODE_NAME, "bolts-peak-meter",
        PW_KEY_MEDIA_TYPE, "Audio",
        PW_KEY_MEDIA_CATEGORY, "Capture",
        PW_KEY_MEDIA_ROLE, "Monitor",
        PW_KEY_STREAM_MONITOR, "true",
        PW_KEY_NODE_PASSIVE, keep_awake != 0 ? "false" : "true",
        PW_KEY_NODE_DONT_RECONNECT, "true",
        /* Never another node than the one asked for, and no volume from an earlier time. */
        "node.dont-fallback", "true",
        "node.dont-move", "true",
        "state.restore-props", "false",
        "state.restore-target", "false",
        "resample.peaks", "true",
        NULL);
    if (props == NULL) {
        pw_thread_loop_unlock(m->loop);
        return 0;
    }
    if (is_sink != 0) {
        pw_properties_set(props, PW_KEY_STREAM_CAPTURE_SINK, "true");
    }

    struct pw_stream *stream = pw_stream_new(m->core, "bolts-peak-meter", props);
    if (stream == NULL) {
        pw_thread_loop_unlock(m->loop);
        return 0;
    }

    free_slot->owner = m;
    free_slot->stream = stream;
    memset(&free_slot->listener, 0, sizeof(free_slot->listener));
    atomic_store_explicit(&free_slot->node_id, node_id, memory_order_relaxed);
    atomic_store_explicit(&free_slot->peak_bits, 0, memory_order_relaxed);
    atomic_store_explicit(&free_slot->last_sent_bits, 0, memory_order_relaxed);
    atomic_store_explicit(&free_slot->active, true, memory_order_release);
    /* No PW_KEY_NODE_RATE: it is a wish for the rate of the whole graph, and we have none. */

    pw_stream_add_listener(stream, &free_slot->listener, &g_stream_events, free_slot);

    uint8_t pod_buf[256];
    struct spa_pod_builder builder = SPA_POD_BUILDER_INIT(pod_buf, sizeof(pod_buf));
    struct spa_audio_info_raw info;
    memset(&info, 0, sizeof(info));
    info.format = SPA_AUDIO_FORMAT_F32;
    info.channels = 1;
    info.rate = 25;

    const struct spa_pod *params[1];
    params[0] = spa_format_audio_raw_build(&builder, SPA_PARAM_EnumFormat, &info);
    if (params[0] == NULL) {
        atomic_store_explicit(&free_slot->active, false, memory_order_release);
        pw_stream_destroy(stream);
        free_slot->stream = NULL;
        pw_thread_loop_unlock(m->loop);
        return 0;
    }

    enum pw_stream_flags flags =
        (enum pw_stream_flags)(PW_STREAM_FLAG_MAP_BUFFERS | PW_STREAM_FLAG_AUTOCONNECT);
    int res = pw_stream_connect(stream, PW_DIRECTION_INPUT, node_id, flags, params, 1);
    if (res < 0) {
        atomic_store_explicit(&free_slot->active, false, memory_order_release);
        pw_stream_destroy(stream);
        free_slot->stream = NULL;
        pw_thread_loop_unlock(m->loop);
        return 0;
    }

    pw_thread_loop_unlock(m->loop);
    return 1;
}

int32_t bolts_pwmeter_unwatch(void *ctx, uint32_t node_id) {
    struct bolts_pwmeter *m = (struct bolts_pwmeter *)ctx;
    if (m == NULL) {
        return 0;
    }

    pw_thread_loop_lock(m->loop);

    for (size_t i = 0; i < MAX_PEAK_STREAMS; i++) {
        if (atomic_load_explicit(&m->slots[i].active, memory_order_relaxed) &&
            atomic_load_explicit(&m->slots[i].node_id, memory_order_relaxed) == node_id) {
            atomic_store_explicit(&m->slots[i].active, false, memory_order_release);
            if (m->slots[i].stream != NULL) {
                pw_stream_destroy(m->slots[i].stream);
                m->slots[i].stream = NULL;
            }
            atomic_store_explicit(&m->slots[i].node_id, 0, memory_order_relaxed);
            atomic_store_explicit(&m->slots[i].peak_bits, 0, memory_order_relaxed);
            atomic_store_explicit(&m->slots[i].last_sent_bits, 0, memory_order_relaxed);
            pw_thread_loop_unlock(m->loop);
            return 1;
        }
    }

    pw_thread_loop_unlock(m->loop);
    return 0;
}

int32_t bolts_pwmeter_read(void *ctx, uint32_t *out_ids, float *out_peaks, int32_t max_n) {
    struct bolts_pwmeter *m = (struct bolts_pwmeter *)ctx;
    if (m == NULL) {
        return 0;
    }

    uint64_t drained = 0;
    ssize_t rd = read(m->wake_fd, &drained, sizeof(drained));
    (void)rd;

    if (out_ids == NULL || out_peaks == NULL || max_n <= 0) {
        return 0;
    }

    int32_t count = 0;
    for (size_t i = 0; i < MAX_PEAK_STREAMS && count < max_n; i++) {
        if (atomic_load_explicit(&m->slots[i].active, memory_order_acquire)) {
            uint32_t id = atomic_load_explicit(&m->slots[i].node_id, memory_order_relaxed);
            uint32_t bits = atomic_load_explicit(&m->slots[i].peak_bits, memory_order_acquire);
            out_ids[count] = id;
            out_peaks[count] = clamp_peak(bits_to_f32(bits));
            count++;
        }
    }

    return count;
}
