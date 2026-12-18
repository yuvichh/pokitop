package poketop_engine

import "base:runtime"
import "core:c/libc"
import "core:math"
import "core:sync"

@(private = "file")
runtime_started: bool

ensure_runtime :: proc "contextless" () {
	if !sync.atomic_exchange(&runtime_started, true) {
		context = runtime.default_context()
		runtime._startup_runtime()
	}
}

@(export)
poketop_create :: proc "c" () -> ^Engine {
	ensure_runtime()
	ptr := (^Engine)(libc.calloc(1, size_of(Engine)))
	if ptr == nil {return nil}
	engine_init(ptr)
	return ptr
}

@(export)
poketop_destroy :: proc "c" (e: ^Engine) {
	if e == nil {return}
	libc.free(e)
}

@(export)
poketop_factory_reset :: proc "c" (e: ^Engine) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	factory_load(e)
	set_toast(e, "RST ", "FACTORY KIT")
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_render :: proc "c" (e: ^Engine, out_stereo: [^]f32, num_frames, host_sample_rate: i32) {
	if e == nil || out_stereo == nil || num_frames <= 0 {return}
	slice := out_stereo[:int(num_frames) * 2]
	sync.mutex_lock(&e.mu)
	engine_render_locked(e, slice, num_frames, host_sample_rate)
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_push_mic :: proc "c" (e: ^Engine, mono_samples: [^]f32, num_samples, mic_sample_rate: i32) {
	if e == nil || mono_samples == nil || num_samples <= 0 {return}
	if mic_sample_rate > 0 {
		sync.atomic_store_explicit(&e.mic_sr, mic_sample_rate, .Relaxed)
	}
	peak: f32 = 0
	w := sync.atomic_load_explicit(&e.mic_write, .Relaxed)
	r := sync.atomic_load_explicit(&e.mic_read, .Acquire)
	for i in 0 ..< num_samples {
		s := mono_samples[i]
		a := abs(s)
		if a > peak {peak = a}
		if (w - r) < MIC_RING_LEN - 1 {
			e.mic_ring[w & MIC_RING_MASK] = s
			w += 1
		}
	}
	sync.atomic_store_explicit(&e.mic_write, w, .Release)
	cur_lvl := sync.atomic_load_explicit(&e.mic_level, .Relaxed)
	if peak > cur_lvl {
		sync.atomic_store_explicit(&e.mic_level, clamp_f32(peak, 0, 1), .Relaxed)
	}
}

@(export)
poketop_snapshot :: proc "c" (e: ^Engine, out_snap: ^Snapshot) {
	if e == nil || out_snap == nil {return}
	sync.mutex_lock(&e.mu)
	engine_fill_snapshot_locked(e, out_snap)
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_get_slot_waveform :: proc "c" (
	e: ^Engine,
	slot: i32,
	out_mins: [^]f32,
	out_maxs: [^]f32,
	count: i32,
) -> i32 {
	if e == nil || out_mins == nil || out_maxs == nil || count <= 0 {return 0}
	if slot < 0 || slot >= NUM_SLOTS {return 0}
	sync.mutex_lock(&e.mu)
	defer sync.mutex_unlock(&e.mu)

	sl := &e.slots[slot]
	if sl.length <= 0 {
		for i in 0 ..< count {
			out_mins[i] = 0
			out_maxs[i] = 0
		}
		return 0
	}
	for i in 0 ..< count {
		s0 := i32((i64(i) * i64(sl.length)) / i64(count))
		s1 := i32((i64(i + 1) * i64(sl.length)) / i64(count))
		if s1 <= s0 {s1 = min(sl.length, s0 + 1)}
		lo: f32 = 1.0
		hi: f32 = -1.0
		stride := max(i32(1), (s1 - s0) / 32)
		for k := s0; k < s1; k += stride {
			v := e.sample_pool[sl.offset + k]
			if v < lo {lo = v}
			if v > hi {hi = v}
		}
		out_mins[i] = lo
		out_maxs[i] = hi
	}
	return sl.length
}

@(export)
poketop_button :: proc "c" (e: ^Engine, button, down: i32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	engine_button_locked(e, button, down != 0)
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_knob_set :: proc "c" (e: ^Engine, knob_idx: i32, value: f32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	engine_set_knob_locked(e, knob_idx, value)
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_knob_delta :: proc "c" (e: ^Engine, knob_idx: i32, delta: f32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	ka, kb := get_knob_values(e)
	cur := knob_idx == 0 ? ka : kb
	engine_set_knob_locked(e, knob_idx, cur + delta)
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_knob_reset :: proc "c" (e: ^Engine, knob_idx: i32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	engine_reset_knob_locked(e, knob_idx)
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_set_param_mode :: proc "c" (e: ^Engine, mode: i32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	e.param_mode = Param_Mode(clamp_i32(mode, 0, 2))
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_set_scale_mode :: proc "c" (e: ^Engine, mode: i32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	e.scale_mode = Scale_Mode(clamp_i32(mode, 0, 3))
	names := [4]string{"A MINOR", "CHROMATIC", "C MAJOR", "PENT MIN"}
	set_toast(e, "SCL ", names[int(e.scale_mode)])
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_set_lofi :: proc "c" (e: ^Engine, enabled: i32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	e.lofi_12bit = enabled != 0
	set_toast(e, e.lofi_12bit ? "12B " : "CLN ", e.lofi_12bit ? "12-BIT LO-FI" : "CLEAN DAC")
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_set_bpm :: proc "c" (e: ^Engine, bpm: f32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	e.bpm = clamp_f32(math.round(bpm), 60.0, 240.0)
	fmt_toast_int(e, i32(e.bpm), "TEMPO BPM")
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_set_swing :: proc "c" (e: ^Engine, swing: f32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	e.swing = clamp_f32(swing, 0.0, 1.0)
	fmt_toast_int(e, i32(math.round(e.swing * 100.0)), "SWING %")
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_set_master_volume :: proc "c" (e: ^Engine, vol: i32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	e.master_volume = clamp_i32(vol, 1, 16)
	fmt_toast_kv(e, 'V', e.master_volume, "MASTER VOL")
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_select_slot :: proc "c" (e: ^Engine, slot: i32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	e.active_slot = clamp_i32(slot, 0, NUM_SLOTS - 1)
	e.latch_mode = .None
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_select_pattern :: proc "c" (e: ^Engine, pat: i32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	p := clamp_i32(pat, 0, NUM_PATTERNS - 1)
	e.active_pattern = p
	e.chain[0] = u8(p)
	e.chain_len = 1
	e.chain_pos = 0
	e.latch_mode = .None
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_toggle_step :: proc "c" (e: ^Engine, slot, step, pad: i32) {
	if e == nil {return}
	if slot < 0 || slot >= NUM_SLOTS || step < 0 || step >= NUM_STEPS {return}
	sync.mutex_lock(&e.mu)
	n := &e.patterns[e.active_pattern].notes[slot][step]
	use_pad := pad >= 0 && pad < 16 ? pad : e.slots[slot].last_pad
	if n.active != 0 {
		n^ = Step_Note{}
	} else {
		n^ = Step_Note{active = 1, pad = u8(use_pad)}
		if !e.is_playing {
			voice_trigger(e, slot, use_pad, e.last_host_sr)
		}
	}
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_set_step_fx :: proc "c" (e: ^Engine, step, fx: i32) {
	if e == nil || step < 0 || step >= NUM_STEPS {return}
	sync.mutex_lock(&e.mu)
	e.patterns[e.active_pattern].fx[step] = u8(clamp_i32(fx, 0, 15))
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_clear_pattern :: proc "c" (e: ^Engine, pat: i32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	pattern_clear(e, pat)
	set_toast(e, "CLR ", "PAT CLEARED")
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_copy_pattern :: proc "c" (e: ^Engine, src, dst: i32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	pattern_copy(e, src, dst)
	fmt_toast_kv(e, 'C', dst + 1, "PAT COPIED")
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_clear_chain :: proc "c" (e: ^Engine) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	e.chain_len = 1
	e.chain_pos = 0
	e.chain[0] = u8(e.active_pattern)
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_append_chain :: proc "c" (e: ^Engine, pat: i32) {
	if e == nil || pat < 0 || pat >= NUM_PATTERNS {return}
	sync.mutex_lock(&e.mu)
	if e.chain_len < MAX_CHAIN {
		e.chain[e.chain_len] = u8(pat)
		e.chain_len += 1
	}
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_set_trim :: proc "c" (e: ^Engine, start_norm, len_norm: f32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	sl := &e.slots[e.active_slot]
	if sl.is_drum && sl.length > 0 {
		sc := &sl.slices[sl.last_pad]
		st := clamp_f32(start_norm, 0.0, 0.99)
		sc.offset = clamp_i32(i32(st * f32(sl.length)), 0, max(i32(0), sl.length - 32))
		rem := max(i32(32), sl.length - sc.offset)
		sc.length = max(i32(32), i32(clamp_f32(len_norm, 0.01, 1.0) * f32(rem)))
	} else {
		sl.trim_start = clamp_f32(start_norm, 0.0, 0.98)
		sl.trim_len = clamp_f32(len_norm, 0.02, 1.0)
	}
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_auto_slice :: proc "c" (e: ^Engine, slot, even_mode: i32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	slot_auto_slice(e, slot, even_mode != 0)
	set_toast(e, "SLC ", even_mode != 0 ? "EVEN 16 SLICE" : "AUTO SLICED")
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_clear_slot :: proc "c" (e: ^Engine, slot: i32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	slot_clear(e, slot)
	set_toast(e, "CLR ", "SOUND CLEARED")
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_toggle_record :: proc "c" (e: ^Engine, slot: i32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	if e.is_recording {
		record_stop(e)
	} else {
		record_start(e, clamp_i32(slot, 0, NUM_SLOTS - 1), true)
	}
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_set_live_fx :: proc "c" (e: ^Engine, fx: i32) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	e.deck_fx = clamp_i32(fx, 0, 16)
	if e.deck_fx >= 1 && e.deck_fx <= 16 {
		fmt_toast_kv(e, 'F', e.deck_fx, string(FX_NAMES[e.deck_fx]))
	}
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_trigger_pad :: proc "c" (e: ^Engine, pad, down: i32) {
	if e == nil || pad < 0 || pad >= 16 {return}
	sync.mutex_lock(&e.mu)
	if down != 0 {
		e.slots[e.active_slot].last_pad = pad
		voice_trigger(e, e.active_slot, pad, e.last_host_sr)
	}
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_clear_latch :: proc "c" (e: ^Engine) {
	if e == nil {return}
	sync.mutex_lock(&e.mu)
	e.latch_mode = .None
	sync.mutex_unlock(&e.mu)
}

@(export)
poketop_load_wav :: proc "c" (e: ^Engine, slot: i32, data: [^]u8, length: i32, name: cstring) -> i32 {
	if e == nil || data == nil || length <= 0 {return 0}
	sync.mutex_lock(&e.mu)
	defer sync.mutex_unlock(&e.mu)
	nm := name != nil ? string(name) : ""
	ok := wav_load_into_slot(e, slot, data[:length], nm)
	return ok ? 1 : 0
}

@(export)
poketop_export_wav :: proc "c" (e: ^Engine, slot: i32, out_buf: [^]u8, out_cap: i32) -> i32 {
	if e == nil {return 0}
	sync.mutex_lock(&e.mu)
	defer sync.mutex_unlock(&e.mu)
	buf: []u8 = nil
	if out_buf != nil && out_cap > 0 {
		buf = out_buf[:out_cap]
	}
	return wav_export_slot(e, slot, buf)
}

@(export)
poketop_serialize :: proc "c" (e: ^Engine, out_buf: [^]u8, out_cap: i32) -> i32 {
	if e == nil {return 0}
	sync.mutex_lock(&e.mu)
	defer sync.mutex_unlock(&e.mu)
	buf: []u8 = nil
	if out_buf != nil && out_cap > 0 {
		buf = out_buf[:out_cap]
	}
	return engine_serialize(e, buf)
}

@(export)
poketop_deserialize :: proc "c" (e: ^Engine, data: [^]u8, length: i32) -> i32 {
	if e == nil || data == nil || length <= 0 {return 0}
	sync.mutex_lock(&e.mu)
	defer sync.mutex_unlock(&e.mu)
	return engine_deserialize(e, data[:length]) ? 1 : 0
}

@(export)
poketop_fx_name :: proc "c" (fx: i32) -> cstring {
	idx := clamp_i32(fx, 0, 16)
	return FX_NAMES[idx]
}

@(export)
poketop_snapshot_size :: proc "c" () -> i32 {
	return i32(size_of(Snapshot))
}
