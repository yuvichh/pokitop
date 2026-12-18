package poketop_engine

import "core:math"
import "core:testing"

@(test)
test_factory_and_audio_output :: proc(t: ^testing.T) {
	e := poketop_create()
	defer poketop_destroy(e)
	testing.expect(t, e != nil, "engine created")

	snap: Snapshot
	poketop_snapshot(e, &snap)
	testing.expect(t, snap.used_seconds > 10.0 && snap.used_seconds < 26.0, "factory kit leaves plenty of free memory")
	testing.expect(t, snap.slot_has_audio[0] == 1, "melodic slot 1 populated")
	testing.expect(t, snap.slot_has_audio[9] == 1, "drum slot 10 populated")
	testing.expect(t, snap.slot_has_audio[15] == 0, "slot 16 empty for recording")
	testing.expect(t, snap.pattern_has_notes[0] == 1, "pattern 1 populated")
	testing.expect(t, snap.pattern_has_notes[3] == 1, "pattern 4 populated")

	// Trigger pad 1 (kick on default slot 9 BOOMB) and verify finite non-silent output.
	poketop_button(e, i32(Button.Pad_1), 1)
	poketop_button(e, i32(Button.Pad_1), 0)

	buf := make([]f32, 4096 * 2)
	defer delete(buf)
	poketop_render(e, raw_data(buf), 4096, 48000)

	peak: f32 = 0
	for s in buf {
		testing.expect(t, !math.is_nan(s) && !math.is_inf(s), "no NaN/Inf in render")
		if abs(s) > peak {peak = abs(s)}
	}
	testing.expect(t, peak > 0.1, "kick renders audible output")
}

@(test)
test_sequencer_exact_120bpm_and_chain :: proc(t: ^testing.T) {
	e := poketop_create()
	defer poketop_destroy(e)

	poketop_set_bpm(e, 120.0)
	poketop_set_swing(e, 0.0)
	poketop_select_pattern(e, 0)
	poketop_append_chain(e, 1) // chain: [0, 1]

	poketop_button(e, i32(Button.Play), 1)
	poketop_button(e, i32(Button.Play), 0)

	// At 120 BPM, 48 kHz: 1 sixteenth note = 6000 frames; 16 steps = 96000 frames.
	block := make([]f32, 256 * 2)
	defer delete(block)
	for _ in 0 ..< 400 { // 102,400 frames -> into pattern 1 step 1
		poketop_render(e, raw_data(block), 256, 48000)
	}
	snap: Snapshot
	poketop_snapshot(e, &snap)
	testing.expect_value(t, snap.active_pattern, i32(1))
	testing.expect_value(t, snap.current_step, i32(1))
}

@(test)
test_combos_and_modes :: proc(t: ^testing.T) {
	e := poketop_create()
	defer poketop_destroy(e)

	// Tap FX cycles TON -> FLT -> TRM -> TON
	for expected in ([3]i32{1, 2, 0}) {
		poketop_button(e, i32(Button.FX), 1)
		poketop_button(e, i32(Button.FX), 0)
		snap: Snapshot
		poketop_snapshot(e, &snap)
		testing.expect_value(t, snap.param_mode, expected)
	}

	// Hold SOUND + PAD 3 selects melodic slot index 2
	poketop_button(e, i32(Button.Sound), 1)
	poketop_button(e, i32(Button.Pad_3), 1)
	poketop_button(e, i32(Button.Pad_3), 0)
	poketop_button(e, i32(Button.Sound), 0)
	snap: Snapshot
	poketop_snapshot(e, &snap)
	testing.expect_value(t, snap.active_slot, i32(2))
	testing.expect_value(t, snap.latch_mode, i32(Latch_Mode.None))

	// Tap BPM cycles 80 -> 120 -> 140
	poketop_button(e, i32(Button.BPM), 1)
	poketop_button(e, i32(Button.BPM), 0)
	poketop_snapshot(e, &snap)
	testing.expect_value(t, snap.bpm, f32(80.0))
	poketop_button(e, i32(Button.BPM), 1)
	poketop_button(e, i32(Button.BPM), 0)
	poketop_snapshot(e, &snap)
	testing.expect_value(t, snap.bpm, f32(120.0))
	poketop_button(e, i32(Button.BPM), 1)
	poketop_button(e, i32(Button.BPM), 0)
	poketop_snapshot(e, &snap)
	testing.expect_value(t, snap.bpm, f32(140.0))
}

@(test)
test_all_16_punch_in_fx_stable :: proc(t: ^testing.T) {
	e := poketop_create()
	defer poketop_destroy(e)

	poketop_button(e, i32(Button.Play), 1)
	poketop_button(e, i32(Button.Play), 0)
	buf := make([]f32, 2048 * 2)
	defer delete(buf)

	for fx in 1 ..= 16 {
		poketop_set_live_fx(e, i32(fx))
		poketop_render(e, raw_data(buf), 2048, 48000)
		for s in buf {
			testing.expect(t, !math.is_nan(s) && !math.is_inf(s), "FX produces finite audio")
		}
	}
	poketop_set_live_fx(e, 0)
}

@(test)
test_mic_record_and_auto_slice :: proc(t: ^testing.T) {
	e := poketop_create()
	defer poketop_destroy(e)

	// Record 0.8s of 4 sharp impulses into empty drum slot 15
	poketop_toggle_record(e, 15)
	chunk := make([]f32, 480)
	defer delete(chunk)
	out := make([]f32, 480 * 2)
	defer delete(out)
	for b in 0 ..< 80 { // 38,400 samples @ 48 kHz = 0.8s
		for i in 0 ..< 480 {
			g := b * 480 + i
			local := g % 9600
			chunk[i] = local < 400 ? math.sin(f32(local) * 0.25) * 0.9 : 0.0
		}
		poketop_push_mic(e, raw_data(chunk), 480, 48000)
		poketop_render(e, raw_data(out), 480, 48000)
	}
	poketop_toggle_record(e, 15)

	snap: Snapshot
	poketop_snapshot(e, &snap)
	testing.expect_value(t, snap.is_recording, i32(0))
	testing.expect_value(t, snap.slot_has_audio[15], u8(1))
	testing.expect(t, snap.slot_slice_count[15] >= 4, "auto-slicer detected drum transients")
	testing.expectf(t, snap.slot_durations[15] > 0.65 && snap.slot_durations[15] < 0.85, "resampled duration accurate, got %.4f used=%.2f slices=%d", snap.slot_durations[15], snap.used_seconds, snap.slot_slice_count[15])
}

@(test)
test_wav_and_snapshot_roundtrip :: proc(t: ^testing.T) {
	e := poketop_create()
	defer poketop_destroy(e)

	// Export slot 0 (BASS) to WAV and import into slot 14
	need := poketop_export_wav(e, 0, nil, 0)
	testing.expect(t, need > 1000, "WAV export size valid")
	wav := make([]u8, int(need))
	defer delete(wav)
	written := poketop_export_wav(e, 0, raw_data(wav), need)
	testing.expect_value(t, written, need)

	ok := poketop_load_wav(e, 14, raw_data(wav), written, "BASS2")
	testing.expect_value(t, ok, i32(1))

	// Serialize full project state and restore into a fresh engine
	poketop_set_bpm(e, 108.0)
	poketop_set_master_volume(e, 11)
	sneed := poketop_serialize(e, nil, 0)
	blob := make([]u8, int(sneed))
	defer delete(blob)
	sw := poketop_serialize(e, raw_data(blob), sneed)
	testing.expect_value(t, sw, sneed)

	e2 := poketop_create()
	defer poketop_destroy(e2)
	poketop_clear_slot(e2, 0)
	testing.expect_value(t, poketop_deserialize(e2, raw_data(blob), sw), i32(1))

	s2: Snapshot
	poketop_snapshot(e2, &s2)
	testing.expect_value(t, s2.bpm, f32(108.0))
	testing.expect_value(t, s2.master_volume, i32(11))
	testing.expect_value(t, s2.slot_has_audio[0], u8(1))
	testing.expect_value(t, s2.slot_has_audio[14], u8(1))

	// Clear slot 0 compacts pool cleanly
	before := s2.used_seconds
	poketop_clear_slot(e2, 0)
	poketop_snapshot(e2, &s2)
	testing.expect(t, s2.used_seconds < before - 0.8, "clearing slot frees sample memory")
}
