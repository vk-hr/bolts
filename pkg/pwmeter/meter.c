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

#define SPECTRUM_FFT_SIZE 1024
#define SPECTRUM_BANDS 16
#define SPECTRUM_DEFAULT_RATE 48000U
#define SPECTRUM_MIN_FREQ 50.0f
#define SPECTRUM_MAX_FREQ 16000.0f
#define SPECTRUM_DB_MIN -60.0f
#define SPECTRUM_DB_MAX 0.0f
#define SPECTRUM_SILENCE_EPS 1e-5f
#define SPECTRUM_BAND_FLOOR 0.005f
#define SPECTRUM_DELTA_THRESHOLD 0.005f
#define SPECTRUM_ATTACK_ALPHA 0.70f
#define SPECTRUM_DECAY_FACTOR 0.72f
#define SPECTRUM_NOTIFY_MIN_INTERVAL_NS 20000000LL
#define SPECTRUM_SILENCE_PAUSE_NS 1200000000LL
#define SPECTRUM_PI 3.14159265358979323846f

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

struct spectrum_engine {
    float ring[SPECTRUM_FFT_SIZE];
    size_t ring_fill;
    float bands[SPECTRUM_BANDS];
    float last_sent[SPECTRUM_BANDS];
    int64_t silent_since_ns;
    int64_t last_notify_ns;
    uint32_t sample_rate;
    bool paused;
};

struct spectrum_slot {
    struct bolts_pwmeter *owner;
    struct pw_stream *stream;
    struct spa_hook listener;
    _Atomic bool active;
    _Atomic bool paused;
    _Atomic uint32_t node_id;
    _Atomic uint32_t band_bits[SPECTRUM_BANDS];
    struct spectrum_engine engine;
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
    struct spectrum_slot spectrum;
};

static pthread_once_t g_pw_init_once = PTHREAD_ONCE_INIT;
static pthread_once_t g_fft_init_once = PTHREAD_ONCE_INIT;

static float g_hann_window[SPECTRUM_FFT_SIZE];
static float g_fft_cos[SPECTRUM_FFT_SIZE / 2];
static float g_fft_sin[SPECTRUM_FFT_SIZE / 2];
static uint16_t g_bitrev[SPECTRUM_FFT_SIZE];

static void init_pipewire_once(void) {
    pw_init(NULL, NULL);
}

static void init_fft_tables_once(void) {
    for (size_t i = 0; i < SPECTRUM_FFT_SIZE; i++) {
        g_hann_window[i] = 0.5f * (1.0f - cosf((2.0f * SPECTRUM_PI * (float)i) / (float)(SPECTRUM_FFT_SIZE - 1)));
        uint16_t r = 0;
        size_t x = i;
        for (int b = 0; b < 10; b++) {
            r = (uint16_t)((r << 1) | (x & 1U));
            x >>= 1;
        }
        g_bitrev[i] = r;
    }
    for (size_t k = 0; k < SPECTRUM_FFT_SIZE / 2; k++) {
        float angle = (2.0f * SPECTRUM_PI * (float)k) / (float)SPECTRUM_FFT_SIZE;
        g_fft_cos[k] = cosf(angle);
        g_fft_sin[k] = -sinf(angle);
    }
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
    if (!isfinite(v) || v < 0.0f) {
        return 0.0f;
    }
    if (v > 1.0f) {
        return 1.0f;
    }
    return v;
}

void bolts_pwmeter_spectrum_fft(
    const float *samples,
    int32_t n_samples,
    uint32_t sample_rate,
    float *out_bands,
    int32_t n_bands
) {
    if (out_bands == NULL || n_bands <= 0) {
        return;
    }
    for (int32_t b = 0; b < n_bands; b++) {
        out_bands[b] = 0.0f;
    }
    if (samples == NULL || n_samples <= 0) {
        return;
    }

    pthread_once(&g_fft_init_once, init_fft_tables_once);

    uint32_t rate = sample_rate > 0 ? sample_rate : SPECTRUM_DEFAULT_RATE;
    float re[SPECTRUM_FFT_SIZE];
    float im[SPECTRUM_FFT_SIZE];
    size_t count = (size_t)n_samples < SPECTRUM_FFT_SIZE ? (size_t)n_samples : SPECTRUM_FFT_SIZE;

    for (size_t i = 0; i < SPECTRUM_FFT_SIZE; i++) {
        float s = 0.0f;
        if (i < count) {
            s = samples[i];
            if (!isfinite(s)) {
                s = 0.0f;
            }
        }
        uint16_t j = g_bitrev[i];
        re[j] = s * g_hann_window[i];
        im[j] = 0.0f;
    }

    for (size_t len = 2; len <= SPECTRUM_FFT_SIZE; len <<= 1) {
        size_t half = len >> 1;
        size_t step = SPECTRUM_FFT_SIZE / len;
        for (size_t i = 0; i < SPECTRUM_FFT_SIZE; i += len) {
            for (size_t k = 0; k < half; k++) {
                float wr = g_fft_cos[k * step];
                float wi = g_fft_sin[k * step];
                size_t u = i + k;
                size_t v = u + half;
                float tr = wr * re[v] - wi * im[v];
                float ti = wr * im[v] + wi * re[v];
                re[v] = re[u] - tr;
                im[v] = im[u] - ti;
                re[u] += tr;
                im[u] += ti;
            }
        }
    }

    float df = (float)rate / (float)SPECTRUM_FFT_SIZE;
    float max_freq = (float)rate * 0.5f;
    float f_max = SPECTRUM_MAX_FREQ < max_freq ? SPECTRUM_MAX_FREQ : max_freq;
    float f_min = SPECTRUM_MIN_FREQ < f_max ? SPECTRUM_MIN_FREQ : f_max * 0.5f;
    float ratio = f_max / f_min;
    float band_mul = powf(ratio, 1.0f / (float)n_bands);
    float scale = 4.0f / (float)SPECTRUM_FFT_SIZE;
    int max_bin = SPECTRUM_FFT_SIZE / 2;

    float f_lo = f_min;
    int prev_k_hi = 0;
    for (int32_t b = 0; b < n_bands; b++) {
        float f_hi = (b + 1 == n_bands) ? f_max : (f_lo * band_mul);
        int k_lo = (int)floorf(f_lo / df);
        int k_hi = (int)floorf(f_hi / df) - 1;
        f_lo = f_hi;
        if (k_lo <= prev_k_hi) {
            k_lo = prev_k_hi + 1;
        }
        if (k_lo > max_bin) {
            k_lo = max_bin;
        }
        if (k_hi < k_lo) {
            k_hi = k_lo;
        }
        if (k_hi > max_bin) {
            k_hi = max_bin;
        }
        prev_k_hi = k_hi;

        float peak_mag = 0.0f;
        for (int k = k_lo; k <= k_hi; k++) {
            float mag = hypotf(re[k], im[k]) * scale;
            if (isfinite(mag) && mag > peak_mag) {
                peak_mag = mag;
            }
        }

        if (peak_mag <= 1e-6f) {
            out_bands[b] = 0.0f;
        } else {
            float db = 20.0f * log10f(peak_mag);
            float norm = (db - SPECTRUM_DB_MIN) / (SPECTRUM_DB_MAX - SPECTRUM_DB_MIN);
            out_bands[b] = clamp_peak(norm);
        }
    }
}

static void spectrum_engine_init(struct spectrum_engine *eng, uint32_t sample_rate) {
    memset(eng, 0, sizeof(*eng));
    eng->sample_rate = sample_rate > 0 ? sample_rate : SPECTRUM_DEFAULT_RATE;
}

static bool spectrum_bands_differ(const float *cur, const float *prev) {
    for (size_t i = 0; i < SPECTRUM_BANDS; i++) {
        if (fabsf(cur[i] - prev[i]) >= SPECTRUM_DELTA_THRESHOLD) {
            return true;
        }
        if (cur[i] == 0.0f && prev[i] > 0.0f) {
            return true;
        }
    }
    return false;
}

static int32_t spectrum_engine_feed(
    struct spectrum_engine *eng,
    const float *samples,
    size_t n_samples,
    int64_t now_ns,
    bool *updated
) {
    if (updated != NULL) {
        *updated = false;
    }
    if (eng == NULL || samples == NULL || n_samples == 0) {
        return 0;
    }

    bool has_signal = false;
    for (size_t i = 0; i < n_samples; i++) {
        float s = samples[i];
        if (isfinite(s) && fabsf(s) > SPECTRUM_SILENCE_EPS) {
            has_signal = true;
            break;
        }
    }

    if (eng->paused) {
        if (!has_signal) {
            return 0;
        }
        eng->paused = false;
        eng->silent_since_ns = 0;
        eng->ring_fill = 0;
        if (updated != NULL) {
            *updated = true;
        }
    }

    if (has_signal) {
        eng->silent_since_ns = 0;
    } else {
        if (eng->silent_since_ns == 0) {
            eng->silent_since_ns = now_ns;
        }
        if ((now_ns - eng->silent_since_ns) >= SPECTRUM_SILENCE_PAUSE_NS) {
            eng->paused = true;
            eng->ring_fill = 0;
            if (updated != NULL) {
                *updated = true;
            }
            bool had_nonzero = false;
            for (size_t i = 0; i < SPECTRUM_BANDS; i++) {
                if (eng->bands[i] > 0.0f || eng->last_sent[i] > 0.0f) {
                    had_nonzero = true;
                }
                eng->bands[i] = 0.0f;
                eng->last_sent[i] = 0.0f;
            }
            if (had_nonzero) {
                eng->last_notify_ns = now_ns;
                return 1;
            }
            return 0;
        }
    }

    bool frame_ran = false;
    size_t offset = 0;
    while (offset < n_samples) {
        size_t space = SPECTRUM_FFT_SIZE - eng->ring_fill;
        size_t take = (n_samples - offset) < space ? (n_samples - offset) : space;
        for (size_t i = 0; i < take; i++) {
            float s = samples[offset + i];
            eng->ring[eng->ring_fill + i] = isfinite(s) ? s : 0.0f;
        }
        eng->ring_fill += take;
        offset += take;

        if (eng->ring_fill == SPECTRUM_FFT_SIZE) {
            frame_ran = true;
            bool ring_active = has_signal;
            if (!ring_active) {
                for (size_t i = 0; i < SPECTRUM_FFT_SIZE; i++) {
                    if (fabsf(eng->ring[i]) > SPECTRUM_SILENCE_EPS) {
                        ring_active = true;
                        break;
                    }
                }
            }
            if (ring_active) {
                float raw[SPECTRUM_BANDS];
                bolts_pwmeter_spectrum_fft(eng->ring, SPECTRUM_FFT_SIZE, eng->sample_rate, raw, SPECTRUM_BANDS);
                for (size_t b = 0; b < SPECTRUM_BANDS; b++) {
                    float cur = eng->bands[b];
                    float next = raw[b] > cur
                        ? cur + SPECTRUM_ATTACK_ALPHA * (raw[b] - cur)
                        : cur * SPECTRUM_DECAY_FACTOR + raw[b] * (1.0f - SPECTRUM_DECAY_FACTOR);
                    if (next < SPECTRUM_BAND_FLOOR) {
                        next = 0.0f;
                    }
                    eng->bands[b] = clamp_peak(next);
                }
            } else {
                for (size_t b = 0; b < SPECTRUM_BANDS; b++) {
                    float next = eng->bands[b] * SPECTRUM_DECAY_FACTOR;
                    eng->bands[b] = next < SPECTRUM_BAND_FLOOR ? 0.0f : clamp_peak(next);
                }
            }
            eng->ring_fill = 0;
        }
    }

    if (frame_ran && updated != NULL) {
        *updated = true;
    }
    if (!frame_ran || !spectrum_bands_differ(eng->bands, eng->last_sent)) {
        return 0;
    }
    if (eng->last_notify_ns != 0 && (now_ns - eng->last_notify_ns) < SPECTRUM_NOTIFY_MIN_INTERVAL_NS) {
        return 0;
    }
    memcpy(eng->last_sent, eng->bands, sizeof(eng->last_sent));
    eng->last_notify_ns = now_ns;
    return 1;
}

void *bolts_pwmeter_spectrum_new(uint32_t sample_rate) {
    struct spectrum_engine *eng = (struct spectrum_engine *)calloc(1, sizeof(*eng));
    if (eng == NULL) {
        return NULL;
    }
    spectrum_engine_init(eng, sample_rate);
    return eng;
}

void bolts_pwmeter_spectrum_free(void *state) {
    free(state);
}

int32_t bolts_pwmeter_spectrum_feed(
    void *state,
    const float *samples,
    int32_t n_samples,
    int64_t now_ns,
    float *out_bands,
    int32_t n_bands
) {
    struct spectrum_engine *eng = (struct spectrum_engine *)state;
    if (eng == NULL) {
        return 0;
    }
    int32_t woke = n_samples > 0 ? spectrum_engine_feed(eng, samples, (size_t)n_samples, now_ns, NULL) : 0;
    if (out_bands != NULL && n_bands > 0) {
        int32_t count = n_bands < SPECTRUM_BANDS ? n_bands : SPECTRUM_BANDS;
        for (int32_t i = 0; i < count; i++) {
            out_bands[i] = clamp_peak(eng->bands[i]);
        }
    }
    return woke;
}

int32_t bolts_pwmeter_spectrum_is_paused(void *state) {
    struct spectrum_engine *eng = (struct spectrum_engine *)state;
    return eng != NULL && eng->paused ? 1 : 0;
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

static void publish_spectrum_bands(struct spectrum_slot *slot) {
    for (size_t i = 0; i < SPECTRUM_BANDS; i++) {
        atomic_store_explicit(
            &slot->band_bits[i],
            f32_to_bits(clamp_peak(slot->engine.bands[i])),
            memory_order_release);
    }
    atomic_store_explicit(&slot->paused, slot->engine.paused, memory_order_release);
}

static void on_spectrum_state_changed(
    void *userdata,
    enum pw_stream_state old,
    enum pw_stream_state state,
    const char *error
) {
    struct spectrum_slot *slot = (struct spectrum_slot *)userdata;
    (void)old;
    (void)error;
    if (state == PW_STREAM_STATE_STREAMING || !atomic_load_explicit(&slot->active, memory_order_acquire)) {
        return;
    }
    bool had_nonzero = false;
    for (size_t i = 0; i < SPECTRUM_BANDS; i++) {
        if (slot->engine.bands[i] > 0.0f || slot->engine.last_sent[i] > 0.0f) {
            had_nonzero = true;
        }
        slot->engine.bands[i] = 0.0f;
        slot->engine.last_sent[i] = 0.0f;
    }
    slot->engine.ring_fill = 0;
    slot->engine.paused = true;
    publish_spectrum_bands(slot);
    if (had_nonzero) {
        wake(slot->owner);
    }
}

static void on_spectrum_param_changed(void *userdata, uint32_t id, const struct spa_pod *param) {
    struct spectrum_slot *slot = (struct spectrum_slot *)userdata;
    if (slot == NULL || param == NULL || id != SPA_PARAM_Format) {
        return;
    }
    struct spa_audio_info_raw info;
    memset(&info, 0, sizeof(info));
    if (spa_format_audio_raw_parse(param, &info) >= 0 && info.rate > 0) {
        slot->engine.sample_rate = info.rate;
    }
}

static void on_spectrum_process(void *userdata) {
    struct spectrum_slot *slot = (struct spectrum_slot *)userdata;
    if (slot == NULL || slot->stream == NULL) {
        return;
    }

    struct pw_buffer *pw_buf = pw_stream_dequeue_buffer(slot->stream);
    if (pw_buf == NULL) {
        return;
    }

    int32_t woke = 0;
    bool active = atomic_load_explicit(&slot->active, memory_order_acquire);
    struct spa_buffer *buf = pw_buf->buffer;
    if (active && buf != NULL && buf->n_datas > 0) {
        const struct spa_data *d = &buf->datas[0];
        if (d->data != NULL && d->chunk != NULL && d->chunk->offset < d->maxsize) {
            uint32_t avail = d->maxsize - d->chunk->offset;
            uint32_t bytes = d->chunk->size < avail ? d->chunk->size : avail;
            size_t n_samples = bytes / sizeof(float);
            if (n_samples > 0) {
                const uint8_t *base = (const uint8_t *)d->data + d->chunk->offset;
                int64_t now = monotonic_ns();
                bool updated = false;
                if (((uintptr_t)base % _Alignof(float)) == 0) {
                    woke = spectrum_engine_feed(&slot->engine, (const float *)base, n_samples, now, &updated);
                } else {
                    float tmp[SPECTRUM_FFT_SIZE];
                    size_t done = 0;
                    while (done < n_samples) {
                        size_t chunk = (n_samples - done) < SPECTRUM_FFT_SIZE
                            ? (n_samples - done)
                            : SPECTRUM_FFT_SIZE;
                        memcpy(tmp, base + done * sizeof(float), chunk * sizeof(float));
                        bool chunk_updated = false;
                        if (spectrum_engine_feed(&slot->engine, tmp, chunk, now, &chunk_updated) != 0) {
                            woke = 1;
                        }
                        if (chunk_updated) {
                            updated = true;
                        }
                        done += chunk;
                    }
                }
                if (updated) {
                    publish_spectrum_bands(slot);
                }
            }
        }
    }
    pw_stream_queue_buffer(slot->stream, pw_buf);

    if (woke != 0) {
        wake(slot->owner);
    }
}

static const struct pw_stream_events g_spectrum_stream_events = {
    .version = PW_VERSION_STREAM_EVENTS,
    .state_changed = on_spectrum_state_changed,
    .param_changed = on_spectrum_param_changed,
    .process = on_spectrum_process,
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

    if (m->spectrum.stream != NULL) {
        atomic_store_explicit(&m->spectrum.active, false, memory_order_release);
        pw_stream_destroy(m->spectrum.stream);
        m->spectrum.stream = NULL;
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

static void destroy_spectrum_locked(struct bolts_pwmeter *m) {
    atomic_store_explicit(&m->spectrum.active, false, memory_order_release);
    if (m->spectrum.stream != NULL) {
        pw_stream_destroy(m->spectrum.stream);
        m->spectrum.stream = NULL;
    }
    atomic_store_explicit(&m->spectrum.node_id, 0, memory_order_relaxed);
    atomic_store_explicit(&m->spectrum.paused, false, memory_order_relaxed);
    for (size_t i = 0; i < SPECTRUM_BANDS; i++) {
        atomic_store_explicit(&m->spectrum.band_bits[i], 0, memory_order_relaxed);
    }
    spectrum_engine_init(&m->spectrum.engine, SPECTRUM_DEFAULT_RATE);
}

int32_t bolts_pwmeter_watch_spectrum(void *ctx, uint32_t node_id, int32_t is_sink, int32_t keep_awake) {
    struct bolts_pwmeter *m = (struct bolts_pwmeter *)ctx;
    if (m == NULL) {
        return 0;
    }

    pw_thread_loop_lock(m->loop);

    if (atomic_load_explicit(&m->spectrum.active, memory_order_relaxed)) {
        if (atomic_load_explicit(&m->spectrum.node_id, memory_order_relaxed) == node_id) {
            pw_thread_loop_unlock(m->loop);
            return 1;
        }
        destroy_spectrum_locked(m);
    }

    struct pw_properties *props = pw_properties_new(
        PW_KEY_NODE_NAME, "bolts-spectrum-meter",
        PW_KEY_MEDIA_TYPE, "Audio",
        PW_KEY_MEDIA_CATEGORY, "Capture",
        PW_KEY_MEDIA_ROLE, "Monitor",
        PW_KEY_STREAM_MONITOR, "true",
        PW_KEY_NODE_PASSIVE, keep_awake != 0 ? "false" : "true",
        PW_KEY_NODE_DONT_RECONNECT, "true",
        "node.dont-fallback", "true",
        "node.dont-move", "true",
        "state.restore-props", "false",
        "state.restore-target", "false",
        NULL);
    if (props == NULL) {
        pw_thread_loop_unlock(m->loop);
        return 0;
    }
    if (is_sink != 0) {
        pw_properties_set(props, PW_KEY_STREAM_CAPTURE_SINK, "true");
    }

    struct pw_stream *stream = pw_stream_new(m->core, "bolts-spectrum-meter", props);
    if (stream == NULL) {
        pw_thread_loop_unlock(m->loop);
        return 0;
    }

    m->spectrum.owner = m;
    m->spectrum.stream = stream;
    memset(&m->spectrum.listener, 0, sizeof(m->spectrum.listener));
    spectrum_engine_init(&m->spectrum.engine, SPECTRUM_DEFAULT_RATE);
    atomic_store_explicit(&m->spectrum.node_id, node_id, memory_order_relaxed);
    atomic_store_explicit(&m->spectrum.paused, false, memory_order_relaxed);
    for (size_t i = 0; i < SPECTRUM_BANDS; i++) {
        atomic_store_explicit(&m->spectrum.band_bits[i], 0, memory_order_relaxed);
    }
    atomic_store_explicit(&m->spectrum.active, true, memory_order_release);

    pw_stream_add_listener(stream, &m->spectrum.listener, &g_spectrum_stream_events, &m->spectrum);

    uint8_t pod_buf[256];
    struct spa_pod_builder builder = SPA_POD_BUILDER_INIT(pod_buf, sizeof(pod_buf));
    struct spa_audio_info_raw info;
    memset(&info, 0, sizeof(info));
    info.format = SPA_AUDIO_FORMAT_F32;
    info.channels = 1;
    info.rate = SPECTRUM_DEFAULT_RATE;

    const struct spa_pod *params[1];
    params[0] = spa_format_audio_raw_build(&builder, SPA_PARAM_EnumFormat, &info);
    if (params[0] == NULL) {
        destroy_spectrum_locked(m);
        pw_thread_loop_unlock(m->loop);
        return 0;
    }

    enum pw_stream_flags flags =
        (enum pw_stream_flags)(PW_STREAM_FLAG_MAP_BUFFERS | PW_STREAM_FLAG_AUTOCONNECT);
    int res = pw_stream_connect(stream, PW_DIRECTION_INPUT, node_id, flags, params, 1);
    if (res < 0) {
        destroy_spectrum_locked(m);
        pw_thread_loop_unlock(m->loop);
        return 0;
    }

    pw_thread_loop_unlock(m->loop);
    return 1;
}

int32_t bolts_pwmeter_unwatch_spectrum(void *ctx) {
    struct bolts_pwmeter *m = (struct bolts_pwmeter *)ctx;
    if (m == NULL) {
        return 0;
    }

    pw_thread_loop_lock(m->loop);
    bool was_active = atomic_load_explicit(&m->spectrum.active, memory_order_relaxed);
    if (was_active) {
        destroy_spectrum_locked(m);
    }
    pw_thread_loop_unlock(m->loop);
    return was_active ? 1 : 0;
}

int32_t bolts_pwmeter_read_spectrum(void *ctx, float *out_bands, int32_t max_n) {
    struct bolts_pwmeter *m = (struct bolts_pwmeter *)ctx;
    if (m == NULL) {
        return 0;
    }

    uint64_t drained = 0;
    ssize_t rd = read(m->wake_fd, &drained, sizeof(drained));
    (void)rd;

    if (out_bands == NULL || max_n <= 0) {
        return 0;
    }
    if (!atomic_load_explicit(&m->spectrum.active, memory_order_acquire)) {
        return 0;
    }

    int32_t count = max_n < SPECTRUM_BANDS ? max_n : SPECTRUM_BANDS;
    for (int32_t i = 0; i < count; i++) {
        uint32_t bits = atomic_load_explicit(&m->spectrum.band_bits[i], memory_order_acquire);
        out_bands[i] = clamp_peak(bits_to_f32(bits));
    }
    return count;
}

void bolts_pwmeter_read_both(
    void *ctx,
    uint32_t *out_ids,
    float *out_peaks,
    int32_t max_peaks,
    int32_t *out_counts,
    float *out_bands,
    int32_t max_bands
) {
    if (out_counts == NULL) {
        return;
    }
    out_counts[0] = 0;
    out_counts[1] = 0;
    struct bolts_pwmeter *m = (struct bolts_pwmeter *)ctx;
    if (m == NULL) {
        return;
    }

    uint64_t drained = 0;
    ssize_t rd = read(m->wake_fd, &drained, sizeof(drained));
    (void)rd;

    if (out_ids != NULL && out_peaks != NULL && max_peaks > 0) {
        int32_t count = 0;
        for (size_t i = 0; i < MAX_PEAK_STREAMS && count < max_peaks; i++) {
            if (atomic_load_explicit(&m->slots[i].active, memory_order_acquire)) {
                out_ids[count] = atomic_load_explicit(&m->slots[i].node_id, memory_order_relaxed);
                out_peaks[count] = clamp_peak(bits_to_f32(atomic_load_explicit(&m->slots[i].peak_bits, memory_order_acquire)));
                count++;
            }
        }
        out_counts[0] = count;
    }

    if (out_bands != NULL && max_bands > 0 && atomic_load_explicit(&m->spectrum.active, memory_order_acquire)) {
        int32_t count = max_bands < SPECTRUM_BANDS ? max_bands : SPECTRUM_BANDS;
        for (int32_t i = 0; i < count; i++) {
            uint32_t bits = atomic_load_explicit(&m->spectrum.band_bits[i], memory_order_acquire);
            out_bands[i] = clamp_peak(bits_to_f32(bits));
        }
        out_counts[1] = count;
    }
}
