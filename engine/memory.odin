package poketop_engine

import "core:math"
import "core:sync"

// Compacts sample_pool so all non-empty slots lie contiguously from index 0.
// Stops any active voices referencing moved slots safely by updating or silencing them.
pool_compact :: proc "contextless" (e: ^Engine) {
	// Sort slot indices by current offset (simple insertion sort for 16 items).
	order: [NUM_SLOTS]i32
	count: i32 = 0
	for i in 0 ..< NUM_SLOTS {
		if e.slots[i].length > 0 {
			order[count] = i32(i)
			count += 1
		}
	}
	for i in 1 ..< count {
		key := order[i]
		j := i - 1
		for j >= 0 && e.slots[order[j]].offset > e.slots[key].offset {
			order[j + 1] = order[j]
			j -= 1
		}
		order[j + 1] = key
	}

	write_pos: i32 = 0
	for k in 0 ..< count {
		si := order[k]
		sl := &e.slots[si]
		old_off := sl.offset
		n := sl.length
		if write_pos != old_off {
			delta := f64(write_pos - old_off)
			for i in 0 ..< n {
				e.sample_pool[write_pos + i] = e.sample_pool[old_off + i]
			}
			sl.offset = write_pos
			for &v in e.voices {
				if v.active && v.slot == si {
					v.pos += delta
					v.start_pos += delta
					v.end_pos += delta
				}
			}
		}
		write_pos += n
	}
	e.pool_used = write_pos
}

silence_slot_voices :: proc "contextless" (e: ^Engine, slot_idx: i32) {
	for &v in e.voices {
		if v.active && v.slot == slot_idx {
			v.active = false
		}
	}
}

slot_clear :: proc "contextless" (e: ^Engine, slot_idx: i32) {
	if slot_idx < 0 || slot_idx >= NUM_SLOTS {return}
	silence_slot_voices(e, slot_idx)
	init_slot_defaults(&e.slots[slot_idx], slot_idx)
	pool_compact(e)
	e.sample_version += 1
}

// Replaces a slot with mono samples already at SAMPLE_RATE.
// Returns number of samples written (truncated cleanly if pool is nearly full).
slot_load_pcm :: proc "contextless" (
	e: ^Engine,
	slot_idx: i32,
	samples: []f32,
	name: string,
	auto_slice_drum: bool = true,
) -> i32 {
	if slot_idx < 0 || slot_idx >= NUM_SLOTS {return 0}
	silence_slot_voices(e, slot_idx)

	sl := &e.slots[slot_idx]
	was_drum := slot_idx >= MELODIC_SLOTS
	init_slot_defaults(sl, slot_idx)
	sl.is_drum = was_drum
	pool_compact(e)

	avail := POOL_SAMPLES - e.pool_used
	if avail <= 0 || len(samples) == 0 {
		e.sample_version += 1
		return 0
	}
	n := i32(len(samples))
	if n > avail {
		n = avail
	}
	off := e.pool_used
	for i in 0 ..< n {
		e.sample_pool[off + i] = clamp_f32(samples[i], -1.0, 1.0)
	}
	sl.offset = off
	sl.length = n
	e.pool_used = off + n
	set_cstr_buf(sl.name[:], name)

	if sl.is_drum {
		if auto_slice_drum {
			slot_auto_slice(e, slot_idx, false)
		} else {
			sl.slice_count = 1
			sl.slices[0].offset = 0
			sl.slices[0].length = n
		}
	} else {
		sl.slice_count = 1
		sl.slices[0].offset = 0
		sl.slices[0].length = n
	}
	e.sample_version += 1
	return n
}

// Allocates space at the end of sample_pool for a slot after clearing it (used by factory synth).
slot_alloc :: proc "contextless" (e: ^Engine, slot_idx: i32, num_samples: i32, name: string) -> (i32, i32) {
	if slot_idx < 0 || slot_idx >= NUM_SLOTS {return 0, 0}
	silence_slot_voices(e, slot_idx)
	sl := &e.slots[slot_idx]
	init_slot_defaults(sl, slot_idx)
	pool_compact(e)

	avail := POOL_SAMPLES - e.pool_used
	n := clamp_i32(num_samples, 0, avail)
	off := e.pool_used
	for i in 0 ..< n {
		e.sample_pool[off + i] = 0
	}
	sl.offset = off
	sl.length = n
	e.pool_used = off + n
	set_cstr_buf(sl.name[:], name)
	e.sample_version += 1
	return off, n
}

// Copies slot src into slot dst (both melodic or both drum, or slices).
slot_copy :: proc "contextless" (e: ^Engine, src_idx, dst_idx: i32) -> bool {
	if src_idx < 0 || src_idx >= NUM_SLOTS || dst_idx < 0 || dst_idx >= NUM_SLOTS {return false}
	if src_idx == dst_idx {return true}
	if e.slots[src_idx].length <= 0 {return false}

	src_len := e.slots[src_idx].length
	dst_old_len := e.slots[dst_idx].length
	avail_after := (POOL_SAMPLES - e.pool_used) + dst_old_len
	if src_len > avail_after {
		return false
	}

	silence_slot_voices(e, dst_idx)
	e.slots[dst_idx].length = 0
	pool_compact(e)

	src := e.slots[src_idx] // note: offset updated after compact
	dst := &e.slots[dst_idx]
	off := e.pool_used
	for i in 0 ..< src.length {
		e.sample_pool[off + i] = e.sample_pool[src.offset + i]
	}
	dst^ = src
	dst.offset = off
	dst.is_drum = dst_idx >= MELODIC_SLOTS
	e.pool_used = off + src.length
	if dst.is_drum && dst.slice_count <= 1 {
		slot_auto_slice(e, dst_idx, true)
	}
	e.sample_version += 1
	return true
}

// Auto-slices a drum slot into up to 16 slices using fast energy-onset detection,
// or divides evenly when `even_mode` is true (or when fewer than 3 transients exist).
slot_auto_slice :: proc "contextless" (e: ^Engine, slot_idx: i32, even_mode: bool) {
	if slot_idx < 0 || slot_idx >= NUM_SLOTS {return}
	sl := &e.slots[slot_idx]
	if sl.length <= 0 {return}

	for i in 0 ..< NUM_SLICES {
		sl.slices[i].offset = 0
		sl.slices[i].length = 0
		sl.slices[i].pitch = 0.5
		sl.slices[i].volume = 0.85
		sl.slices[i].cutoff = 0.5
		sl.slices[i].resonance = 0.12
	}

	if even_mode || sl.length < 1600 {
		count := NUM_SLICES
		if sl.length < 16 * 32 {
			count = int(max(i32(1), sl.length / 32))
		}
		for i in 0 ..< count {
			s := i32((i64(i) * i64(sl.length)) / i64(count))
			en := i32((i64(i + 1) * i64(sl.length)) / i64(count))
			sl.slices[i].offset = s
			sl.slices[i].length = max(i32(1), en - s)
		}
		sl.slice_count = i32(count)
		e.sample_version += 1
		return
	}

	// Short-time energy flux transient detector.
	hop: i32 = 128 // ~5.3 ms at 23,810 Hz
	min_gap: i32 = SAMPLE_RATE / 16 // ~62 ms minimum slice gap
	max_frames := sl.length / hop
	if max_frames < 8 {
		slot_auto_slice(e, slot_idx, true)
		return
	}

	// Measure global peak RMS so threshold adapts to recording loudness.
	peak_e: f32 = 0
	for f in 0 ..< max_frames {
		base := sl.offset + f * hop
		acc: f32 = 0
		for k in 0 ..< hop {
			s := e.sample_pool[base + k]
			acc += s * s
		}
		rms := math.sqrt(acc / f32(hop))
		if rms > peak_e {peak_e = rms}
	}
	if peak_e < 0.005 {
		slot_auto_slice(e, slot_idx, true)
		return
	}

	// Collect candidate onset positions (strength, sample_offset).
	MAX_CAND :: 64
	cand_pos: [MAX_CAND]i32
	cand_str: [MAX_CAND]f32
	cand_cnt: i32 = 0

	prev_fast: f32 = 0
	prev_slow: f32 = peak_e * 0.05
	last_pos: i32 = -min_gap

	for f in 0 ..< max_frames {
		base := sl.offset + f * hop
		acc: f32 = 0
		for k in 0 ..< hop {
			s := e.sample_pool[base + k]
			acc += s * s
		}
		rms := math.sqrt(acc / f32(hop))
		flux := rms - prev_fast * 0.65 - prev_slow * 0.45
		pos := f * hop
		if rms > peak_e * 0.08 && flux > peak_e * 0.075 && (pos - last_pos) >= min_gap {
			if cand_cnt < MAX_CAND {
				cand_pos[cand_cnt] = pos
				cand_str[cand_cnt] = flux
				cand_cnt += 1
				last_pos = pos
			}
		}
		prev_fast = prev_fast * 0.5 + rms * 0.5
		prev_slow = prev_slow * 0.92 + rms * 0.08
	}

	// Always include start (0) if first onset is far in.
	starts: [NUM_SLICES]i32
	n_starts: i32 = 0
	if cand_cnt == 0 || cand_pos[0] > hop * 4 {
		starts[0] = 0
		n_starts = 1
	}

	// If more than 16 candidates, keep strongest ones.
	if cand_cnt + n_starts > NUM_SLICES {
		// Sort candidates descending by strength.
		for i in 1 ..< cand_cnt {
			ks := cand_str[i]
			kp := cand_pos[i]
			j := i - 1
			for j >= 0 && cand_str[j] < ks {
				cand_str[j + 1] = cand_str[j]
				cand_pos[j + 1] = cand_pos[j]
				j -= 1
			}
			cand_str[j + 1] = ks
			cand_pos[j + 1] = kp
		}
	}

	take := min(cand_cnt, i32(NUM_SLICES) - n_starts)
	for i in 0 ..< take {
		starts[n_starts] = cand_pos[i]
		n_starts += 1
	}

	if n_starts < 3 {
		slot_auto_slice(e, slot_idx, true)
		return
	}

	// Sort starts ascending.
	for i in 1 ..< n_starts {
		kp := starts[i]
		j := i - 1
		for j >= 0 && starts[j] > kp {
			starts[j + 1] = starts[j]
			j -= 1
		}
		starts[j + 1] = kp
	}
	starts[0] = 0

	for i in 0 ..< n_starts {
		s := starts[i]
		en := (i + 1 < n_starts) ? starts[i + 1] : sl.length
		sl.slices[i].offset = s
		sl.slices[i].length = max(i32(1), en - s)
	}
	sl.slice_count = n_starts
	e.sample_version += 1
}

// Recording helpers: compact pool and stream directly into the tail.
record_start :: proc "contextless" (e: ^Engine, slot_idx: i32, latched: bool) {
	if slot_idx < 0 || slot_idx >= NUM_SLOTS {return}
	if e.is_recording {
		record_stop(e)
	}
	silence_slot_voices(e, slot_idx)
	e.slots[slot_idx].length = 0
	pool_compact(e)
	if POOL_SAMPLES - e.pool_used < 512 {
		set_toast(e, "FUL ", "MEMORY FULL")
		return
	}
	e.is_recording = true
	e.rec_slot = slot_idx
	e.rec_start_off = e.pool_used
	e.rec_written = 0
	e.rec_resample_ph = 0
	e.rec_latched = latched
	// Drain stale mic data.
	sync.atomic_store_explicit(&e.mic_read, sync.atomic_load_explicit(&e.mic_write, .Acquire), .Release)
	set_toast(e, "REC ", "RECORDING MIC")
}

record_stop :: proc "contextless" (e: ^Engine) {
	if !e.is_recording {return}
	e.is_recording = false
	e.rec_latched = false
	si := e.rec_slot
	written := e.rec_written
	if written < 256 {
		init_slot_defaults(&e.slots[si], si)
		set_toast(e, "END ", "TOO SHORT")
		e.sample_version += 1
		return
	}
	sl := &e.slots[si]
	init_slot_defaults(sl, si)
	sl.offset = e.rec_start_off
	sl.length = written
	e.pool_used = e.rec_start_off + written

	// Normalize gently if peak is audible so mic recordings match the mix.
	peak: f32 = 0
	for i in 0 ..< written {
		a := abs(e.sample_pool[sl.offset + i])
		if a > peak {peak = a}
	}
	if peak > 0.005 {
		gain := min(f32(6.0), 0.92 / peak)
		for i in 0 ..< written {
			e.sample_pool[sl.offset + i] = clamp_f32(e.sample_pool[sl.offset + i] * gain, -1.0, 1.0)
		}
	}
	// Apply short 2ms fade-in/fade-out to avoid clicks.
	fade := min(i32(48), written / 4)
	for i in 0 ..< fade {
		g := f32(i) / f32(fade)
		e.sample_pool[sl.offset + i] *= g
		e.sample_pool[sl.offset + written - 1 - i] *= g
	}

	if sl.is_drum {
		set_cstr_buf(sl.name[:], "MDRUM")
		slot_auto_slice(e, si, false)
	} else {
		set_cstr_buf(sl.name[:], "MICS")
		sl.slice_count = 1
		sl.slices[0].offset = 0
		sl.slices[0].length = written
	}
	e.active_slot = si
	e.sample_version += 1
	set_toast(e, "END ", "SAMPLE SAVED")
}

// Drains mono mic ring buffer and resamples linearly into SAMPLE_RATE during recording.
drain_mic_into_recording :: proc "contextless" (e: ^Engine) {
	w := sync.atomic_load_explicit(&e.mic_write, .Acquire)
	r := sync.atomic_load_explicit(&e.mic_read, .Relaxed)
	if !e.is_recording {
		sync.atomic_store_explicit(&e.mic_read, w, .Release)
		return
	}
	mic_sr := sync.atomic_load_explicit(&e.mic_sr, .Relaxed)
	if mic_sr <= 0 {mic_sr = 48000}
	step := f64(mic_sr) / f64(SAMPLE_RATE) // input samples per output sample

	avail_in := i32(w - r)
	if avail_in < 2 {return}

	for {
		i0 := i32(e.rec_resample_ph)
		if i0 + 1 >= avail_in {break}
		frac := f32(e.rec_resample_ph - f64(i0))
		s0 := e.mic_ring[(r + u32(i0)) & MIC_RING_MASK]
		s1 := e.mic_ring[(r + u32(i0 + 1)) & MIC_RING_MASK]
		val := s0 + (s1 - s0) * frac

		dst := e.rec_start_off + e.rec_written
		if dst >= POOL_SAMPLES {
			sync.atomic_store_explicit(&e.mic_read, r + u32(i0), .Release)
			record_stop(e)
			set_toast(e, "FUL ", "MEMORY FULL")
			return
		}
		e.sample_pool[dst] = clamp_f32(val, -1.0, 1.0)
		e.rec_written += 1
		e.rec_resample_ph += step
	}
	consumed := min(i32(e.rec_resample_ph), avail_in)
	if consumed > 0 {
		sync.atomic_store_explicit(&e.mic_read, r + u32(consumed), .Release)
		e.rec_resample_ph -= f64(consumed)
	}
}
