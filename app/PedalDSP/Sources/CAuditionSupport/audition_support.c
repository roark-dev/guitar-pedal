#include "audition_support.h"

#include <math.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

/* Floats travel through atomics as their bit pattern (atomic float is not guaranteed
 * lock-free everywhere; uint32 is). */
static inline uint32_t f2u(float f) { uint32_t u; memcpy(&u, &f, 4); return u; }
static inline float u2f(uint32_t u) { float f; memcpy(&f, &u, 4); return f; }

struct aud_state {
    btp_engine* engine;
    int max_frames;
    float* scratch;              /* input block handed to the engine */

    /* clip */
    float* clip;
    int clip_frames;
    atomic_int clip_pos;

    /* live-input ring (SPSC): producer = input thread, consumer = output thread */
    float* ring;
    uint32_t ring_mask;          /* capacity - 1 */
    atomic_uint_fast32_t ring_write;
    atomic_uint_fast32_t ring_read;
    atomic_int ring_primed;      /* consumer waits for `prefill` frames after (re)start */
    uint32_t prefill;
    double resample_phase;       /* producer-only state for ratio != 1 */
    float resample_last;
    atomic_int underruns;
    atomic_int overruns;

    /* control */
    atomic_int mode;
    atomic_int muted;
    atomic_int loading;
    atomic_uint_fast32_t in_gain;
    atomic_uint_fast32_t out_gain;

    /* meters */
    atomic_uint_fast32_t peak_in;
    atomic_uint_fast32_t peak_out;
    atomic_llong frames_rendered;
    atomic_int last_render_frames;
};

static uint32_t next_pow2(uint32_t v) {
    uint32_t p = 1;
    while (p < v) p <<= 1;
    return p;
}

aud_state* aud_create(btp_engine* engine, int max_frames, int ring_frames) {
    if (!engine || max_frames <= 0) return NULL;
    aud_state* s = (aud_state*)calloc(1, sizeof(aud_state));
    if (!s) return NULL;
    s->engine = engine;
    s->max_frames = max_frames;
    s->scratch = (float*)calloc((size_t)max_frames, sizeof(float));
    uint32_t cap = next_pow2(ring_frames < 1024 ? 1024 : (uint32_t)ring_frames);
    s->ring = (float*)calloc(cap, sizeof(float));
    s->ring_mask = cap - 1;
    s->prefill = cap / 8;        /* e.g. 24576-frame ring → ~64 ms cushion at 48 kHz */
    if (!s->scratch || !s->ring) { aud_destroy(s); return NULL; }
    atomic_init(&s->clip_pos, 0);
    atomic_init(&s->ring_write, 0);
    atomic_init(&s->ring_read, 0);
    atomic_init(&s->ring_primed, 0);
    atomic_init(&s->underruns, 0);
    atomic_init(&s->overruns, 0);
    atomic_init(&s->mode, AUD_INPUT_CLIP);
    atomic_init(&s->muted, 0);
    atomic_init(&s->loading, 0);
    atomic_init(&s->in_gain, f2u(1.0f));
    atomic_init(&s->out_gain, f2u(1.0f));
    atomic_init(&s->peak_in, f2u(0.0f));
    atomic_init(&s->peak_out, f2u(0.0f));
    atomic_init(&s->frames_rendered, 0);
    atomic_init(&s->last_render_frames, 0);
    return s;
}

void aud_destroy(aud_state* s) {
    if (!s) return;
    free(s->scratch);
    free(s->clip);
    free(s->ring);
    free(s);
}

void aud_set_clip(aud_state* s, const float* samples, int frames) {
    if (!s) return;
    free(s->clip);
    s->clip = NULL;
    s->clip_frames = 0;
    if (samples && frames > 0) {
        s->clip = (float*)malloc((size_t)frames * sizeof(float));
        if (s->clip) {
            memcpy(s->clip, samples, (size_t)frames * sizeof(float));
            s->clip_frames = frames;
        }
    }
    atomic_store(&s->clip_pos, 0);
}

int aud_clip_frames(const aud_state* s) { return s ? s->clip_frames : 0; }

void aud_set_input(aud_state* s, int mode) {
    if (!s) return;
    if (mode != AUD_INPUT_CLIP && mode != AUD_INPUT_LIVE) mode = AUD_INPUT_SILENCE;
    if (mode == AUD_INPUT_LIVE && atomic_load(&s->mode) != AUD_INPUT_LIVE) {
        /* fresh start of the ring: drop whatever is queued, re-arm the cushion */
        atomic_store(&s->ring_primed, 0);
        atomic_store(&s->ring_read, atomic_load(&s->ring_write));
    }
    atomic_store(&s->mode, mode);
}

int aud_input(const aud_state* s) { return s ? atomic_load(&s->mode) : AUD_INPUT_SILENCE; }
void aud_set_input_gain(aud_state* s, float g) { if (s) atomic_store(&s->in_gain, f2u(g)); }
void aud_set_output_gain(aud_state* s, float g) { if (s) atomic_store(&s->out_gain, f2u(g)); }
void aud_set_muted(aud_state* s, int m) { if (s) atomic_store(&s->muted, m ? 1 : 0); }
void aud_set_loading(aud_state* s, int l) { if (s) atomic_store(&s->loading, l ? 1 : 0); }
int  aud_is_loading(const aud_state* s) { return s ? atomic_load(&((aud_state*)s)->loading) : 0; }

/* ---- producer (input thread) ------------------------------------------------------ */

static inline void ring_push(aud_state* s, float v) {
    uint_fast32_t w = atomic_load_explicit(&s->ring_write, memory_order_relaxed);
    uint_fast32_t r = atomic_load_explicit(&s->ring_read, memory_order_acquire);
    if ((uint32_t)(w - r) > s->ring_mask) {           /* full: drop the oldest */
        atomic_store_explicit(&s->ring_read, r + 1, memory_order_release);
        atomic_fetch_add_explicit(&s->overruns, 1, memory_order_relaxed);
    }
    s->ring[(uint32_t)w & s->ring_mask] = v;
    atomic_store_explicit(&s->ring_write, w + 1, memory_order_release);
}

/* Mono sample i of a planar or interleaved multi-channel buffer. */
static inline float mono_at(const float* const* chans, const float* inter, int nch, float inv, int i) {
    float m = 0.f;
    if (chans) { for (int c = 0; c < nch; c++) m += chans[c][i]; }
    else       { for (int c = 0; c < nch; c++) m += inter[i * nch + c]; }
    return m * inv;
}

static void push_input(aud_state* s, const float* const* chans, const float* inter, int nch, int frames, double ratio) {
    if (!s || (!chans && !inter) || nch <= 0 || frames <= 0) return;
    if (atomic_load_explicit(&s->mode, memory_order_relaxed) != AUD_INPUT_LIVE) return;
    const float inv = 1.0f / (float)nch;
    if (ratio <= 0.0) ratio = 1.0;
    if (fabs(ratio - 1.0) < 1e-6) {
        for (int i = 0; i < frames; i++) ring_push(s, mono_at(chans, inter, nch, inv, i));
    } else {
        /* linear interpolation: emit one output sample every `ratio` input samples */
        double phase = s->resample_phase;
        float last = s->resample_last;
        for (int i = 0; i < frames; i++) {
            const float m = mono_at(chans, inter, nch, inv, i);
            while (phase < 1.0) {
                ring_push(s, last + (m - last) * (float)phase);
                phase += ratio;
            }
            phase -= 1.0;
            last = m;
        }
        s->resample_phase = phase;
        s->resample_last = last;
    }
    if (!atomic_load_explicit(&s->ring_primed, memory_order_relaxed)) {
        uint_fast32_t w = atomic_load_explicit(&s->ring_write, memory_order_relaxed);
        uint_fast32_t r = atomic_load_explicit(&s->ring_read, memory_order_relaxed);
        if ((uint32_t)(w - r) >= s->prefill) atomic_store_explicit(&s->ring_primed, 1, memory_order_release);
    }
}

void aud_push_input_planar(aud_state* s, const float* const* chans, int nch, int frames, double ratio) {
    push_input(s, chans, NULL, nch, frames, ratio);
}

void aud_push_input_interleaved(aud_state* s, const float* data, int nch, int frames, double ratio) {
    push_input(s, NULL, data, nch, frames, ratio);
}

/* ---- consumer (output thread) ----------------------------------------------------- */

static void fill_input(aud_state* s, float* in, int frames) {
    const int mode = atomic_load_explicit(&s->mode, memory_order_relaxed);
    if (mode == AUD_INPUT_CLIP && s->clip && s->clip_frames > 0) {
        int pos = atomic_load_explicit(&s->clip_pos, memory_order_relaxed);
        for (int i = 0; i < frames; i++) {
            in[i] = s->clip[pos];
            if (++pos >= s->clip_frames) pos = 0;
        }
        atomic_store_explicit(&s->clip_pos, pos, memory_order_relaxed);
        return;
    }
    if (mode == AUD_INPUT_LIVE) {
        if (!atomic_load_explicit(&s->ring_primed, memory_order_acquire)) {
            memset(in, 0, (size_t)frames * sizeof(float));
            return;
        }
        uint_fast32_t r = atomic_load_explicit(&s->ring_read, memory_order_relaxed);
        uint_fast32_t w = atomic_load_explicit(&s->ring_write, memory_order_acquire);
        uint32_t avail = (uint32_t)(w - r);
        int n = avail < (uint32_t)frames ? (int)avail : frames;
        for (int i = 0; i < n; i++) in[i] = s->ring[(uint32_t)(r + (uint_fast32_t)i) & s->ring_mask];
        atomic_store_explicit(&s->ring_read, r + (uint_fast32_t)n, memory_order_release);
        if (n < frames) {
            memset(in + n, 0, (size_t)(frames - n) * sizeof(float));
            atomic_fetch_add_explicit(&s->underruns, 1, memory_order_relaxed);
            atomic_store_explicit(&s->ring_primed, 0, memory_order_release);  /* rebuild the cushion */
        }
        return;
    }
    memset(in, 0, (size_t)frames * sizeof(float));
}

static inline void update_peak(atomic_uint_fast32_t* slot, float peak) {
    float cur = u2f((uint32_t)atomic_load_explicit(slot, memory_order_relaxed));
    if (peak > cur) atomic_store_explicit(slot, f2u(peak), memory_order_relaxed);
}

void aud_render(aud_state* s, float* out, int frames) {
    if (!s || !out || frames <= 0) return;
    const float in_gain = u2f((uint32_t)atomic_load_explicit(&s->in_gain, memory_order_relaxed));
    const float out_gain = atomic_load_explicit(&s->muted, memory_order_relaxed)
        ? 0.f : u2f((uint32_t)atomic_load_explicit(&s->out_gain, memory_order_relaxed));
    int done = 0;
    float pin = 0.f, pout = 0.f;
    while (done < frames) {
        int n = frames - done;
        if (n > s->max_frames) n = s->max_frames;
        float* in = s->scratch;
        fill_input(s, in, n);
        for (int i = 0; i < n; i++) {
            in[i] *= in_gain;
            float a = fabsf(in[i]);
            if (a > pin) pin = a;
        }
        if (atomic_load(&s->loading)) {
            /* a load is being written on the control thread: pass dry, touch nothing */
            memcpy(out + done, in, (size_t)n * sizeof(float));
        } else {
            btp_engine_process(s->engine, in, out + done, n);
        }
        for (int i = 0; i < n; i++) {
            float v = out[done + i] * out_gain;
            /* keep the host's speakers safe from a misbehaving graph */
            if (v > 2.f) v = 2.f; else if (v < -2.f) v = -2.f;
            if (v != v) v = 0.f;   /* NaN guard */
            out[done + i] = v;
            float a = fabsf(v);
            if (a > pout) pout = a;
        }
        done += n;
    }
    update_peak(&s->peak_in, pin);
    update_peak(&s->peak_out, pout);
    atomic_store_explicit(&s->last_render_frames, frames, memory_order_relaxed);
    /* release: a control thread that reads this counter (acquire) afterwards sees every
     * engine write this render made — the handover edge the load guard relies on. */
    atomic_fetch_add_explicit(&s->frames_rendered, frames, memory_order_release);
}

void aud_render_planar(aud_state* s, float* const* chans, int nch, int frames) {
    if (!s || !chans || nch <= 0 || frames <= 0) return;
    aud_render(s, chans[0], frames);
    for (int c = 1; c < nch; c++) memcpy(chans[c], chans[0], (size_t)frames * sizeof(float));
}

float aud_take_peak_in(aud_state* s) {
    if (!s) return 0.f;
    return u2f((uint32_t)atomic_exchange_explicit(&s->peak_in, f2u(0.f), memory_order_relaxed));
}

float aud_take_peak_out(aud_state* s) {
    if (!s) return 0.f;
    return u2f((uint32_t)atomic_exchange_explicit(&s->peak_out, f2u(0.f), memory_order_relaxed));
}

long long aud_frames_rendered(const aud_state* s) {
    return s ? atomic_load_explicit(&((aud_state*)s)->frames_rendered, memory_order_acquire) : 0;
}
int aud_clip_position(const aud_state* s) { return s ? atomic_load(&((aud_state*)s)->clip_pos) : 0; }
int aud_last_render_frames(const aud_state* s) { return s ? atomic_load(&((aud_state*)s)->last_render_frames) : 0; }
int aud_ring_underruns(const aud_state* s) { return s ? atomic_load(&((aud_state*)s)->underruns) : 0; }
int aud_ring_overruns(const aud_state* s) { return s ? atomic_load(&((aud_state*)s)->overruns) : 0; }
int aud_ring_available(const aud_state* s) {
    if (!s) return 0;
    uint_fast32_t w = atomic_load(&((aud_state*)s)->ring_write);
    uint_fast32_t r = atomic_load(&((aud_state*)s)->ring_read);
    return (int)(uint32_t)(w - r);
}
