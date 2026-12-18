package poketop_engine

import "core:math"

// Deterministic PRNG (xorshift32) for consistent, crunchy lo-fi factory samples.
Rng :: struct {
	state: u32,
}

rng_f32 :: proc "contextless" (r: ^Rng) -> f32 {
	x := r.state
	x ~= x << 13
	x ~= x >> 17
	x ~= x << 5
	r.state = x
	return (f32(x & 0xFFFFFF) / f32(0x800000)) - 1.0
}

soft_clip :: proc "contextless" (x: f32) -> f32 {
	// Fast Padé tanh approximation, warm & punchy.
	if x > 3.0 {return 1.0}
	if x < -3.0 {return -1.0}
	x2 := x * x
	return x * (27.0 + x2) / (27.0 + 9.0 * x2)
}

TAU :: f64(6.283185307179586476925286766559)

apply_short_fades :: proc "contextless" (buf: []f32) {
	n := len(buf)
	if n < 8 {return}
	fi := min(24, n / 8)
	fo := min(180, n / 3)
	for i in 0 ..< fi {
		buf[i] *= f32(i) / f32(fi)
	}
	for i in 0 ..< fo {
		buf[n - 1 - i] *= f32(i) / f32(fo)
	}
}

normalize_buf :: proc "contextless" (buf: []f32, target: f32 = 0.90) {
	peak: f32 = 0
	for s in buf {
		a := abs(s)
		if a > peak {peak = a}
	}
	if peak < 1e-5 {return}
	g := target / peak
	for &s in buf {
		s *= g
	}
}

// One-pole lowpass helper for synthesis shaping.
one_pole_lp :: proc "contextless" (state: ^f32, x, cutoff_hz: f32) -> f32 {
	a := clamp_f32(f32(TAU) * cutoff_hz / f32(SAMPLE_RATE), 0.001, 0.99)
	state^ += a * (x - state^)
	return state^
}

// One-pole highpass helper.
one_pole_hp :: proc "contextless" (state: ^f32, x, cutoff_hz: f32) -> f32 {
	return x - one_pole_lp(state, x, cutoff_hz)
}

synth_kick :: proc "contextless" (buf: []f32, f_start, f_end, pitch_decay, amp_decay, drive: f32, r: ^Rng) {
	ph: f64 = 0
	sr := f32(SAMPLE_RATE)
	for i in 0 ..< len(buf) {
		t := f32(i) / sr
		freq := f_end + (f_start - f_end) * math.exp(-t / pitch_decay)
		ph += TAU * f64(freq) / f64(SAMPLE_RATE)
		body := math.sin(f32(ph))
		click := rng_f32(r) * math.exp(-t / 0.004) * 0.35
		env := math.exp(-t / amp_decay)
		buf[i] = soft_clip((body + click) * drive) * env
	}
	apply_short_fades(buf)
}

synth_snare :: proc "contextless" (buf: []f32, tone_hz, decay, snap, noise_hp: f32, r: ^Rng) {
	ph: f64 = 0
	hp_st: f32 = 0
	lp_st: f32 = 0
	sr := f32(SAMPLE_RATE)
	for i in 0 ..< len(buf) {
		t := f32(i) / sr
		freq := tone_hz + 140.0 * math.exp(-t / 0.015)
		ph += TAU * f64(freq) / f64(SAMPLE_RATE)
		tone := math.sin(f32(ph)) * math.exp(-t / (decay * 0.42))
		n := one_pole_hp(&hp_st, rng_f32(r), noise_hp)
		n = one_pole_lp(&lp_st, n, 6800.0)
		noise := n * math.exp(-t / decay) * snap
		buf[i] = soft_clip((tone * 0.85 + noise) * 1.45)
	}
	apply_short_fades(buf)
}

synth_clap :: proc "contextless" (buf: []f32, decay: f32, r: ^Rng) {
	hp_st: f32 = 0
	lp_st: f32 = 0
	sr := f32(SAMPLE_RATE)
	for i in 0 ..< len(buf) {
		t := f32(i) / sr
		env: f32 = 0
		if t < 0.032 {
			// 3 classic micro-bursts
			slot := math.mod(t, 0.011)
			env = math.exp(-slot / 0.0035) * 0.9
		} else {
			env = math.exp(-(t - 0.032) / decay) * 0.95
		}
		n := one_pole_hp(&hp_st, rng_f32(r), 1100.0)
		n = one_pole_lp(&lp_st, n, 3800.0)
		buf[i] = soft_clip(n * env * 2.2)
	}
	apply_short_fades(buf)
}

synth_hat :: proc "contextless" (buf: []f32, decay, hp_hz, metal_mix: f32, r: ^Rng) {
	// 6 classic inharmonic metallic square partials
	freqs := [6]f64{298.0, 412.0, 523.0, 661.0, 811.0, 1093.0}
	hp_st: f32 = 0
	sr := f32(SAMPLE_RATE)
	for i in 0 ..< len(buf) {
		t := f32(i) / sr
		metal: f32 = 0
		for f in freqs {
			s := math.sin(TAU * f * f64(t))
			metal += s >= 0 ? 1.0 : -1.0
		}
		metal *= 0.16
		raw := metal * metal_mix + rng_f32(r) * (1.0 - metal_mix * 0.5)
		h := one_pole_hp(&hp_st, raw, hp_hz)
		buf[i] = clamp_f32(h * math.exp(-t / decay) * 1.15, -1.0, 1.0)
	}
	apply_short_fades(buf)
	normalize_buf(buf, 0.58)
}

synth_tom :: proc "contextless" (buf: []f32, f_start, f_end, decay: f32, r: ^Rng) {
	ph: f64 = 0
	sr := f32(SAMPLE_RATE)
	for i in 0 ..< len(buf) {
		t := f32(i) / sr
		freq := f_end + (f_start - f_end) * math.exp(-t / 0.035)
		ph += TAU * f64(freq) / f64(SAMPLE_RATE)
		s := math.sin(f32(ph)) + 0.18 * math.sin(f32(ph * 2.02)) + rng_f32(r) * math.exp(-t / 0.008) * 0.2
		buf[i] = soft_clip(s * 1.35) * math.exp(-t / decay)
	}
	apply_short_fades(buf)
}

synth_cowbell :: proc "contextless" (buf: []f32, f1, f2, decay: f32) {
	hp_st: f32 = 0
	lp_st: f32 = 0
	sr := f32(SAMPLE_RATE)
	for i in 0 ..< len(buf) {
		t := f32(i) / sr
		s1: f32 = math.sin(TAU * f64(f1) * f64(t)) >= 0 ? 1.0 : -1.0
		s2: f32 = math.sin(TAU * f64(f2) * f64(t)) >= 0 ? 1.0 : -1.0
		m := one_pole_hp(&hp_st, (s1 + s2) * 0.5, 450.0)
		m = one_pole_lp(&lp_st, m, 2400.0)
		buf[i] = soft_clip(m * 1.6) * math.exp(-t / decay)
	}
	apply_short_fades(buf)
}

synth_chord_stab :: proc "contextless" (buf: []f32, root_hz: f64, intervals: []f64, decay: f32, r: ^Rng, bright: f32) {
	lp_st: f32 = 0
	sr := f32(SAMPLE_RATE)
	for i in 0 ..< len(buf) {
		t := f32(i) / sr
		acc: f32 = 0
		for iv in intervals {
			f := root_hz * math.pow(2.0, iv / 12.0)
			// Warm Rhodes / lo-fi electric piano + subtle detuned second voice
			w1 := math.sin(TAU * f * f64(t))
			w2 := 0.35 * math.sin(TAU * f * 2.0 * f64(t)) * f64(math.exp(-t / 0.14))
			w3 := 0.16 * math.sin(TAU * f * 3.0 * f64(t)) * f64(math.exp(-t / 0.08))
			w4 := 0.22 * math.sin(TAU * (f * 1.004) * f64(t) + 0.7)
			acc += f32(w1 + w2 + w3 + w4)
		}
		acc /= f32(max(1, len(intervals)))
		// Subtle vinyl warmth
		acc += rng_f32(r) * 0.012
		cut := 650.0 + bright * 2800.0 * math.exp(-t / 0.18)
		acc = one_pole_lp(&lp_st, acc, cut)
		env := (1.0 - math.exp(-t / 0.008)) * math.exp(-t / decay)
		buf[i] = soft_clip(acc * 1.35) * env
	}
	apply_short_fades(buf)
}

// Populates all factory samples (~13.5s of the 40s pool, leaving ~26.5s free!)
// and 4 ready-to-play patterns.
factory_load :: proc "contextless" (e: ^Engine) {
	rng := Rng{state = 0x33A7F19D}
	e.pool_used = 0
	for i in 0 ..< NUM_SLOTS {
		init_slot_defaults(&e.slots[i], i32(i))
	}
	for &p in e.patterns {
		p = Pattern{}
	}

	sr := f32(SAMPLE_RATE)

	// --- MELODIC SLOTS 1..8 (indices 0..7), tuned to A (pad 5 = original pitch) ---

	// 1. BASS: warm saturated 808/sub bass (A2 = 110 Hz)
	{
		off, n := slot_alloc(e, 0, i32(sr * 1.05), "BASS")
		buf := e.sample_pool[off : off + n]
		ph: f64 = 0
		for i in 0 ..< len(buf) {
			t := f32(i) / sr
			freq := 110.0 + 38.0 * math.exp(-t / 0.018)
			ph += TAU * f64(freq) / f64(SAMPLE_RATE)
			s := math.sin(f32(ph)) + 0.30 * math.sin(f32(ph * 2.0)) * math.exp(-t / 0.28)
			s += 0.10 * math.sin(f32(ph * 3.0)) * math.exp(-t / 0.12)
			env := (1.0 - math.exp(-t / 0.005)) * math.exp(-t / 0.58)
			buf[i] = soft_clip(s * 1.8) * env
		}
		apply_short_fades(buf)
		normalize_buf(buf, 0.90)
		e.slots[0].slice_count = 1
		e.slots[0].slices[0].length = n
	}

	// 2. KEYS: dusty Rhodes electric piano (A3 = 220 Hz)
	{
		off, n := slot_alloc(e, 1, i32(sr * 1.05), "KEYS")
		buf := e.sample_pool[off : off + n]
		lp_st: f32 = 0
		for i in 0 ..< len(buf) {
			t := f32(i) / sr
			vib := 1.0 + 0.0025 * math.sin(TAU * 4.8 * f64(t))
			f := 220.0 * vib
			tine := math.sin(TAU * f * 4.0 * f64(t)) * f64(math.exp(-t / 0.045)) * 0.24
			body := math.sin(TAU * f * f64(t)) + 0.22 * math.sin(TAU * f * 2.0 * f64(t)) * f64(math.exp(-t / 0.25))
			s := one_pole_lp(&lp_st, f32(body + tine) + rng_f32(&rng) * 0.01, 2400.0)
			env := (1.0 - math.exp(-t / 0.006)) * math.exp(-t / 0.55)
			buf[i] = soft_clip(s * 1.25) * env
		}
		apply_short_fades(buf)
		normalize_buf(buf, 0.85)
		e.slots[1].slice_count = 1
		e.slots[1].slices[0].length = n
	}

	// 3. SYN: detuned dusty poly-saw pluck (A3 = 220 Hz)
	{
		off, n := slot_alloc(e, 2, i32(sr * 0.85), "SYN")
		buf := e.sample_pool[off : off + n]
		lp1: f32 = 0
		lp2: f32 = 0
		for i in 0 ..< len(buf) {
			t := f64(i) / f64(SAMPLE_RATE)
			saw1 := 2.0 * (t * 218.9 - math.floor(t * 218.9)) - 1.0
			saw2 := 2.0 * (t * 221.1 - math.floor(t * 221.1)) - 1.0
			saw3 := 2.0 * (t * 110.0 - math.floor(t * 110.0)) - 1.0
			s := f32(saw1 + saw2 + saw3 * 0.45) * 0.4
			cut := 420.0 + 3400.0 * math.exp(-f32(t) / 0.12)
			s = one_pole_lp(&lp1, s, cut)
			s = one_pole_lp(&lp2, s, cut)
			env := (1.0 - math.exp(-f32(t) / 0.004)) * math.exp(-f32(t) / 0.36)
			buf[i] = soft_clip(s * 1.65) * env
		}
		apply_short_fades(buf)
		normalize_buf(buf, 0.84)
		e.slots[2].slice_count = 1
		e.slots[2].slices[0].length = n
	}

	// 4. STAB: warm minor-9th jazz/house chord stab (Am9 @ A3)
	{
		off, n := slot_alloc(e, 3, i32(sr * 0.90), "STAB")
		buf := e.sample_pool[off : off + n]
		iv := [5]f64{0, 3, 7, 10, 14}
		synth_chord_stab(buf, 220.0, iv[:], 0.42, &rng, 0.95)
		normalize_buf(buf, 0.85)
		e.slots[3].slice_count = 1
		e.slots[3].slices[0].length = n
	}

	// 5. LEAD: punchy lo-fi square+triangle lead (A4 = 440 Hz)
	{
		off, n := slot_alloc(e, 4, i32(sr * 0.80), "LEAD")
		buf := e.sample_pool[off : off + n]
		lp_st: f32 = 0
		for i in 0 ..< len(buf) {
			t := f64(i) / f64(SAMPLE_RATE)
			vib := 1.0 + 0.007 * math.sin(TAU * 5.6 * t) * f64(clamp_f32(f32(t) * 3.0, 0, 1))
			f := 440.0 * vib
			sq: f32 = math.sin(TAU * f * t) >= 0.15 ? 0.8 : -0.8
			tri := f32(2.0 / math.PI * math.asin(math.sin(TAU * f * t)))
			s := one_pole_lp(&lp_st, sq * 0.45 + tri * 0.65, 2200.0 + 1800.0 * math.exp(-f32(t) / 0.1))
			env := (1.0 - math.exp(-f32(t) / 0.006)) * math.exp(-f32(t) / 0.38)
			buf[i] = soft_clip(s * 1.4) * env
		}
		apply_short_fades(buf)
		normalize_buf(buf, 0.80)
		e.slots[4].slice_count = 1
		e.slots[4].slices[0].length = n
	}

	// 6. BELL: crystalline FM kalimba/bell (A4 = 440 Hz)
	{
		off, n := slot_alloc(e, 5, i32(sr * 0.90), "BELL")
		buf := e.sample_pool[off : off + n]
		for i in 0 ..< len(buf) {
			t := f64(i) / f64(SAMPLE_RATE)
			idx := 2.4 * f64(math.exp(-f32(t) / 0.14))
			mod := math.sin(TAU * 440.0 * 3.0 * t) * idx
			car := math.sin(TAU * 440.0 * t + mod)
			env := (1.0 - math.exp(-f32(t) / 0.002)) * math.exp(-f32(t) / 0.40)
			buf[i] = f32(car) * env
		}
		apply_short_fades(buf)
		normalize_buf(buf, 0.82)
		e.slots[5].slice_count = 1
		e.slots[5].slices[0].length = n
	}

	// 7. VOX: formant-colored lo-fi vocal chop (A3 = 220 Hz)
	{
		off, n := slot_alloc(e, 6, i32(sr * 0.70), "VOX")
		buf := e.sample_pool[off : off + n]
		lp_st: f32 = 0
		for i in 0 ..< len(buf) {
			t := f64(i) / f64(SAMPLE_RATE)
			glide := 1.0 - 0.04 * f64(math.exp(-f32(t) / 0.04))
			f := 220.0 * glide
			// Approximate "ahh" vowel harmonics (F1~730, F2~1090, F3~2440)
			s := 0.55 * math.sin(TAU * f * t) +
				0.30 * math.sin(TAU * f * 2.0 * t) +
				0.72 * math.sin(TAU * f * 3.0 * t) +
				0.60 * math.sin(TAU * f * 5.0 * t) +
				0.28 * math.sin(TAU * f * 11.0 * t)
			breath := rng_f32(&rng) * 0.08 * math.exp(-f32(t) / 0.25)
			out := one_pole_lp(&lp_st, f32(s) * 0.45 + breath, 2800.0)
			env := (1.0 - math.exp(-f32(t) / 0.018)) * math.exp(-f32(t) / 0.34)
			buf[i] = soft_clip(out * 1.4) * env
		}
		apply_short_fades(buf)
		normalize_buf(buf, 0.82)
		e.slots[6].slice_count = 1
		e.slots[6].slices[0].length = n
	}

	// 8. PLK: crisp muted funk pluck (A3 = 220 Hz)
	{
		off, n := slot_alloc(e, 7, i32(sr * 0.55), "PLK")
		buf := e.sample_pool[off : off + n]
		lp_st: f32 = 0
		for i in 0 ..< len(buf) {
			t := f64(i) / f64(SAMPLE_RATE)
			f := 220.0
			s := math.sin(TAU * f * t) + 0.6 * math.sin(TAU * f * 2.0 * t) + 0.35 * math.sin(TAU * f * 3.0 * t) + 0.25 * math.sin(TAU * f * 5.0 * t)
			cut := 500.0 + 4200.0 * math.exp(-f32(t) / 0.05)
			out := one_pole_lp(&lp_st, f32(s) * 0.45 + rng_f32(&rng) * math.exp(-f32(t) / 0.004) * 0.5, cut)
			env := (1.0 - math.exp(-f32(t) / 0.002)) * math.exp(-f32(t) / 0.16)
			buf[i] = soft_clip(out * 1.6) * env
		}
		apply_short_fades(buf)
		normalize_buf(buf, 0.84)
		e.slots[7].slice_count = 1
		e.slots[7].slices[0].length = n
	}

	// Helper to allocate a 16-slice drum kit with custom per-slice durations.
	alloc_kit :: proc "contextless" (e: ^Engine, slot_idx: i32, name: string, durs: [16]f32) -> (i32, [16]i32, [16]i32) {
		lens: [16]i32
		offs: [16]i32
		total: i32 = 0
		for i in 0 ..< 16 {
			l := max(i32(400), i32(durs[i] * f32(SAMPLE_RATE)))
			offs[i] = total
			lens[i] = l
			total += l
		}
		base, got := slot_alloc(e, slot_idx, total, name)
		sl := &e.slots[slot_idx]
		sl.slice_count = 16
		for i in 0 ..< 16 {
			if offs[i] + lens[i] <= got {
				sl.slices[i].offset = offs[i]
				sl.slices[i].length = lens[i]
			} else {
				sl.slices[i].offset = 0
				sl.slices[i].length = 0
			}
		}
		return base, offs, lens
	}

	// 9. 808 KIT (slot 8)
	{
		durs := [16]f32{0.42, 0.28, 0.18, 0.09, 0.22, 0.24, 0.18, 0.11, 0.07, 0.05, 0.14, 0.34, 0.28, 0.24, 0.20, 0.26}
		base, offs, lens := alloc_kit(e, 8, "808", durs)
		s := proc "contextless" (e: ^Engine, b, o, l: i32) -> []f32 {return e.sample_pool[b + o : b + o + l]}
		synth_kick(s(e, base, offs[0], lens[0]), 165, 44, 0.028, 0.30, 1.9, &rng)   // Boom 808
		synth_kick(s(e, base, offs[1], lens[1]), 195, 52, 0.020, 0.16, 2.2, &rng)   // Punch kick
		synth_kick(s(e, base, offs[2], lens[2]), 210, 62, 0.014, 0.10, 1.7, &rng)   // Tight kick
		synth_cowbell(s(e, base, offs[3], lens[3]), 480, 1620, 0.022)               // Rimshot
		synth_snare(s(e, base, offs[4], lens[4]), 185, 0.13, 1.15, 1600, &rng)      // 808 snare
		synth_clap(s(e, base, offs[5], lens[5]), 0.13, &rng)                        // Clap
		synth_snare(s(e, base, offs[6], lens[6]), 220, 0.095, 1.35, 2200, &rng)     // Crisp snare
		synth_snare(s(e, base, offs[7], lens[7]), 240, 0.055, 0.75, 2500, &rng)     // Ghost snare
		synth_hat(s(e, base, offs[8], lens[8]), 0.032, 6200, 0.65, &rng)            // Closed hat
		synth_hat(s(e, base, offs[9], lens[9]), 0.020, 7400, 0.70, &rng)            // Tight hat
		synth_hat(s(e, base, offs[10], lens[10]), 0.075, 5600, 0.60, &rng)          // Pedal hat
		synth_hat(s(e, base, offs[11], lens[11]), 0.22, 5400, 0.72, &rng)           // Open hat
		synth_tom(s(e, base, offs[12], lens[12]), 135, 72, 0.18, &rng)              // Low tom
		synth_tom(s(e, base, offs[13], lens[13]), 190, 108, 0.15, &rng)             // Mid tom
		synth_tom(s(e, base, offs[14], lens[14]), 270, 158, 0.12, &rng)             // High tom
		synth_cowbell(s(e, base, offs[15], lens[15]), 540, 800, 0.14)               // 808 cowbell
	}

	// 10. BOOMB KIT (slot 9) - dusty lo-fi boom-bap (default drum kit!)
	{
		durs := [16]f32{0.30, 0.26, 0.20, 0.24, 0.20, 0.14, 0.22, 0.08, 0.08, 0.06, 0.28, 0.32, 0.11, 0.13, 0.18, 0.20}
		base, offs, lens := alloc_kit(e, 9, "BOOMB", durs)
		s := proc "contextless" (e: ^Engine, b, o, l: i32) -> []f32 {return e.sample_pool[b + o : b + o + l]}
		synth_kick(s(e, base, offs[0], lens[0]), 150, 48, 0.024, 0.17, 2.4, &rng)   // Dusty thump
		synth_kick(s(e, base, offs[1], lens[1]), 130, 42, 0.032, 0.21, 2.0, &rng)   // Warm sub kick
		synth_kick(s(e, base, offs[2], lens[2]), 175, 58, 0.016, 0.11, 1.8, &rng)   // Ghost kick
		synth_snare(s(e, base, offs[3], lens[3]), 165, 0.145, 1.25, 1200, &rng)     // Fat vinyl snare
		synth_snare(s(e, base, offs[4], lens[4]), 195, 0.11, 0.90, 1800, &rng)      // Brush snare
		synth_clap(s(e, base, offs[5], lens[5]), 0.06, &rng)                        // Tight snap
		synth_clap(s(e, base, offs[6], lens[6]), 0.12, &rng)                        // Lo-fi clap
		synth_cowbell(s(e, base, offs[7], lens[7]), 620, 1950, 0.018)               // Sidestick
		synth_hat(s(e, base, offs[8], lens[8]), 0.038, 4400, 0.35, &rng)            // Dusty CH
		synth_hat(s(e, base, offs[9], lens[9]), 0.024, 5200, 0.40, &rng)            // Shuffle CH
		synth_hat(s(e, base, offs[10], lens[10]), 0.18, 4200, 0.48, &rng)           // Dusty OH
		synth_hat(s(e, base, offs[11], lens[11]), 0.24, 3800, 0.85, &rng)           // Ride
		synth_hat(s(e, base, offs[12], lens[12]), 0.055, 3200, 0.08, &rng)          // Shaker
		synth_hat(s(e, base, offs[13], lens[13]), 0.085, 6800, 0.55, &rng)          // Tambourine
		synth_tom(s(e, base, offs[14], lens[14]), 230, 165, 0.11, &rng)             // Conga
		// Slice 15: vinyl scratch chirp
		{
			b := s(e, base, offs[15], lens[15])
			ph: f64 = 0
			for i in 0 ..< len(b) {
				t := f32(i) / sr
				freq := 320.0 + 980.0 * math.sin(f32(TAU) * t * 6.5) * math.exp(-t / 0.12)
				ph += TAU * f64(abs(freq)) / f64(SAMPLE_RATE)
				b[i] = soft_clip(math.sin(f32(ph)) * 1.9 + rng_f32(&rng) * 0.2) * math.exp(-t / 0.11)
			}
			apply_short_fades(b)
		}
		// Subtle warm tape saturation + lo-fi dust across the kit
		for i in 0 ..< 16 {
			b := s(e, base, offs[i], lens[i])
			lp: f32 = 0
			for &x in b {
				x = soft_clip(one_pole_lp(&lp, x, 6400.0) * 1.15)
			}
		}
	}

	// 11. PERC KIT (slot 10) - percussion & micro FX
	{
		durs := [16]f32{0.10, 0.09, 0.16, 0.14, 0.20, 0.17, 0.12, 0.07, 0.22, 0.09, 0.06, 0.16, 0.12, 0.24, 0.06, 0.30}
		base, offs, lens := alloc_kit(e, 10, "PERC", durs)
		s := proc "contextless" (e: ^Engine, b, o, l: i32) -> []f32 {return e.sample_pool[b + o : b + o + l]}
		synth_tom(s(e, base, offs[0], lens[0]), 660, 620, 0.032, &rng)              // Wood lo
		synth_tom(s(e, base, offs[1], lens[1]), 920, 880, 0.028, &rng)              // Wood hi
		synth_tom(s(e, base, offs[2], lens[2]), 290, 210, 0.09, &rng)               // Bongo lo
		synth_tom(s(e, base, offs[3], lens[3]), 420, 320, 0.075, &rng)              // Bongo hi
		synth_tom(s(e, base, offs[4], lens[4]), 210, 150, 0.13, &rng)               // Conga lo
		synth_tom(s(e, base, offs[5], lens[5]), 310, 235, 0.11, &rng)               // Conga hi
		synth_cowbell(s(e, base, offs[6], lens[6]), 1200, 1850, 0.05)               // Agogo
		synth_tom(s(e, base, offs[7], lens[7]), 2400, 2380, 0.018, &rng)            // Clave
		synth_cowbell(s(e, base, offs[8], lens[8]), 3100, 4650, 0.16)               // Triangle
		synth_hat(s(e, base, offs[9], lens[9]), 0.045, 2900, 0.1, &rng)             // Shaker 1
		synth_hat(s(e, base, offs[10], lens[10]), 0.028, 3800, 0.1, &rng)           // Shaker 2
		synth_kick(s(e, base, offs[11], lens[11]), 1800, 140, 0.045, 0.09, 1.8, &rng) // Laser
		synth_kick(s(e, base, offs[12], lens[12]), 900, 240, 0.02, 0.05, 1.6, &rng)   // Zap
		// Noise riser
		{
			b := s(e, base, offs[13], lens[13])
			hp: f32 = 0
			for i in 0 ..< len(b) {
				u := f32(i) / f32(len(b))
				b[i] = one_pole_hp(&hp, rng_f32(&rng), 800.0 + u * 4000.0) * u * u * 0.85
			}
			apply_short_fades(b)
		}
		synth_tom(s(e, base, offs[14], lens[14]), 1400, 400, 0.015, &rng)           // Pop
		synth_kick(s(e, base, offs[15], lens[15]), 110, 32, 0.12, 0.24, 2.0, &rng)  // Sub drop
	}

	// 12. CHOP KIT (slot 11) - 16 soulful jazzy chord chops in A minor / D minor
	{
		durs: [16]f32
		for &d in durs {d = 0.28}
		base, offs, lens := alloc_kit(e, 11, "CHOP", durs)
		s := proc "contextless" (e: ^Engine, b, o, l: i32) -> []f32 {return e.sample_pool[b + o : b + o + l]}
		chords := [8][4]f64{
			{0, 3, 7, 10},  // m7
			{0, 4, 7, 11},  // maj7
			{0, 3, 7, 14},  // m(add9)
			{0, 5, 7, 10},  // 7sus4
			{0, 3, 6, 10},  // m7b5
			{0, 4, 7, 14},  // maj9
			{0, 7, 10, 14}, // m9 open
			{0, 3, 10, 15}, // m7 inv
		}
		roots := [16]f64{220.0, 220.0, 261.63, 293.66, 174.61, 174.61, 196.00, 164.81, 220.0, 246.94, 261.63, 329.63, 293.66, 261.63, 196.00, 164.81}
		for i in 0 ..< 16 {
			c := chords[i % 8]
			bright := f32(0.55 + 0.45 * f32(i % 4) / 3.0)
			synth_chord_stab(s(e, base, offs[i], lens[i]), roots[i], c[:], 0.18, &rng, bright)
		}
	}

	// Slots 13..16 (indices 12..15) intentionally stay empty for instant recording / WAV import!

	// --- FACTORY PATTERNS (1..4) ---
	set_step :: proc "contextless" (e: ^Engine, pat, slot, step, pad: i32) {
		e.patterns[pat].notes[slot][step] = Step_Note{
			active = 1,
			pad    = u8(pad),
		}
	}

	// Pattern 1: Dusty Lo-Fi Boom-Bap (92 BPM, slight swing)
	{
		p: i32 = 0
		// BOOMB drum kit (slot 9): 0=kick, 2=ghost, 3=snare, 8=CH, 9=shuf CH, 10=OH
		set_step(e, p, 9, 0, 0)
		set_step(e, p, 9, 2, 8)
		set_step(e, p, 9, 4, 3)
		set_step(e, p, 9, 6, 9)
		set_step(e, p, 9, 7, 2)
		set_step(e, p, 9, 8, 8)
		set_step(e, p, 9, 9, 0)
		set_step(e, p, 9, 10, 0)
		set_step(e, p, 9, 12, 3)
		set_step(e, p, 9, 14, 10)
		set_step(e, p, 9, 15, 9)

		// 808 hats layer (slot 8) for crisp pocket
		for st in 0 ..< 16 {
			if st % 2 == 0 {
				set_step(e, p, 8, i32(st), (st % 4 == 0) ? 8 : 9)
			}
		}
		e.patterns[p].notes[8][14].pad = 11

		// BASS (slot 0, A minor scale, pad 4 = A)
		set_step(e, p, 0, 0, 4) // A
		set_step(e, p, 0, 7, 4) // A
		set_step(e, p, 0, 9, 3) // G
		set_step(e, p, 0, 10, 2) // F
		set_step(e, p, 0, 14, 1) // E

		// CHOP (slot 11)
		set_step(e, p, 11, 0, 0)
		set_step(e, p, 11, 6, 2)
		set_step(e, p, 11, 10, 4)
		set_step(e, p, 11, 13, 6)
	}

	// Pattern 2: Dusty Variation B (fills + melody)
	{
		p: i32 = 1
		set_step(e, p, 9, 0, 0)
		set_step(e, p, 9, 3, 2)
		set_step(e, p, 9, 4, 3)
		set_step(e, p, 9, 6, 8)
		set_step(e, p, 9, 8, 1)
		set_step(e, p, 9, 10, 0)
		set_step(e, p, 9, 12, 6)
		set_step(e, p, 9, 14, 3)
		set_step(e, p, 9, 15, 15) // scratch chirp fill

		set_step(e, p, 0, 0, 2) // F
		set_step(e, p, 0, 6, 2)
		set_step(e, p, 0, 8, 3) // G
		set_step(e, p, 0, 12, 4) // A

		set_step(e, p, 11, 0, 4)
		set_step(e, p, 11, 4, 5)
		set_step(e, p, 11, 8, 6)
		set_step(e, p, 11, 12, 7)

		set_step(e, p, 1, 2, 11) // Rhodes high A
		set_step(e, p, 1, 10, 9) // F
		set_step(e, p, 1, 14, 8) // E
	}

	// Pattern 3: Classic House / Disco (great at 120 BPM)
	{
		p: i32 = 2
		for st in ([4]i32{0, 4, 8, 12}) {
			set_step(e, p, 8, st, 1) // 4-on-the-floor
		}
		set_step(e, p, 8, 2, 11)
		set_step(e, p, 8, 6, 11)
		set_step(e, p, 8, 10, 11)
		set_step(e, p, 8, 14, 11)

		set_step(e, p, 9, 4, 6) // clap
		set_step(e, p, 9, 12, 6)

		set_step(e, p, 0, 0, 4)
		set_step(e, p, 0, 3, 4)
		set_step(e, p, 0, 6, 6)
		set_step(e, p, 0, 8, 7)
		set_step(e, p, 0, 11, 6)
		set_step(e, p, 0, 14, 3)

		set_step(e, p, 3, 0, 4) // Am9 stab
		set_step(e, p, 3, 6, 4)
		set_step(e, p, 3, 10, 6)
		set_step(e, p, 3, 14, 3)
	}

	// Pattern 4: Electro / Synth Pocket
	{
		p: i32 = 3
		set_step(e, p, 8, 0, 0)
		set_step(e, p, 8, 4, 4)
		set_step(e, p, 8, 6, 0)
		set_step(e, p, 8, 10, 0)
		set_step(e, p, 8, 12, 4)
		set_step(e, p, 8, 14, 15) // cowbell

		set_step(e, p, 10, 2, 9)
		set_step(e, p, 10, 5, 11) // laser
		set_step(e, p, 10, 8, 10)
		set_step(e, p, 10, 13, 12) // zap

		set_step(e, p, 2, 0, 4)
		set_step(e, p, 2, 2, 6)
		set_step(e, p, 2, 4, 8)
		set_step(e, p, 2, 8, 7)
		set_step(e, p, 2, 10, 6)
		set_step(e, p, 2, 12, 4)
		set_step(e, p, 2, 15, 3)

		set_step(e, p, 5, 0, 11)
		set_step(e, p, 5, 6, 8)
		set_step(e, p, 5, 12, 6)
	}

	// Set tasteful default state (BOOMB kit selected so finger drumming pops right away!)
	e.active_slot = 9
	e.active_pattern = 0
	e.chain_len = 2
	e.chain_pos = 0
	e.chain[0] = 0
	e.chain[1] = 1
	e.bpm = 92.0
	e.bpm_preset_idx = 0
	e.swing = 0.24
	e.master_volume = 13
	e.lofi_12bit = true
	e.param_mode = .Tone
	e.scale_mode = .A_Minor
	e.current_step = 0
	e.step_phase = 0
	e.sample_version += 1
}
