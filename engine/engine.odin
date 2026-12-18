package poketop_engine

import "core:math"
import "core:sync"

set_toast :: proc "contextless" (e: ^Engine, text, sub: string, duration: f32 = 1.15) {
	set_cstr_buf(e.toast_text[:], text)
	set_cstr_buf(e.toast_sub[:], sub)
	e.toast_timer = duration
}

is_held :: proc "contextless" (e: ^Engine, b: Button) -> bool {
	return (e.held_buttons & (u32(1) << u32(b))) != 0
}

// Small allocation-free integer formatting helpers for LCD strings.
fmt_2d :: proc "contextless" (v: i32) -> (u8, u8) {
	x := clamp_i32(v, 0, 99)
	return u8('0' + x / 10), u8('0' + x % 10)
}

fmt_toast_kv :: proc "contextless" (e: ^Engine, prefix: u8, num: i32, sub: string) {
	buf: [8]u8
	d0, d1 := fmt_2d(num)
	buf[0] = prefix
	buf[1] = '-'
	buf[2] = d0
	buf[3] = d1
	e.toast_text = buf
	set_cstr_buf(e.toast_sub[:], sub)
	e.toast_timer = 1.1
}

fmt_toast_int :: proc "contextless" (e: ^Engine, val: i32, sub: string) {
	buf: [8]u8
	v := clamp_i32(val, -999, 9999)
	neg := v < 0
	if neg {v = -v}
	buf[0] = ' '
	buf[1] = ' '
	buf[2] = ' '
	buf[3] = '0'
	pos := 3
	if v == 0 {
		buf[3] = '0'
	} else {
		for v > 0 && pos >= 0 {
			buf[pos] = u8('0' + (v % 10))
			v /= 10
			pos -= 1
		}
		if neg && pos >= 0 {
			buf[pos] = '-'
		}
	}
	e.toast_text = buf
	set_cstr_buf(e.toast_sub[:], sub)
	e.toast_timer = 1.0
}

fmt_toast_dec1 :: proc "contextless" (e: ^Engine, val: f32, sub: string) {
	buf: [8]u8
	tenths := clamp_i32(i32(math.round(val * 10.0)), 0, 999)
	whole := tenths / 10
	frac := tenths % 10
	buf[0] = whole >= 10 ? u8('0' + whole / 10) : ' '
	buf[1] = u8('0' + whole % 10)
	buf[2] = '.'
	buf[3] = u8('0' + frac)
	e.toast_text = buf
	set_cstr_buf(e.toast_sub[:], sub)
	e.toast_timer = 1.0
}

engine_init :: proc "contextless" (e: ^Engine) {
	e^ = Engine{}
	e.last_host_sr = 48000
	e.mic_sr = 48000
	factory_load(e)
	set_toast(e, "PO33", "POKETOP K.O!", 1.8)
}

get_knob_values :: proc "contextless" (e: ^Engine) -> (f32, f32) {
	if is_held(e, .BPM) || e.latch_mode == .BPM {
		return e.swing, clamp_f32((e.bpm - 60.0) / 180.0, 0.0, 1.0)
	}
	sl := &e.slots[e.active_slot]
	if sl.is_drum {
		sc := &sl.slices[sl.last_pad]
		switch e.param_mode {
		case .Tone:
			return sc.pitch, sc.volume
		case .Filter:
			return sc.cutoff, sc.resonance
		case .Trim:
			if sl.length <= 0 {return 0, 0}
			st := f32(sc.offset) / f32(sl.length)
			rem := max(i32(1), sl.length - sc.offset)
			ln := f32(sc.length) / f32(rem)
			return clamp_f32(st, 0, 1), clamp_f32(ln, 0, 1)
		}
	} else {
		switch e.param_mode {
		case .Tone:
			return sl.pitch, sl.volume
		case .Filter:
			return sl.cutoff, sl.resonance
		case .Trim:
			return sl.trim_start, sl.trim_len
		}
	}
	return 0.5, 0.5
}

engine_set_knob_locked :: proc "contextless" (e: ^Engine, knob_idx: i32, raw_val: f32) {
	val := clamp_f32(raw_val, 0.0, 1.0)

	// BPM + Knob A = Swing, BPM + Knob B = Tempo (60..240)
	if is_held(e, .BPM) || e.latch_mode == .BPM {
		e.combo_used = true
		if knob_idx == 0 {
			e.swing = val
			fmt_toast_int(e, i32(math.round(val * 100.0)), "SWING %")
		} else {
			e.bpm = math.round(60.0 + val * 180.0)
			fmt_toast_int(e, i32(e.bpm), "TEMPO BPM")
		}
		return
	}

	sl := &e.slots[e.active_slot]
	if sl.is_drum {
		sc := &sl.slices[sl.last_pad]
		switch e.param_mode {
		case .Tone:
			if knob_idx == 0 {
				sc.pitch = val
				semi := i32(math.round((val - 0.5) * 24.0))
				fmt_toast_int(e, semi, "SLICE PITCH")
			} else {
				sc.volume = val
				fmt_toast_int(e, i32(math.round(val * 100.0)), "SLICE VOL")
			}
		case .Filter:
			if knob_idx == 0 {
				sc.cutoff = val
				if val >= 0.48 && val <= 0.52 {
					set_toast(e, "BYP ", "FILTER OFF")
				} else if val < 0.48 {
					fmt_toast_int(e, i32(math.round(val / 0.48 * 100.0)), "LOW PASS")
				} else {
					fmt_toast_int(e, i32(math.round((val - 0.52) / 0.48 * 100.0)), "HIGH PASS")
				}
			} else {
				sc.resonance = val
				fmt_toast_int(e, i32(math.round(val * 100.0)), "RESONANCE")
			}
		case .Trim:
			if sl.length > 0 {
				if knob_idx == 0 {
					new_off := i32(val * f32(max(i32(1), sl.length - 64)))
					sc.offset = clamp_i32(new_off, 0, max(i32(0), sl.length - 32))
					if sc.offset + sc.length > sl.length {
						sc.length = max(i32(32), sl.length - sc.offset)
					}
					if sc.length < 32 {sc.length = min(i32(2048), sl.length - sc.offset)}
					fmt_toast_int(e, i32(math.round(val * 100.0)), "SLICE START")
				} else {
					rem := max(i32(32), sl.length - sc.offset)
					sc.length = max(i32(32), i32(clamp_f32(val, 0.01, 1.0) * f32(rem)))
					fmt_toast_dec1(e, f32(sc.length) / f32(SAMPLE_RATE), "SLICE LEN S")
				}
				e.sample_version += 1
			}
		}
	} else {
		switch e.param_mode {
		case .Tone:
			if knob_idx == 0 {
				sl.pitch = val
				semi := i32(math.round((val - 0.5) * 24.0))
				fmt_toast_int(e, semi, "PITCH SEMI")
			} else {
				sl.volume = val
				fmt_toast_int(e, i32(math.round(val * 100.0)), "SOUND VOL")
			}
		case .Filter:
			if knob_idx == 0 {
				sl.cutoff = val
				if val >= 0.48 && val <= 0.52 {
					set_toast(e, "BYP ", "FILTER OFF")
				} else if val < 0.48 {
					fmt_toast_int(e, i32(math.round(val / 0.48 * 100.0)), "LOW PASS")
				} else {
					fmt_toast_int(e, i32(math.round((val - 0.52) / 0.48 * 100.0)), "HIGH PASS")
				}
			} else {
				sl.resonance = val
				fmt_toast_int(e, i32(math.round(val * 100.0)), "RESONANCE")
			}
		case .Trim:
			if knob_idx == 0 {
				sl.trim_start = clamp_f32(val, 0.0, 0.98)
				fmt_toast_int(e, i32(math.round(sl.trim_start * 100.0)), "TRIM START")
			} else {
				sl.trim_len = clamp_f32(val, 0.02, 1.0)
				fmt_toast_int(e, i32(math.round(sl.trim_len * 100.0)), "TRIM LEN %")
			}
		}
	}

	// Real-time parameter lock recording while playing in WRITE mode!
	if e.is_writing && e.is_playing {
		write_plock_for_knob(e, e.current_step, knob_idx, val)
	}
	// Or when holding a step pad in WRITE mode while stopped.
	if e.is_writing && !e.is_playing {
		for p in 0 ..< 16 {
			if is_held(e, Button(p)) {
				write_plock_for_knob(e, i32(p), knob_idx, val)
			}
		}
	}
}

engine_reset_knob_locked :: proc "contextless" (e: ^Engine, knob_idx: i32) {
	if is_held(e, .BPM) || e.latch_mode == .BPM {
		if knob_idx == 0 {
			engine_set_knob_locked(e, 0, 0.0)
		} else {
			engine_set_knob_locked(e, 1, (120.0 - 60.0) / 180.0)
		}
		return
	}
	switch e.param_mode {
	case .Tone:
		engine_set_knob_locked(e, knob_idx, knob_idx == 0 ? 0.5 : 0.85)
	case .Filter:
		engine_set_knob_locked(e, knob_idx, knob_idx == 0 ? 0.5 : 0.12)
	case .Trim:
		engine_set_knob_locked(e, knob_idx, knob_idx == 0 ? 0.0 : 1.0)
	}
}

// Handles all authentic PO-33 K.O! button presses, releases, multi-finger combos, and mobile tap-latch.
engine_button_locked :: proc "contextless" (e: ^Engine, btn_i: i32, down: bool) {
	if btn_i < 0 || btn_i >= i32(Button.Count) {return}
	btn := Button(btn_i)
	bit := u32(1) << u32(btn)

	if down {
		e.held_buttons |= bit
	} else {
		e.held_buttons &= ~bit
	}

	// ---- MODIFIER BUTTONS ----
	switch btn {
	case .Sound:
		if down {
			e.combo_used = false
			// RECORD + SOUND -> clear active sound slot
			if is_held(e, .Record) || e.latch_mode == .Record {
				e.combo_used = true
				e.latch_mode = .None
				slot_clear(e, e.active_slot)
				set_toast(e, "CLR ", "SOUND CLEARED")
				return
			}
			// Show remaining sample time while holding SOUND
			rem := f32(POOL_SAMPLES - e.pool_used) / f32(SAMPLE_RATE)
			fmt_toast_dec1(e, rem, "FREE SEC")
		} else {
			// Tap-latch for one-handed phone ergonomics
			if !e.combo_used {
				e.latch_mode = (e.latch_mode == .Sound) ? .None : .Sound
			}
		}
		return

	case .Pattern:
		if down {
			e.combo_used = false
			e.chain_building = false
			// RECORD + PATTERN -> clear active pattern
			if is_held(e, .Record) || e.latch_mode == .Record {
				e.combo_used = true
				e.latch_mode = .None
				pattern_clear(e, e.active_pattern)
				set_toast(e, "CLR ", "PAT CLEARED")
				return
			}
			fmt_toast_kv(e, 'P', e.active_pattern + 1, "SELECT PAT")
		} else {
			e.chain_building = false
			if !e.combo_used {
				e.latch_mode = (e.latch_mode == .Pattern) ? .None : .Pattern
			}
		}
		return

	case .BPM:
		if down {
			e.combo_used = false
			fmt_toast_int(e, i32(e.bpm), "TEMPO BPM")
		} else {
			if !e.combo_used {
				// Authentic PO-33 BPM presets: 80 (HIP), 120 (DIS), 140 (TEC)
				presets := [3]f32{80.0, 120.0, 140.0}
				labels := [3]string{"HIP-HOP 80", "DISCO 120", "TECHNO 140"}
				if abs(e.bpm - 80.0) < 1.0 {
					e.bpm_preset_idx = 1
				} else if abs(e.bpm - 120.0) < 1.0 {
					e.bpm_preset_idx = 2
				} else {
					e.bpm_preset_idx = 0
				}
				e.bpm = presets[e.bpm_preset_idx]
				fmt_toast_int(e, i32(e.bpm), labels[e.bpm_preset_idx])
			}
		}
		return

	case .Record:
		if down {
			e.combo_used = false
			if e.is_recording && e.rec_latched {
				e.combo_used = true
				record_stop(e)
				return
			}
			// SOUND + RECORD -> clear active sound slot
			if is_held(e, .Sound) || e.latch_mode == .Sound {
				e.combo_used = true
				e.latch_mode = .None
				slot_clear(e, e.active_slot)
				set_toast(e, "CLR ", "SOUND CLEARED")
				return
			}
			// PATTERN + RECORD -> clear active pattern
			if is_held(e, .Pattern) || e.latch_mode == .Pattern {
				e.combo_used = true
				e.latch_mode = .None
				pattern_clear(e, e.active_pattern)
				set_toast(e, "CLR ", "PAT CLEARED")
				return
			}
			set_toast(e, "REC ", "HOLD + PAD 1-16")
		} else {
			if e.is_recording && !e.rec_latched {
				record_stop(e)
			} else if !e.combo_used {
				e.latch_mode = (e.latch_mode == .Record) ? .None : .Record
				if e.latch_mode == .Record {
					set_toast(e, "ARM ", "TAP SLOT TO REC")
				}
			}
		}
		return

	case .FX:
		if down {
			e.combo_used = false
		} else {
			e.live_fx = 0
			if !e.combo_used {
				// Authentic PO-33: tapping FX cycles TON -> FLT -> TRM!
				e.param_mode = Param_Mode((int(e.param_mode) + 1) % 3)
				switch e.param_mode {
				case .Tone:
					set_toast(e, "TON ", "PITCH / VOL")
				case .Filter:
					set_toast(e, "FLT ", "CUTOFF / RES")
				case .Trim:
					set_toast(e, "TRM ", "START / LEN")
				}
			}
		}
		return

	case .Play:
		if down {
			e.latch_mode = .None
			e.is_playing = !e.is_playing
			if e.is_playing {
				e.current_step = 0
				e.step_phase = 0.0
				e.step_triggered = false
				if e.chain_len > 0 {
					e.chain_pos = 0
					e.active_pattern = i32(e.chain[0])
				}
				set_toast(e, "PLY ", "PLAYING", 0.6)
			} else {
				e.active_fx = 0
				e.live_fx = 0
				set_toast(e, "STP ", "STOPPED", 0.6)
			}
		}
		return

	case .Write:
		if down {
			e.combo_used = false
		} else {
			if !e.combo_used {
				e.is_writing = !e.is_writing
				set_toast(e, e.is_writing ? "WRT " : "PLY ", e.is_writing ? "WRITE ON" : "WRITE OFF", 0.7)
			}
		}
		return
	case .Pad_1 ..= .Pad_16, .Count:
		// handled below
	}

	// ---- PADS 1..16 (indices 0..15) ----
	pad := btn_i

	if !down {
		if e.is_recording && !e.rec_latched && e.rec_slot == pad {
			record_stop(e)
		}
		if e.live_fx == pad + 1 {
			e.live_fx = 0
		}
		return
	}

	// Copy shortcuts: WRITE + PATTERN + pad, WRITE + SOUND + pad
	if is_held(e, .Write) && (is_held(e, .Pattern) || e.latch_mode == .Pattern) {
		e.combo_used = true
		e.latch_mode = .None
		pattern_copy(e, e.active_pattern, pad)
		e.active_pattern = pad
		e.chain[0] = u8(pad)
		e.chain_len = 1
		e.chain_pos = 0
		fmt_toast_kv(e, 'C', pad + 1, "PAT COPIED")
		return
	}
	if is_held(e, .Write) && (is_held(e, .Sound) || e.latch_mode == .Sound) {
		e.combo_used = true
		e.latch_mode = .None
		if slot_copy(e, e.active_slot, pad) {
			e.active_slot = pad
			fmt_toast_kv(e, 'C', pad + 1, "SOUND COPIED")
		} else {
			set_toast(e, "FUL ", "NO FREE MEM")
		}
		return
	}

	// FX + pad -> Punch-in FX 1..16
	if is_held(e, .FX) || e.latch_mode == .FX {
		e.combo_used = true
		e.live_fx = pad + 1
		fmt_toast_kv(e, 'F', pad + 1, string(FX_NAMES[pad + 1]))
		return
	}

	// RECORD + pad -> Record into slot 1..16
	if is_held(e, .Record) || e.latch_mode == .Record {
		e.combo_used = true
		was_latched := e.latch_mode == .Record
		e.latch_mode = .None
		if e.is_recording && e.rec_slot == pad {
			record_stop(e)
		} else {
			record_start(e, pad, was_latched)
		}
		return
	}

	// SOUND + pad -> Select sound slot 1..16
	if is_held(e, .Sound) || e.latch_mode == .Sound {
		e.combo_used = true
		e.latch_mode = .None
		e.active_slot = pad
		tag := pad < MELODIC_SLOTS ? "MELODIC SLOT" : "DRUM SLOT"
		fmt_toast_kv(e, 'S', pad + 1, tag)
		return
	}

	// PATTERN + pad -> Select pattern (or chain while holding PATTERN)
	if is_held(e, .Pattern) || e.latch_mode == .Pattern {
		e.combo_used = true
		if is_held(e, .Pattern) {
			if !e.chain_building {
				e.chain_building = true
				e.chain_len = 1
				e.chain_pos = 0
				e.chain[0] = u8(pad)
				e.active_pattern = pad
				fmt_toast_kv(e, 'P', pad + 1, "PATTERN")
			} else if e.chain_len < MAX_CHAIN {
				e.chain[e.chain_len] = u8(pad)
				e.chain_len += 1
				fmt_toast_kv(e, 'L', e.chain_len, "CHAIN LENGTH")
			}
		} else {
			e.latch_mode = .None
			e.chain_len = 1
			e.chain_pos = 0
			e.chain[0] = u8(pad)
			e.active_pattern = pad
			fmt_toast_kv(e, 'P', pad + 1, "PATTERN")
		}
		return
	}

	// BPM + pad -> Master volume 1..16
	if is_held(e, .BPM) || e.latch_mode == .BPM {
		e.combo_used = true
		e.master_volume = pad + 1
		fmt_toast_kv(e, 'V', e.master_volume, "MASTER VOL")
		return
	}

	// Normal pad press!
	sl := &e.slots[e.active_slot]
	if e.is_writing {
		if e.is_playing {
			// Live quantized step recording (quantize to nearest 16th).
			dur := step_duration_frames(e.bpm, e.swing, e.current_step, e.last_host_sr)
			q_step := e.current_step
			if e.step_phase > dur * 0.55 {
				q_step = (e.current_step + 1) % NUM_STEPS
			}
			sl.last_pad = pad
			e.patterns[e.active_pattern].notes[e.active_slot][q_step] = Step_Note{
				active = 1,
				pad    = u8(pad),
			}
			voice_trigger(e, e.active_slot, pad, e.last_host_sr)
		} else {
			// Step-edit mode while stopped: toggle step `pad` using `sl.last_pad`!
			n := &e.patterns[e.active_pattern].notes[e.active_slot][pad]
			if n.active != 0 && i32(n.pad) == sl.last_pad {
				n^ = Step_Note{}
			} else {
				n^ = Step_Note{
					active = 1,
					pad    = u8(sl.last_pad),
				}
				voice_trigger(e, e.active_slot, sl.last_pad, e.last_host_sr)
			}
		}
	} else {
		// Live performance / audition!
		sl.last_pad = pad
		voice_trigger(e, e.active_slot, pad, e.last_host_sr)
	}
}

engine_fill_snapshot_locked :: proc "contextless" (e: ^Engine, out: ^Snapshot) {
	out^ = Snapshot{}
	out.is_playing = e.is_playing ? 1 : 0
	out.is_writing = e.is_writing ? 1 : 0
	out.is_recording = e.is_recording ? 1 : 0
	out.want_mic = (e.is_recording || is_held(e, .Record) || e.latch_mode == .Record) ? 1 : 0
	out.lofi_12bit = e.lofi_12bit ? 1 : 0
	out.param_mode = i32(e.param_mode)
	out.scale_mode = i32(e.scale_mode)
	out.active_slot = e.active_slot
	out.active_pad = e.slots[e.active_slot].last_pad
	out.active_pattern = e.active_pattern
	out.current_step = e.current_step
	out.active_fx = e.active_fx
	out.live_fx = (e.deck_fx != 0) ? e.deck_fx : e.live_fx
	out.master_volume = e.master_volume
	out.chain_len = e.chain_len
	out.chain_pos = e.chain_pos
	out.latch_mode = i32(e.latch_mode)
	out.held_buttons = e.held_buttons
	out.sample_version = e.sample_version

	out.bpm = e.bpm
	out.swing = e.swing
	ka, kb := get_knob_values(e)
	out.knob_a = ka
	out.knob_b = kb
	used := e.pool_used + (e.is_recording ? e.rec_written : 0)
	out.used_seconds = f32(used) / f32(SAMPLE_RATE)
	out.total_seconds = f32(MAX_SECONDS)
	out.rec_seconds = e.is_recording ? f32(e.rec_written) / f32(SAMPLE_RATE) : 0.0
	out.output_level = e.output_level
	out.mic_level = sync.atomic_load_explicit(&e.mic_level, .Relaxed)
	out.kick_energy = e.kick_energy
	out.anim_phase = e.anim_phase
	out.beat_pulse = e.beat_pulse

	// Active voices & waveform playhead
	vc: i32 = 0
	out.playhead_norm = -1.0
	sl := &e.slots[e.active_slot]
	for v in e.voices {
		if v.active {
			vc += 1
			if v.slot == e.active_slot && sl.length > 0 {
				out.playhead_norm = clamp_f32(f32(v.pos - f64(sl.offset)) / f32(sl.length), 0.0, 1.0)
			}
		}
	}
	out.active_voices = vc

	// Active slot parameters & trim range
	if sl.is_drum {
		sc := &sl.slices[sl.last_pad]
		out.slot_pitch = sc.pitch
		out.slot_volume = sc.volume
		out.slot_cutoff = sc.cutoff
		out.slot_resonance = sc.resonance
		if sl.length > 0 {
			out.trim_start = clamp_f32(f32(sc.offset) / f32(sl.length), 0, 1)
			out.trim_end = clamp_f32(f32(sc.offset + sc.length) / f32(sl.length), out.trim_start, 1)
			rem := max(i32(1), sl.length - sc.offset)
			out.slot_trim_start = out.trim_start
			out.slot_trim_len = clamp_f32(f32(sc.length) / f32(rem), 0, 1)
		}
	} else {
		out.slot_pitch = sl.pitch
		out.slot_volume = sl.volume
		out.slot_cutoff = sl.cutoff
		out.slot_resonance = sl.resonance
		out.slot_trim_start = sl.trim_start
		out.slot_trim_len = sl.trim_len
		out.trim_start = sl.trim_start
		out.trim_end = clamp_f32(sl.trim_start + sl.trim_len * (1.0 - sl.trim_start), sl.trim_start, 1.0)
	}

	// Slice markers for active slot
	if sl.length > 0 {
		for i in 0 ..< NUM_SLICES {
			sc := &sl.slices[i]
			if sc.length > 0 {
				out.slice_starts[i] = f32(sc.offset) / f32(sl.length)
				out.slice_ends[i] = f32(sc.offset + sc.length) / f32(sl.length)
			}
		}
	}

	// Slot metadata
	for i in 0 ..< NUM_SLOTS {
		s := &e.slots[i]
		out.slot_has_audio[i] = s.length > 0 ? 1 : 0
		out.slot_slice_count[i] = u8(s.slice_count)
		out.slot_durations[i] = f32(s.length) / f32(SAMPLE_RATE)
		out.slot_names[i] = s.name
	}

	// Pattern occupancy & step grid
	for p in 0 ..< NUM_PATTERNS {
		has := false
		for si in 0 ..< NUM_SLOTS {
			for st in 0 ..< NUM_STEPS {
				if e.patterns[p].notes[si][st].active != 0 {
					has = true
					break
				}
			}
			if has {break}
		}
		out.pattern_has_notes[p] = has ? 1 : 0
	}
	ap := &e.patterns[e.active_pattern]
	for st in 0 ..< NUM_STEPS {
		out.pattern_fx[st] = ap.fx[st]
		for si in 0 ..< NUM_SLOTS {
			n := &ap.notes[si][st]
			if n.active != 0 {
				out.step_grid[si][st] = n.plock_mask != 0 ? 2 : 1
			}
		}
	}

	// Chain preview
	cl := min(e.chain_len, i32(16))
	for i in 0 ..< cl {
		out.chain_patterns[i] = e.chain[i]
	}

	// Unwrap oscilloscope ring buffer oldest -> newest
	for i in 0 ..< SCOPE_LEN {
		out.scope[i] = e.scope[(e.scope_idx + i32(i)) % SCOPE_LEN]
	}

	// Compute authentic PO-33 LED states (0=off, 1=dim, 2=bright, 3=playhead, 4=selected)
	if is_held(e, .Sound) || e.latch_mode == .Sound {
		for i in 0 ..< 16 {
			if i32(i) == e.active_slot {
				out.pad_leds[i] = 4
			} else if e.slots[i].length > 0 {
				out.pad_leds[i] = 1
			}
		}
	} else if is_held(e, .Pattern) || e.latch_mode == .Pattern {
		for i in 0 ..< 16 {
			if i32(i) == e.active_pattern {
				out.pad_leds[i] = 4
			} else if out.pattern_has_notes[i] != 0 {
				out.pad_leds[i] = 1
			}
		}
	} else if is_held(e, .BPM) || e.latch_mode == .BPM {
		for i in 0 ..< 16 {
			if i32(i) < e.master_volume {
				out.pad_leds[i] = (i32(i) == e.master_volume - 1) ? 4 : 2
			}
		}
	} else if is_held(e, .FX) || e.latch_mode == .FX {
		for i in 0 ..< 16 {
			if i32(i) + 1 == out.active_fx {
				out.pad_leds[i] = 4
			} else {
				out.pad_leds[i] = 1
			}
		}
	} else if is_held(e, .Record) || e.latch_mode == .Record {
		for i in 0 ..< 16 {
			if e.is_recording && i32(i) == e.rec_slot {
				out.pad_leds[i] = 4
			} else if e.slots[i].length == 0 {
				out.pad_leds[i] = 1
			}
		}
	} else {
		for i in 0 ..< 16 {
			has_step := ap.notes[e.active_slot][i].active != 0
			is_cur := e.is_playing && i32(i) == e.current_step
			if is_cur {
				out.pad_leds[i] = 3
			} else if e.is_writing {
				out.pad_leds[i] = has_step ? 2 : 0
			} else if i32(i) == sl.last_pad && !e.is_playing {
				out.pad_leds[i] = 4
			} else if sl.is_drum && sl.slices[i].length > 0 {
				out.pad_leds[i] = has_step ? 2 : 0
			} else if has_step && e.is_playing {
				out.pad_leds[i] = 1
			}
		}
	}

	// Function button LEDs: [sound, pattern, bpm, record, fx, play, write]
	out.btn_leds[0] = (is_held(e, .Sound) || e.latch_mode == .Sound) ? 4 : 0
	out.btn_leds[1] = (is_held(e, .Pattern) || e.latch_mode == .Pattern) ? 4 : 0
	out.btn_leds[2] = (is_held(e, .BPM) || e.latch_mode == .BPM) ? 4 : (e.is_playing && e.beat_pulse > 0.5 ? 2 : 0)
	out.btn_leds[3] = e.is_recording ? 4 : (e.latch_mode == .Record ? 2 : 0)
	out.btn_leds[4] = (out.active_fx != 0) ? 4 : (is_held(e, .FX) ? 2 : 0)
	out.btn_leds[5] = e.is_playing ? 4 : 0
	out.btn_leds[6] = e.is_writing ? 4 : 0

	// LCD 4-char readout & subtitle
	if e.is_recording {
		tenths := clamp_i32(i32(out.rec_seconds * 10.0), 0, 400)
		w := tenths / 10
		fr := tenths % 10
		out.lcd_text[0] = w >= 10 ? u8('0' + w / 10) : ' '
		out.lcd_text[1] = u8('0' + w % 10)
		out.lcd_text[2] = '.'
		out.lcd_text[3] = u8('0' + fr)
		set_cstr_buf(out.lcd_sub[:], "RECORDING...")
	} else if e.toast_timer > 0 {
		out.lcd_text = e.toast_text
		out.lcd_sub = e.toast_sub
	} else if out.active_fx >= 1 && out.active_fx <= 15 {
		d0, d1 := fmt_2d(out.active_fx)
		out.lcd_text = {'F', '-', d0, d1, 0, 0, 0, 0}
		set_cstr_buf(out.lcd_sub[:], string(FX_NAMES[out.active_fx]))
	} else {
		// Default: right-aligned BPM (e.g. "  92" or " 120")
		b := clamp_i32(i32(math.round(e.bpm)), 60, 240)
		out.lcd_text[0] = ' '
		out.lcd_text[1] = b >= 100 ? u8('0' + b / 100) : ' '
		out.lcd_text[2] = u8('0' + (b / 10) % 10)
		out.lcd_text[3] = u8('0' + b % 10)
		// Subtitle: "S09 BOOMB P01"
		sd0, sd1 := fmt_2d(e.active_slot + 1)
		pd0, pd1 := fmt_2d(e.active_pattern + 1)
		out.lcd_sub[0] = sl.is_drum ? 'D' : 'M'
		out.lcd_sub[1] = sd0
		out.lcd_sub[2] = sd1
		out.lcd_sub[3] = ' '
		pos := 4
		for i in 0 ..< 7 {
			c := sl.name[i]
			if c == 0 {break}
			out.lcd_sub[pos] = c
			pos += 1
		}
		out.lcd_sub[pos] = ' '; pos += 1
		out.lcd_sub[pos] = 'P'; pos += 1
		out.lcd_sub[pos] = pd0; pos += 1
		out.lcd_sub[pos] = pd1; pos += 1
		out.lcd_sub[pos] = 0
	}
}
