package poketop_engine

import "core:math"
import "core:sync"

// Processes one sample through a Zavalishin TPT State-Variable Filter.
// cutoff_norm: 0..0.48 = LP sweep (90 Hz .. 11 kHz), 0.48..0.52 = bypass, 0.52..1.0 = HP sweep (60 Hz .. 9 kHz).
svf_process :: proc "contextless" (f: ^SVF, x, cutoff_norm, res_norm, host_sr: f32) -> f32 {
	if cutoff_norm >= 0.48 && cutoff_norm <= 0.52 {
		// Gentle reset decay so re-engaging filter doesn't pop.
		f.ic1eq *= 0.99
		f.ic2eq *= 0.99
		return x
	}
	is_hp := cutoff_norm > 0.52
	fc: f32
	if !is_hp {
		u := clamp_f32(cutoff_norm / 0.48, 0.0, 1.0)
		fc = 85.0 * math.pow(135.0, u) // ~85 Hz to ~11.5 kHz
	} else {
		u := clamp_f32((cutoff_norm - 0.52) / 0.48, 0.0, 1.0)
		fc = 55.0 * math.pow(160.0, u) // ~55 Hz to ~8.8 kHz
	}
	fc = clamp_f32(fc, 30.0, min(host_sr * 0.42, 16000.0))
	g := math.tan(f32(math.PI) * fc / host_sr)
	k := clamp_f32(2.0 - 1.88 * clamp_f32(res_norm, 0.0, 1.0), 0.12, 2.0)

	a1 := 1.0 / (1.0 + g * (g + k))
	a2 := g * a1
	a3 := g * a2

	v3 := x - f.ic2eq
	v1 := a1 * f.ic1eq + a2 * v3
	v2 := f.ic2eq + a2 * f.ic1eq + a3 * v3
	f.ic1eq = 2.0 * v1 - f.ic1eq
	f.ic2eq = 2.0 * v2 - f.ic2eq

	if is_hp {
		return x - k * v1 - v2
	}
	return v2
}

// Triggers a voice for (slot_idx, pad_idx) with optional per-step parameter lock overrides.
voice_trigger :: proc "contextless" (
	e: ^Engine,
	slot_idx: i32,
	pad_idx: i32,
	host_sr: i32,
	plock: ^Step_Note = nil,
) {
	if slot_idx < 0 || slot_idx >= NUM_SLOTS || pad_idx < 0 || pad_idx >= NUM_SLICES {return}
	sl := &e.slots[slot_idx]
	if sl.length <= 0 {return}

	sr := host_sr > 0 ? host_sr : 48000

	start_abs: f64
	end_abs: f64
	pitch_n: f32
	vol_n: f32
	cut_n: f32
	res_n: f32
	semitones: f32 = 0

	if sl.is_drum {
		sc := &sl.slices[pad_idx]
		if sc.length <= 0 {return}
		start_abs = f64(sl.offset + sc.offset)
		end_abs = start_abs + f64(sc.length)
		pitch_n = sc.pitch
		vol_n = sc.volume
		cut_n = sc.cutoff
		res_n = sc.resonance
		if plock != nil {
			if (plock.plock_mask & PLOCK_PITCH) != 0 {pitch_n = plock.pitch}
			if (plock.plock_mask & PLOCK_VOL) != 0 {vol_n = plock.volume}
			if (plock.plock_mask & PLOCK_CUTOFF) != 0 {cut_n = plock.cutoff}
			if (plock.plock_mask & PLOCK_RES) != 0 {res_n = plock.resonance}
		}
		// Authentic PO-33: drum slot chokes any currently playing slice in the SAME drum slot.
		for &v in e.voices {
			if v.active && v.slot == slot_idx {
				v.releasing = true
			}
		}
	} else {
		ts := sl.trim_start
		tl := sl.trim_len
		pitch_n = sl.pitch
		vol_n = sl.volume
		cut_n = sl.cutoff
		res_n = sl.resonance
		if plock != nil {
			if (plock.plock_mask & PLOCK_PITCH) != 0 {pitch_n = plock.pitch}
			if (plock.plock_mask & PLOCK_VOL) != 0 {vol_n = plock.volume}
			if (plock.plock_mask & PLOCK_CUTOFF) != 0 {cut_n = plock.cutoff}
			if (plock.plock_mask & PLOCK_RES) != 0 {res_n = plock.resonance}
			if (plock.plock_mask & PLOCK_START) != 0 {ts = plock.trim_start}
			if (plock.plock_mask & PLOCK_LEN) != 0 {tl = plock.trim_len}
		}
		s_off := i32(clamp_f32(ts, 0.0, 0.98) * f32(sl.length))
		rem := max(i32(32), sl.length - s_off)
		ln := max(i32(32), i32(clamp_f32(tl, 0.02, 1.0) * f32(rem)))
		start_abs = f64(sl.offset + s_off)
		end_abs = min(f64(sl.offset + sl.length), start_abs + f64(ln))
		semitones = SCALE_TABLES[int(e.scale_mode)][pad_idx]

		// Release existing voice of the same slot+pad or same slot (authentic PO-33 mono per slot,
		// except when playing multiple fingers live we allow up to 2 voices on the active melodic slot!).
		same_slot_cnt := 0
		oldest_same := -1
		for i in 0 ..< NUM_VOICES {
			if e.voices[i].active && !e.voices[i].releasing && e.voices[i].slot == slot_idx {
				same_slot_cnt += 1
				if oldest_same < 0 || e.voices[i].age < e.voices[oldest_same].age {
					oldest_same = i
				}
			}
		}
		// Keep sequencer clean (mono per slot like PO-33) while allowing live 3-note chords!
		if plock != nil && oldest_same >= 0 {
			e.voices[oldest_same].releasing = true
		} else if same_slot_cnt >= 3 && oldest_same >= 0 {
			e.voices[oldest_same].releasing = true
		}
	}

	// Knob A pitch: +-12 semitones around 0.5
	total_semi := semitones + (clamp_f32(pitch_n, 0.0, 1.0) - 0.5) * 24.0
	rate := (f64(SAMPLE_RATE) / f64(sr)) * math.pow(2.0, f64(total_semi) / 12.0)

	// Allocate voice (prefer inactive, else releasing, else oldest).
	chosen := -1
	for i in 0 ..< NUM_VOICES {
		if !e.voices[i].active {
			chosen = i
			break
		}
	}
	if chosen < 0 {
		for i in 0 ..< NUM_VOICES {
			if e.voices[i].releasing {
				if chosen < 0 || e.voices[i].age < e.voices[chosen].age {
					chosen = i
				}
			}
		}
	}
	if chosen < 0 {
		chosen = 0
		for i in 1 ..< NUM_VOICES {
			if e.voices[i].age < e.voices[chosen].age {
				chosen = i
			}
		}
	}

	e.voice_counter += 1
	rev := e.active_fx == 15
	e.voices[chosen] = Voice{
		active    = true,
		age       = e.voice_counter,
		slot      = slot_idx,
		pad       = pad_idx,
		pos       = rev ? max(start_abs, end_abs - 1.0) : start_abs,
		start_pos = start_abs,
		end_pos   = end_abs,
		rate      = rate,
		volume    = clamp_f32(vol_n, 0.0, 1.0),
		cutoff    = clamp_f32(cut_n, 0.0, 1.0),
		resonance = clamp_f32(res_n, 0.0, 1.0),
		env       = 0.0,
		releasing = false,
		svf       = SVF{},
		reverse   = rev,
	}
}

read_ring_lerp :: proc "contextless" (fx: ^FX_State, idx_f: f64) -> f32 {
	i0 := i32(math.floor(idx_f)) & FX_BUF_MASK
	i1 := (i0 + 1) & FX_BUF_MASK
	frac := f32(idx_f - math.floor(idx_f))
	return fx.ring[i0] + (fx.ring[i1] - fx.ring[i0]) * frac
}

// Dual-grain delay-line pitch shifter (Hann windowed, smooth & artifact-light).
grain_pitch :: proc "contextless" (fx: ^FX_State, phase: ^f64, ratio: f64, win: f64) -> f32 {
	// phase runs 0..1; delay offset advances by (1 - ratio) per sample.
	inc := (1.0 - ratio) / win
	phase^ += inc
	for phase^ >= 1.0 {phase^ -= 1.0}
	for phase^ < 0.0 {phase^ += 1.0}

	p0 := phase^
	p1 := p0 + 0.5
	if p1 >= 1.0 {p1 -= 1.0}

	w0 := f32(0.5 - 0.5 * math.cos(TAU * p0))
	w1 := f32(0.5 - 0.5 * math.cos(TAU * p1))

	d0 := p0 * win + 8.0
	d1 := p1 * win + 8.0
	s0 := read_ring_lerp(fx, f64(fx.write_idx) - d0)
	s1 := read_ring_lerp(fx, f64(fx.write_idx) - d1)
	return s0 * w0 + s1 * w1
}

// Applies the active authentic PO-33 K.O! Punch-in FX (1..15) to the mono bus, returning stereo (L, R).
fx_process :: proc "contextless" (e: ^Engine, dry: f32, host_sr: f32) -> (f32, f32) {
	fx := &e.fx_state
	wi := fx.write_idx
	fx.ring[wi] = dry

	code := e.active_fx
	step_len := (60.0 / f64(max(f32(60.0), e.bpm))) * f64(host_sr) * 0.25 // 1/16 note in frames

	if code != fx.last_fx {
		fx.last_fx = code
		fx.phase = 0
		fx.loop_pos = 0
		switch code {
		case 1: // LOOP 16 (1/16 note)
			fx.loop_len = clamp_i32(i32(step_len), 256, FX_BUF_LEN / 2)
			fx.loop_start = (wi - fx.loop_len) & FX_BUF_MASK
		case 2: // LOOP 12 (1/12 triplet)
			fx.loop_len = clamp_i32(i32(step_len * 1.3333), 256, FX_BUF_LEN / 2)
			fx.loop_start = (wi - fx.loop_len) & FX_BUF_MASK
		case 3: // LOOP SHORT (1/32)
			fx.loop_len = clamp_i32(i32(step_len * 0.5), 128, FX_BUF_LEN / 2)
			fx.loop_start = (wi - fx.loop_len) & FX_BUF_MASK
		case 4: // LOOP SHORTER (1/64)
			fx.loop_len = clamp_i32(i32(step_len * 0.25), 64, FX_BUF_LEN / 2)
			fx.loop_start = (wi - fx.loop_len) & FX_BUF_MASK
		case 11, 12: // SCRATCH / SCRATCH FAST
			fx.scratch_pos = f64(wi) - 16.0
		case 14: // RETRIGGER (2-step / 1/8 phrase repeat)
			fx.loop_len = clamp_i32(i32(step_len * 2.0), 512, FX_BUF_LEN / 2)
			fx.loop_start = (wi - fx.loop_len) & FX_BUF_MASK
		case 15: // REVERSE (1/2 beat capture reversed)
			fx.loop_len = clamp_i32(i32(step_len * 4.0), 1024, FX_BUF_LEN / 2)
			fx.rev_anchor = wi
			fx.rev_pos = 0
		}
	}

	out_l := dry
	out_r := dry

	switch code {
	case 0, 16: // DRY / NO EFFECT
		// pass through
	case 1, 2, 3, 4, 14: // Beat repeater / loopers / retrigger
		ll := max(i32(64), fx.loop_len)
		idx := (fx.loop_start + i32(fx.loop_pos)) & FX_BUF_MASK
		// Tiny edge crossfade (16 samples) to avoid clicks
		s := fx.ring[idx]
		lp := i32(fx.loop_pos)
		if lp < 16 {
			s *= f32(lp) / 16.0
		} else if lp > ll - 16 {
			s *= f32(ll - lp) / 16.0
		}
		fx.loop_pos += 1.0
		if i32(fx.loop_pos) >= ll {fx.loop_pos = 0}
		out_l = s
		out_r = s
	case 5: // UNISON (wide detuned chorus)
		p_up := grain_pitch(fx, &fx.grain_phase, 1.012, f64(host_sr) * 0.045)
		p_dn := grain_pitch(fx, &fx.grain_phase2, 0.988, f64(host_sr) * 0.052)
		out_l = dry * 0.65 + p_up * 0.55 + p_dn * 0.20
		out_r = dry * 0.65 + p_dn * 0.55 + p_up * 0.20
	case 6: // UNISON LOW (sub octave + dry)
		sub := grain_pitch(fx, &fx.grain_phase, 0.5, f64(host_sr) * 0.065)
		det := grain_pitch(fx, &fx.grain_phase2, 0.992, f64(host_sr) * 0.045)
		out_l = dry * 0.62 + sub * 0.65 + det * 0.20
		out_r = dry * 0.62 + sub * 0.65 - det * 0.15
	case 7: // OCTAVE UP
		up := grain_pitch(fx, &fx.grain_phase, 2.0, f64(host_sr) * 0.040)
		out_l = up * 0.92 + dry * 0.15
		out_r = out_l
	case 8: // OCTAVE DOWN
		dn := grain_pitch(fx, &fx.grain_phase, 0.5, f64(host_sr) * 0.070)
		out_l = dn * 0.98 + dry * 0.12
		out_r = out_l
	case 9: // STUTTER 4 (16th-note 4x gated chop)
		fx.phase += 4.0 / (step_len * 4.0) // 16th note
		u := fx.phase - math.floor(fx.phase)
		gate: f32 = u < 0.45 ? 1.0 : 0.0
		if u > 0.40 && u < 0.45 {gate = f32((0.45 - u) / 0.05)}
		out_l = dry * gate
		out_r = out_l
	case 10: // STUTTER 3 (triplet gated chop)
		fx.phase += 3.0 / (step_len * 4.0)
		u := fx.phase - math.floor(fx.phase)
		gate: f32 = u < 0.50 ? 1.0 : 0.0
		if u > 0.44 && u < 0.50 {gate = f32((0.50 - u) / 0.06)}
		out_l = dry * gate
		out_r = out_l
	case 11, 12: // SCRATCH / SCRATCH FAST
		rate_hz := (code == 11) ? (f64(e.bpm) / 60.0) * 2.0 : (f64(e.bpm) / 60.0) * 4.0
		fx.phase += rate_hz / f64(host_sr)
		// Vinyl wobble velocity sweeping back and forth in delay buffer
		depth := (code == 11) ? f64(host_sr) * 0.055 : f64(host_sr) * 0.028
		delay := depth * (0.55 - 0.50 * math.cos(TAU * fx.phase)) + 12.0
		s := read_ring_lerp(fx, f64(wi) - delay)
		out_l = s * 1.15
		out_r = out_l
	case 13: // 6/8 QUANTIZE (dotted-eighth triplet slap/shuffle feel)
		fx.phase += 1.0
		d := clamp_f64(step_len * 1.5, 64.0, f64(FX_BUF_LEN / 2))
		slap := read_ring_lerp(fx, f64(wi) - d)
		u := math.mod(fx.phase / (step_len * 1.5), 1.0)
		gate: f32 = u < 0.68 ? 1.0 : 0.15
		out_l = (dry * 0.72 + slap * 0.58) * gate
		out_r = (dry * 0.58 + slap * 0.72) * gate
	case 15: // REVERSE
		ll := max(f64(256), f64(fx.loop_len))
		s := read_ring_lerp(fx, f64(fx.rev_anchor) - fx.rev_pos)
		if fx.rev_pos < 32 {s *= f32(fx.rev_pos / 32.0)}
		if fx.rev_pos > ll - 32 {s *= f32((ll - fx.rev_pos) / 32.0)}
		fx.rev_pos += 1.0
		if fx.rev_pos >= ll {
			fx.rev_anchor = wi
			fx.rev_pos = 0
		}
		out_l = s
		out_r = s
	}

	fx.write_idx = (wi + 1) & FX_BUF_MASK
	return out_l, out_r
}

// Renders `num_frames` interleaved stereo float32 frames into `out_stereo`.
// Must be called with `e.mu` held (or from single-threaded tests).
engine_render_locked :: proc "contextless" (e: ^Engine, out_stereo: []f32, num_frames, host_sr: i32) {
	sr_i := host_sr > 0 ? host_sr : 48000
	sr := f32(sr_i)
	e.last_host_sr = sr_i

	drain_mic_into_recording(e)

	dt_block := f32(num_frames) / sr
	e.anim_phase += dt_block * (e.bpm / 60.0)
	if e.toast_timer > 0 {
		e.toast_timer -= dt_block
		if e.toast_timer < 0 {e.toast_timer = 0}
	}

	master_gain := f32(e.master_volume) / 16.0
	master_gain *= master_gain * 0.85 + 0.15 // musical taper
	master_gain *= 0.72

	atk_inc := 1.0 / max(f32(1.0), sr * 0.0015) // 1.5 ms click-free attack
	rel_dec := 1.0 / max(f32(1.0), sr * 0.004)  // 4 ms choke/release
	scope_stride := max(i32(1), sr_i / 4800)

	peak: f32 = 0
	kick_peak: f32 = 0

	for f in 0 ..< num_frames {
		if e.is_playing {
			sequencer_tick(e, sr_i)
		} else {
			// When stopped, only live held FX (or none) applies.
			e.active_fx = (e.deck_fx != 0) ? e.deck_fx : ((e.live_fx >= 1 && e.live_fx <= 15) ? e.live_fx : 0)
		}

		mix: f32 = 0
		for &v in e.voices {
			if !v.active {continue}

			idx0 := i32(v.pos)
			idx1 := idx0 + 1
			if idx0 < 0 || idx0 >= POOL_SAMPLES {
				v.active = false
				continue
			}
			if idx1 >= POOL_SAMPLES || f64(idx1) >= v.end_pos {
				idx1 = idx0
			}
			frac := f32(v.pos - f64(idx0))
			s := e.sample_pool[idx0] + (e.sample_pool[idx1] - e.sample_pool[idx0]) * frac

			// Per-voice filter
			s = svf_process(&v.svf, s, v.cutoff, v.resonance, sr)

			// Authentic 12-bit DAC quantization character
			if e.lofi_12bit {
				s = math.round(s * 1024.0) / 1024.0
			}

			// Envelope & end-of-sample fade
			if v.releasing {
				v.env -= rel_dec
				if v.env <= 0 {
					v.active = false
					continue
				}
			} else {
				if v.env < 1.0 {
					v.env = min(f32(1.0), v.env + atk_inc)
				}
			}

			rem := v.reverse ? (v.pos - v.start_pos) : (v.end_pos - v.pos)
			edge_g: f32 = 1.0
			if rem < 24.0 {
				edge_g = clamp_f32(f32(rem / 24.0), 0.0, 1.0)
			}

			mix += s * v.volume * v.env * edge_g

			if v.reverse {
				v.pos -= v.rate
				if v.pos < v.start_pos {v.active = false}
			} else {
				v.pos += v.rate
				if v.pos >= v.end_pos {v.active = false}
			}
		}

		// Warm gentle bus glue (authentic PO-33 punch)
		mix = soft_clip(mix * 0.92)

		// Punch-in FX processor
		out_l, out_r := fx_process(e, mix, sr)
		out_l = soft_clip(out_l * master_gain)
		out_r = soft_clip(out_r * master_gain)

		if int(f * 2 + 1) < len(out_stereo) {
			out_stereo[f * 2] = out_l
			out_stereo[f * 2 + 1] = out_r
		}

		mono := (out_l + out_r) * 0.5
		a := abs(mono)
		if a > peak {peak = a}

		// Low-end envelope follower for the LCD boxer punch reaction!
		e.kick_lp += 0.025 * (mono - e.kick_lp)
		ka := abs(e.kick_lp)
		if ka > kick_peak {kick_peak = ka}

		e.scope_decim += 1
		if e.scope_decim >= scope_stride {
			e.scope_decim = 0
			e.scope[e.scope_idx] = mono
			e.scope_idx = (e.scope_idx + 1) % SCOPE_LEN
		}
	}

	// Smooth peak meters
	decay := math.exp(-dt_block * 11.0)
	e.output_level = max(peak, e.output_level * decay)
	e.kick_energy = max(clamp_f32(kick_peak * 2.4, 0, 1), e.kick_energy * math.exp(-dt_block * 14.0))
	e.beat_pulse *= math.exp(-dt_block * 10.0)
	ml := sync.atomic_load_explicit(&e.mic_level, .Relaxed) * math.exp(-dt_block * 9.0)
	sync.atomic_store_explicit(&e.mic_level, ml, .Relaxed)
}
