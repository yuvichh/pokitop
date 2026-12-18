package poketop_engine

import "core:sync"

SAMPLE_RATE   :: 23810
MAX_SECONDS   :: 40
POOL_SAMPLES  :: SAMPLE_RATE * MAX_SECONDS // 952,400 mono samples
NUM_SLOTS     :: 16
MELODIC_SLOTS :: 8
DRUM_SLOTS    :: 8
NUM_SLICES    :: 16
NUM_PATTERNS  :: 16
NUM_STEPS     :: 16
NUM_VOICES    :: 4
MAX_CHAIN     :: 128
SCOPE_LEN     :: 64
FX_BUF_LEN    :: 131072 // power of 2 (~2.73s at 48 kHz)
FX_BUF_MASK   :: FX_BUF_LEN - 1
MIC_RING_LEN  :: 32768
MIC_RING_MASK :: MIC_RING_LEN - 1

SNAPSHOT_MAGIC   :: u32(0x504F3333) // 'PO33'
SNAPSHOT_VERSION :: u32(1)

Button :: enum i32 {
	Pad_1   = 0,
	Pad_2   = 1,
	Pad_3   = 2,
	Pad_4   = 3,
	Pad_5   = 4,
	Pad_6   = 5,
	Pad_7   = 6,
	Pad_8   = 7,
	Pad_9   = 8,
	Pad_10  = 9,
	Pad_11  = 10,
	Pad_12  = 11,
	Pad_13  = 12,
	Pad_14  = 13,
	Pad_15  = 14,
	Pad_16  = 15,
	Sound   = 16,
	Pattern = 17,
	BPM     = 18,
	Record  = 19,
	FX      = 20,
	Play    = 21,
	Write   = 22,
	Count   = 23,
}

Param_Mode :: enum i32 {
	Tone   = 0, // A = pitch, B = volume
	Filter = 1, // A = cutoff (LP/BYP/HP), B = resonance
	Trim   = 2, // A = start, B = length
}

Scale_Mode :: enum i32 {
	A_Minor    = 0,
	Chromatic  = 1,
	C_Major    = 2,
	Pent_Minor = 3,
}

Latch_Mode :: enum i32 {
	None    = 0,
	Sound   = 1,
	Pattern = 2,
	BPM     = 3,
	Record  = 4,
	FX      = 5,
}

// Root (0 semitones) lives on Pad 5 (index 4), matching the PO-33 K.O! guide.
SCALE_TABLES := [4][16]f32{
	// A minor (D3..E5, A3 on pad 5)
	{-7, -5, -4, -2, 0, 2, 3, 5, 7, 8, 10, 12, 14, 15, 17, 19},
	// Chromatic
	{-4, -3, -2, -1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11},
	// C major (F3..G5, C4 on pad 5)
	{-7, -5, -3, -1, 0, 2, 4, 5, 7, 9, 11, 12, 14, 16, 17, 19},
	// A minor pentatonic
	{-9, -7, -5, -2, 0, 3, 5, 7, 10, 12, 15, 17, 19, 22, 24, 27},
}

FX_NAMES := [17]cstring{
	"DRY",
	"LOOP 16",
	"LOOP 12",
	"LOOP SHORT",
	"LOOP TINY",
	"UNISON",
	"UNISON LOW",
	"OCTAVE UP",
	"OCTAVE DN",
	"STUTTER 4",
	"STUTTER 3",
	"SCRATCH",
	"SCRATCH HI",
	"6/8 QUANT",
	"RETRIGGER",
	"REVERSE",
	"NO EFFECT",
}

Slice :: struct {
	offset:    i32, // offset relative to slot.offset in samples
	length:    i32, // length in samples (0 = unused)
	pitch:     f32, // 0..1 (0.5 = 0 st)
	volume:    f32, // 0..1 (default 0.8)
	cutoff:    f32, // 0..1 (0.5 = bypass)
	resonance: f32, // 0..1 (default 0.1)
}

Sound_Slot :: struct {
	offset:      i32, // index into engine.sample_pool
	length:      i32, // total samples allocated in pool (0 = empty)
	is_drum:     bool,
	slice_count: i32,
	// Melodic parameters (drum slots use per-slice params, with slot fields mirroring/defaulting)
	pitch:       f32, // 0..1 (0.5 = 0 st, +-12 st)
	volume:      f32, // 0..1
	cutoff:      f32, // 0..1 (0.5 = bypass)
	resonance:   f32, // 0..1
	trim_start:  f32, // 0..1
	trim_len:    f32, // 0..1 (fraction of remaining length)
	slices:      [NUM_SLICES]Slice,
	name:        [8]u8,
	last_pad:    i32,
}

PLOCK_PITCH  :: u8(1 << 0)
PLOCK_VOL    :: u8(1 << 1)
PLOCK_CUTOFF :: u8(1 << 2)
PLOCK_RES    :: u8(1 << 3)
PLOCK_START  :: u8(1 << 4)
PLOCK_LEN    :: u8(1 << 5)

Step_Note :: struct {
	active:     u8,
	pad:        u8, // 0..15 note or slice
	plock_mask: u8,
	_pad:       u8,
	pitch:      f32,
	volume:     f32,
	cutoff:     f32,
	resonance:  f32,
	trim_start: f32,
	trim_len:   f32,
}

Pattern :: struct {
	notes: [NUM_SLOTS][NUM_STEPS]Step_Note,
	fx:    [NUM_STEPS]u8, // 0 = none, 1..15 = recorded FX
}

// TPT State-Variable Filter (Zavalishin)
SVF :: struct {
	ic1eq: f32,
	ic2eq: f32,
}

Voice :: struct {
	active:     bool,
	age:        u64,
	slot:       i32,
	pad:        i32,
	pos:        f64, // absolute sample index inside sample_pool
	start_pos:  f64,
	end_pos:    f64,
	rate:       f64, // internal samples per host frame
	volume:     f32,
	cutoff:     f32,
	resonance:  f32,
	env:        f32, // quick click-free attack/release envelope
	releasing:  bool,
	svf:        SVF,
	reverse:    bool,
}

FX_State :: struct {
	ring:         [FX_BUF_LEN]f32,
	write_idx:    i32,
	last_fx:      i32,
	phase:        f64,
	grain_phase:  f64,
	grain_phase2: f64,
	loop_start:   i32,
	loop_pos:     f64,
	loop_len:     i32,
	rev_anchor:   i32,
	rev_pos:      f64,
	scratch_pos:  f64,
	scratch_vel:  f64,
}

Engine :: struct {
	mu:              sync.Mutex,

	// Sample pool (40 seconds @ 23,810 Hz)
	sample_pool:     [POOL_SAMPLES]f32,
	pool_used:       i32,
	slots:           [NUM_SLOTS]Sound_Slot,
	sample_version:  u32,

	// Patterns & chain
	patterns:        [NUM_PATTERNS]Pattern,
	chain:           [MAX_CHAIN]u8,
	chain_len:       i32,
	chain_pos:       i32,
	chain_building:  bool,

	// Transport & modes
	is_playing:      bool,
	is_writing:      bool,
	is_recording:    bool,
	rec_slot:        i32,
	rec_start_off:   i32,
	rec_written:     i32,
	rec_resample_ph: f64,
	rec_latched:     bool,

	lofi_12bit:      bool,
	param_mode:      Param_Mode,
	scale_mode:      Scale_Mode,
	latch_mode:      Latch_Mode,
	active_slot:     i32,
	active_pattern:  i32,
	current_step:    i32,
	step_phase:      f64, // frames elapsed in current 16th-note step
	step_triggered:  bool,
	bpm:             f32,
	swing:           f32, // 0..1
	master_volume:   i32, // 1..16
	bpm_preset_idx:  i32, // 0=80, 1=120, 2=140

	// Input tracking
	held_buttons:    u32,
	combo_used:      bool, // tracks whether a held modifier was combined with another button
	live_fx:         i32,  // 0..16 held punch-in FX
	deck_fx:         i32,  // 0..16 held studio-deck FX
	active_fx:       i32,  // effective FX currently running

	// Voices & FX
	voices:          [NUM_VOICES]Voice,
	voice_counter:   u64,
	fx_state:        FX_State,
	last_host_sr:    i32,

	// Mic ring buffer (written by capture thread, drained in render/lock)
	mic_ring:        [MIC_RING_LEN]f32,
	mic_write:       u32,
	mic_read:        u32,
	mic_sr:          i32,
	mic_level:       f32,

	// Metering & animation
	output_level:    f32,
	kick_energy:     f32,
	kick_lp:         f32,
	anim_phase:      f32,
	beat_pulse:      f32,
	scope:           [SCOPE_LEN]f32,
	scope_idx:       i32,
	scope_decim:     i32,

	// Transient LCD toast message
	toast_timer:     f32,
	toast_text:      [8]u8,
	toast_sub:       [20]u8,
}

// Must match PO_Snapshot in engine/include/poketop.h identically!
Snapshot :: struct {
	is_playing:        i32,
	is_writing:        i32,
	is_recording:      i32,
	want_mic:          i32,
	lofi_12bit:        i32,
	param_mode:        i32,
	scale_mode:        i32,
	active_slot:       i32,
	active_pad:        i32,
	active_pattern:    i32,
	current_step:      i32,
	active_fx:         i32,
	live_fx:           i32,
	master_volume:     i32,
	active_voices:     i32,
	chain_len:         i32,
	chain_pos:         i32,
	latch_mode:        i32,
	held_buttons:      u32,
	sample_version:    u32,

	bpm:               f32,
	swing:             f32,
	knob_a:            f32,
	knob_b:            f32,
	used_seconds:      f32,
	total_seconds:     f32,
	rec_seconds:       f32,
	output_level:      f32,
	mic_level:         f32,
	kick_energy:       f32,
	anim_phase:        f32,
	beat_pulse:        f32,
	trim_start:        f32,
	trim_end:          f32,
	playhead_norm:     f32,
	slot_pitch:        f32,
	slot_volume:       f32,
	slot_cutoff:       f32,
	slot_resonance:    f32,
	slot_trim_start:   f32,
	slot_trim_len:     f32,
	_pad_f32:          f32,

	slot_durations:    [16]f32,
	slice_starts:      [16]f32,
	slice_ends:        [16]f32,
	scope:             [64]f32,

	chain_patterns:    [16]u8,
	pad_leds:          [16]u8,
	btn_leds:          [8]u8,
	slot_has_audio:    [16]u8,
	slot_slice_count:  [16]u8,
	pattern_has_notes: [16]u8,
	pattern_fx:        [16]u8,
	lcd_text:          [8]u8,
	lcd_sub:           [20]u8,
	slot_names:        [16][8]u8,
	step_grid:         [16][16]u8,
}

set_cstr_buf :: proc "contextless" (dst: []u8, s: string) {
	n := len(s)
	if n >= len(dst) {
		n = len(dst) - 1
	}
	for i in 0 ..< n {
		dst[i] = s[i]
	}
	for i in n ..< len(dst) {
		dst[i] = 0
	}
}

clamp_f32 :: proc "contextless" (x, lo, hi: f32) -> f32 {
	if x < lo {return lo}
	if x > hi {return hi}
	return x
}

clamp_f64 :: proc "contextless" (x, lo, hi: f64) -> f64 {
	if x < lo {return lo}
	if x > hi {return hi}
	return x
}

clamp_i32 :: proc "contextless" (x, lo, hi: i32) -> i32 {
	if x < lo {return lo}
	if x > hi {return hi}
	return x
}

init_slot_defaults :: proc "contextless" (slot: ^Sound_Slot, idx: i32) {
	slot.offset = 0
	slot.length = 0
	slot.is_drum = idx >= MELODIC_SLOTS
	slot.slice_count = 0
	slot.pitch = 0.5
	slot.volume = 0.85
	slot.cutoff = 0.5
	slot.resonance = 0.12
	slot.trim_start = 0.0
	slot.trim_len = 1.0
	slot.last_pad = slot.is_drum ? 0 : 4 // pad 5 is root for melodic
	for &sl in slot.slices {
		sl = Slice{
			offset    = 0,
			length    = 0,
			pitch     = 0.5,
			volume    = 0.85,
			cutoff    = 0.5,
			resonance = 0.12,
		}
	}
	set_cstr_buf(slot.name[:], "---")
}
