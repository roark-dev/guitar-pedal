/* BT-Pedal host DSP library — C99 interface over the pedal's graph engine so
 * the iPhone/Mac app can audition built-in and custom effects before the
 * hardware exists. Same code as the Seed3 firmware (firmware/seed3/core), same
 * semantics: default knob map on load, knob curves, tap tempo, bypass = dry,
 * 5 ms fades on slot switch / on-off / bypass.
 *
 * Loading while process() is being called from another thread fades the slot
 * through dry over 5 ms and swaps on the audio thread (pedal behaviour);
 * loading while nothing is playing takes effect immediately, so an offline
 * render is bit-identical to the firmware's own graph instance.
 *
 * Threading: btp_engine_process() is real-time safe (no allocation, no locks).
 * All other calls are "control thread" calls; they may run concurrently with
 * process() — the engine double-buffers each slot and hands over with a flag,
 * exactly like the pedal's main loop / audio interrupt. Do not call two
 * control functions on the same engine concurrently with each other.
 *
 * Return codes: 0 = ok, BTP_ERR_ARG = bad argument (slot/knob/id/param out of
 * range), BTP_ERR_GRAPH = the graph failed validation (err holds
 * "GRAPH <reason> [detail]", the same text the pedal sends after "ERR "),
 * BTP_ERR_BUSY = a previous load on that slot has not been picked up by
 * process() yet (only when process() is running on another thread and you
 * load twice within ~5 ms; retry).
 */
#ifndef BTP_DSP_H
#define BTP_DSP_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define BTP_OK 0
#define BTP_ERR_ARG 1
#define BTP_ERR_GRAPH 2
#define BTP_ERR_BUSY 3

#define BTP_NUM_SLOTS 2
#define BTP_NUM_KNOBS 4
#define BTP_BLOCK 48 /* internal block; control-rate signals advance per block */

typedef struct btp_engine btp_engine;

const char* btp_dsp_version(void);

/* sample_rate: the pedal runs 48000; other rates work (filters/delays scale).
 * max_block: largest `frames` you will pass to process(); any size is
 * accepted, it is processed internally in blocks of <= BTP_BLOCK. */
btp_engine* btp_engine_create(float sample_rate, int max_block);
void        btp_engine_destroy(btp_engine*);

/* Built-ins: 0 = None (empties the slot), 1 Delay, 2 Tremolo, 3 Reverb,
 * 4 Overdrive, 5 Chorus (the firmware's FXLIST ids). Returns 0 ok. */
int btp_engine_load_builtin(btp_engine*, int slot, int fx_id);

/* Load a custom graph (EFFECT_GRAPH.md JSON, <= 4096 bytes) into a slot.
 * 0 ok; else nonzero and err = "GRAPH PARSE at-12" etc. */
int btp_engine_load_graph(btp_engine*, int slot, const char* json, size_t len, char* err, size_t err_len);

/* Validate without loading. On success *cost and *budget are filled (a graph
 * is accepted when cost <= budget). On failure err is filled as above. */
int btp_engine_graph_cost(const char* json, size_t len, int* cost, int* budget, char* err, size_t err_len);

void btp_engine_set_on(btp_engine*, int slot, int on);
void btp_engine_set_bypass(btp_engine*, int bypass);
/* knob 0..4, value 0..1000: applied at once to the mapped parameter (no
 * smoothing: the app sends clean values). Knobs that were never set leave
 * their parameters at the graph's defaults. knob 4 is the expression pedal
 * (protocol knob 5, v1.1); setting it counts as "plugged in". */
void btp_engine_set_knob(btp_engine*, int knob, int value);
/* Map a knob to (slot, param); slot -1 unassigns. Returns 0 ok, BTP_ERR_ARG
 * if the slot or param index does not exist. Loading an effect re-applies the
 * pedal's default map (one slot loaded: knobs 1..4 = its params 0..3; both
 * loaded: knobs 1..3 = A params 0..2, knob 4 = B param 0). */
int btp_engine_set_map(btp_engine*, int knob, int slot, int param);
/* Tap tempo in ms, 100..2000 (clamped); 0 = none (no change). Drives the
 * "tempo" param of every loaded graph that declares one. */
void btp_engine_set_tempo_ms(btp_engine*, int ms);

int btp_engine_param_count(btp_engine*, int slot);
/* Writes the param's protocol name ("Time"); returns its length, or -1. */
int btp_engine_param_name(btp_engine*, int slot, int idx, char* out, size_t out_len);

/* Mono float -1..1, in and out must not alias, frames <= max_block. */
void btp_engine_process(btp_engine*, const float* in, float* out, int frames);

/* ---- Additions (not in the original contract; safe to ignore) ---------- */
/* Unit token of a param ("ms", "Hz", "%", "none"); returns length or -1. */
int btp_engine_param_unit(btp_engine*, int slot, int idx, char* out, size_t out_len);
/* Current value of a param, normalized 0..1 (-1 if absent). */
float btp_engine_param_value(btp_engine*, int slot, int idx);
/* The value formatted as the OLED shows it ("350ms", "2.4kHz", "Tri"). */
int btp_engine_param_display(btp_engine*, int slot, int idx, char* out, size_t out_len);
/* Name of the effect in a slot ("Delay", "None", custom graph name). */
int btp_engine_slot_name(btp_engine*, int slot, char* out, size_t out_len);
/* Current map of a knob (0..4): returns 0 and fills slot/param (-1 = unassigned). */
int btp_engine_get_map(btp_engine*, int knob, int* slot, int* param);
/* v1.1: the expression pedal (knob 4) as the jack would see it: 1 = plugged.
 * Unplugged, knob 4 is never applied to its parameter. */
void btp_engine_set_expression_plugged(btp_engine*, int plugged);
/* Name of a built-in id (0..9 since v1.1); returns length or -1 if no such id. */
int btp_dsp_builtin_name(int fx_id, char* out, size_t out_len);
/* The per-slot cost budget PRIMS reports. */
int btp_dsp_budget(void);

#ifdef __cplusplus
}
#endif
#endif /* BTP_DSP_H */
