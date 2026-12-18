#ifndef POKETOP_H
#define POKETOP_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct PoketopEngine PoketopEngine;

enum {
    PO_SAMPLE_RATE    = 23810,
    PO_MAX_SECONDS    = 40,
    PO_POOL_SAMPLES   = 23810 * 40, /* 952,400 mono samples */
    PO_NUM_SLOTS      = 16,
    PO_MELODIC_SLOTS  = 8,          /* 0..7 */
    PO_DRUM_SLOTS     = 8,          /* 8..15 */
    PO_NUM_SLICES     = 16,
    PO_NUM_PATTERNS   = 16,
    PO_NUM_STEPS      = 16,
    PO_NUM_VOICES     = 4,
    PO_MAX_CHAIN      = 128,
    PO_SCOPE_LEN      = 64
};

typedef enum PO_Button {
    PO_PAD_1 = 0,
    PO_PAD_2 = 1,
    PO_PAD_3 = 2,
    PO_PAD_4 = 3,
    PO_PAD_5 = 4,
    PO_PAD_6 = 5,
    PO_PAD_7 = 6,
    PO_PAD_8 = 7,
    PO_PAD_9 = 8,
    PO_PAD_10 = 9,
    PO_PAD_11 = 10,
    PO_PAD_12 = 11,
    PO_PAD_13 = 12,
    PO_PAD_14 = 13,
    PO_PAD_15 = 14,
    PO_PAD_16 = 15,
    PO_BTN_SOUND = 16,
    PO_BTN_PATTERN = 17,
    PO_BTN_BPM = 18,
    PO_BTN_RECORD = 19,
    PO_BTN_FX = 20,
    PO_BTN_PLAY = 21,
    PO_BTN_WRITE = 22,
    PO_BTN_COUNT = 23
} PO_Button;

typedef enum PO_ParamMode {
    PO_MODE_TONE = 0,
    PO_MODE_FILTER = 1,
    PO_MODE_TRIM = 2
} PO_ParamMode;

typedef enum PO_ScaleMode {
    PO_SCALE_A_MINOR = 0,
    PO_SCALE_CHROMATIC = 1,
    PO_SCALE_C_MAJOR = 2,
    PO_SCALE_PENT_MINOR = 3
} PO_ScaleMode;

typedef enum PO_LatchMode {
    PO_LATCH_NONE = 0,
    PO_LATCH_SOUND = 1,
    PO_LATCH_PATTERN = 2,
    PO_LATCH_BPM = 3,
    PO_LATCH_RECORD = 4,
    PO_LATCH_FX = 5
} PO_LatchMode;

typedef struct PO_Snapshot {
    int32_t is_playing;
    int32_t is_writing;
    int32_t is_recording;
    int32_t want_mic;
    int32_t lofi_12bit;
    int32_t param_mode;
    int32_t scale_mode;
    int32_t active_slot;
    int32_t active_pad;
    int32_t active_pattern;
    int32_t current_step;
    int32_t active_fx;
    int32_t live_fx;
    int32_t master_volume;
    int32_t active_voices;
    int32_t chain_len;
    int32_t chain_pos;
    int32_t latch_mode;
    uint32_t held_buttons;
    uint32_t sample_version;

    float bpm;
    float swing;
    float knob_a;
    float knob_b;
    float used_seconds;
    float total_seconds;
    float rec_seconds;
    float output_level;
    float mic_level;
    float kick_energy;
    float anim_phase;
    float beat_pulse;
    float trim_start;
    float trim_end;
    float playhead_norm;
    float slot_pitch;
    float slot_volume;
    float slot_cutoff;
    float slot_resonance;
    float slot_trim_start;
    float slot_trim_len;
    float _pad_f32;

    float slot_durations[16];
    float slice_starts[16];
    float slice_ends[16];
    float scope[64];

    uint8_t chain_patterns[16];
    uint8_t pad_leds[16];
    uint8_t btn_leds[8];
    uint8_t slot_has_audio[16];
    uint8_t slot_slice_count[16];
    uint8_t pattern_has_notes[16];
    uint8_t pattern_fx[16];
    uint8_t lcd_text[8];
    uint8_t lcd_sub[20];
    uint8_t slot_names[16][8];
    uint8_t step_grid[16][16];
} PO_Snapshot;

/* Lifecycle */
PoketopEngine *poketop_create(void);
void poketop_destroy(PoketopEngine *e);
void poketop_factory_reset(PoketopEngine *e);

/* Audio I/O (safe to call from real-time audio threads) */
void poketop_render(PoketopEngine *e, float *out_stereo, int32_t num_frames, int32_t host_sample_rate);
void poketop_push_mic(PoketopEngine *e, const float *mono_samples, int32_t num_samples, int32_t mic_sample_rate);

/* UI snapshot & waveform */
void poketop_snapshot(PoketopEngine *e, PO_Snapshot *out_snap);
int32_t poketop_get_slot_waveform(PoketopEngine *e, int32_t slot, float *out_mins, float *out_maxs, int32_t count);

/* Hardware controls */
void poketop_button(PoketopEngine *e, int32_t button, int32_t down);
void poketop_knob_set(PoketopEngine *e, int32_t knob_idx, float value);
void poketop_knob_delta(PoketopEngine *e, int32_t knob_idx, float delta);
void poketop_knob_reset(PoketopEngine *e, int32_t knob_idx);

/* Direct studio-deck controls */
void poketop_set_param_mode(PoketopEngine *e, int32_t mode);
void poketop_set_scale_mode(PoketopEngine *e, int32_t mode);
void poketop_set_lofi(PoketopEngine *e, int32_t enabled);
void poketop_set_bpm(PoketopEngine *e, float bpm);
void poketop_set_swing(PoketopEngine *e, float swing);
void poketop_set_master_volume(PoketopEngine *e, int32_t vol);
void poketop_select_slot(PoketopEngine *e, int32_t slot);
void poketop_select_pattern(PoketopEngine *e, int32_t pat);
void poketop_toggle_step(PoketopEngine *e, int32_t slot, int32_t step, int32_t pad);
void poketop_set_step_fx(PoketopEngine *e, int32_t step, int32_t fx);
void poketop_clear_pattern(PoketopEngine *e, int32_t pat);
void poketop_copy_pattern(PoketopEngine *e, int32_t src, int32_t dst);
void poketop_clear_chain(PoketopEngine *e);
void poketop_append_chain(PoketopEngine *e, int32_t pat);
void poketop_set_trim(PoketopEngine *e, float start_norm, float len_norm);
void poketop_auto_slice(PoketopEngine *e, int32_t slot, int32_t even_mode);
void poketop_clear_slot(PoketopEngine *e, int32_t slot);
void poketop_toggle_record(PoketopEngine *e, int32_t slot);
void poketop_set_live_fx(PoketopEngine *e, int32_t fx);
void poketop_trigger_pad(PoketopEngine *e, int32_t pad, int32_t down);
void poketop_clear_latch(PoketopEngine *e);

/* WAV import/export & project backup */
int32_t poketop_load_wav(PoketopEngine *e, int32_t slot, const uint8_t *data, int32_t len, const char *name);
int32_t poketop_export_wav(PoketopEngine *e, int32_t slot, uint8_t *out_buf, int32_t out_cap);
int32_t poketop_serialize(PoketopEngine *e, uint8_t *out_buf, int32_t out_cap);
int32_t poketop_deserialize(PoketopEngine *e, const uint8_t *data, int32_t len);

/* Metadata */
const char *poketop_fx_name(int32_t fx);
int32_t poketop_snapshot_size(void);

#ifdef __cplusplus
}
#endif

#endif /* POKETOP_H */
