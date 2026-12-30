/* Real-time glue between the app's audio callbacks and the firmware's host DSP engine.
 *
 * Everything the audio render threads touch lives here, in C, so the Swift side never
 * runs on the real-time thread: the AVAudioSourceNode render block calls aud_render(),
 * the AVAudioSinkNode (live input) calls aud_push_input_planar(). Both are allocation-
 * and lock-free; control-thread calls communicate through C11 atomics.
 *
 * Input sources: the bundled dry clip (looped), live input through a single-producer /
 * single-consumer ring buffer, or silence.
 */
#ifndef AUDITION_SUPPORT_H
#define AUDITION_SUPPORT_H

#include <stddef.h>
#include "btp_dsp.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct aud_state aud_state;

enum {
    AUD_INPUT_CLIP = 0,
    AUD_INPUT_LIVE = 1,
    AUD_INPUT_SILENCE = 2
};

/* engine: the DSP engine to pull through (not owned). max_frames: the largest render
 * callback you expect (larger calls are processed in chunks). ring_frames: capacity of
 * the live-input ring (rounded up to a power of two); ~0.5 s is plenty. */
aud_state* aud_create(btp_engine* engine, int max_frames, int ring_frames);
void       aud_destroy(aud_state*);

/* Control thread. Copies the clip (mono float at the engine's sample rate). Only call
 * while rendering is stopped — it reallocates. */
void aud_set_clip(aud_state*, const float* samples, int frames);
int  aud_clip_frames(const aud_state*);

/* Control thread, atomic, safe while rendering. */
void aud_set_input(aud_state*, int mode);
int  aud_input(const aud_state*);
void aud_set_input_gain(aud_state*, float gain);
void aud_set_output_gain(aud_state*, float gain);
void aud_set_muted(aud_state*, int muted);
/* Handover guard for loads. While set, aud_render() passes the input straight through
 * (dry, like the pedal's fade-through-dry) and does NOT call the engine, so a load on
 * the control thread never overlaps a process() call. Set it around every
 * btp_engine_load_* call; keep the window short (the load itself, ~1 ms). The store is
 * sequentially consistent, so the render thread sees the finished load. */
void aud_set_loading(aud_state*, int loading);
int  aud_is_loading(const aud_state*);

/* Input render thread (live input). `chans` are planar float channels (AVAudioPCMBuffer
 * floatChannelData); they are averaged to mono. ratio = input_rate / engine_rate; 1.0
 * means no resampling, otherwise linear interpolation. */
void aud_push_input_planar(aud_state*, const float* const* chans, int nch, int frames, double ratio);
/* Same for an interleaved buffer (frame-major, `nch` samples per frame). */
void aud_push_input_interleaved(aud_state*, const float* data, int nch, int frames, double ratio);

/* Output render thread. Fills `frames` mono samples. */
void aud_render(aud_state*, float* out, int frames);
/* Same, writing the mono result into every one of `nch` planar channels. */
void aud_render_planar(aud_state*, float* const* chans, int nch, int frames);

/* Meters and counters (atomic). Peaks are the maximum since the previous read. */
float     aud_take_peak_in(aud_state*);
float     aud_take_peak_out(aud_state*);
long long aud_frames_rendered(const aud_state*);
/* Size of the most recent render callback (0 before the first). */
int       aud_last_render_frames(const aud_state*);
int       aud_clip_position(const aud_state*);
int       aud_ring_underruns(const aud_state*);
int       aud_ring_overruns(const aud_state*);
int       aud_ring_available(const aud_state*);

#ifdef __cplusplus
}
#endif
#endif /* AUDITION_SUPPORT_H */
