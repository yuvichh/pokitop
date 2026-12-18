package poketop_engine

// Returns the duration (in host audio frames) of step `step` (0..15), accounting for swing.
// Swing 0.0 = straight 50/50; Swing 1.0 = classic heavy 66/34 swing.
step_duration_frames :: proc "contextless" (bpm, swing: f32, step, host_sr: i32) -> f64 {
	base := (60.0 / f64(clamp_f32(bpm, 60.0, 240.0))) * f64(host_sr) * 0.25
	amt := f64(clamp_f32(swing, 0.0, 1.0)) * 0.34 // even step gets (1 + amt), odd gets (1 - amt)
	if (step & 1) == 0 {
		return base * (1.0 + amt)
	}
	return base * (1.0 - amt)
}

sequencer_fire_step :: proc "contextless" (e: ^Engine, step, host_sr: i32) {
	pat := &e.patterns[e.active_pattern]

	// Handle FX automation when WRITE + FX is held during playback.
	held_fx := (e.deck_fx != 0) ? e.deck_fx : e.live_fx
	if e.is_writing && held_fx != 0 {
		if held_fx == 16 {
			pat.fx[step] = 0 // Clear FX automation on this step
		} else {
			pat.fx[step] = u8(held_fx)
		}
	}

	// Determine effective FX for this step.
	if held_fx >= 1 && held_fx <= 15 {
		e.active_fx = held_fx
	} else if held_fx == 16 {
		e.active_fx = 0
	} else {
		e.active_fx = i32(pat.fx[step])
	}

	// Trigger all active notes across all 16 slots on this step.
	// Authentic PO-33 enforces 4-voice polyphony via voice stealing in voice_trigger.
	for si in 0 ..< NUM_SLOTS {
		n := &pat.notes[si][step]
		if n.active != 0 {
			voice_trigger(e, i32(si), i32(n.pad), host_sr, n)
		}
	}

	if (step % 4) == 0 {
		e.beat_pulse = 1.0
	} else if (step % 2) == 0 {
		e.beat_pulse = max(e.beat_pulse, f32(0.35))
	}
}

sequencer_tick :: proc "contextless" (e: ^Engine, host_sr: i32) {
	// Live FX override responds immediately mid-step too.
	held_fx := (e.deck_fx != 0) ? e.deck_fx : e.live_fx
	if held_fx >= 1 && held_fx <= 15 {
		e.active_fx = held_fx
	} else if held_fx == 16 {
		e.active_fx = 0
	} else {
		e.active_fx = i32(e.patterns[e.active_pattern].fx[e.current_step])
	}

	if !e.step_triggered {
		e.step_triggered = true
		sequencer_fire_step(e, e.current_step, host_sr)
	}
	dur := step_duration_frames(e.bpm, e.swing, e.current_step, host_sr)
	e.step_phase += 1.0
	if e.step_phase >= dur {
		e.step_phase -= dur
		e.current_step += 1
		if e.current_step >= NUM_STEPS {
			e.current_step = 0
			if e.chain_len > 1 {
				e.chain_pos = (e.chain_pos + 1) % e.chain_len
				e.active_pattern = i32(e.chain[e.chain_pos])
			}
		}
		sequencer_fire_step(e, e.current_step, host_sr)
	}
}

pattern_clear :: proc "contextless" (e: ^Engine, pat_idx: i32) {
	if pat_idx < 0 || pat_idx >= NUM_PATTERNS {return}
	e.patterns[pat_idx] = Pattern{}
}

pattern_copy :: proc "contextless" (e: ^Engine, src_idx, dst_idx: i32) {
	if src_idx < 0 || src_idx >= NUM_PATTERNS || dst_idx < 0 || dst_idx >= NUM_PATTERNS {return}
	if src_idx == dst_idx {return}
	e.patterns[dst_idx] = e.patterns[src_idx]
}

// Writes a parameter lock for the active slot on the given step (or current step while playing).
write_plock_for_knob :: proc "contextless" (e: ^Engine, step: i32, knob_idx: i32, val: f32) {
	n := &e.patterns[e.active_pattern].notes[e.active_slot][step]
	if n.active == 0 {
		return
	}
	switch e.param_mode {
	case .Tone:
		if knob_idx == 0 {
			n.plock_mask |= PLOCK_PITCH
			n.pitch = val
		} else {
			n.plock_mask |= PLOCK_VOL
			n.volume = val
		}
	case .Filter:
		if knob_idx == 0 {
			n.plock_mask |= PLOCK_CUTOFF
			n.cutoff = val
		} else {
			n.plock_mask |= PLOCK_RES
			n.resonance = val
		}
	case .Trim:
		if knob_idx == 0 {
			n.plock_mask |= PLOCK_START
			n.trim_start = val
		} else {
			n.plock_mask |= PLOCK_LEN
			n.trim_len = val
		}
	}
}
