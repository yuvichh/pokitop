package poketop_ui

import pe "pk:engine"

WAVE_SAMPLES :: 160
MAX_POINTERS :: 16

Target_Kind :: enum i32 {
	None,
	HW_Button,
	Knob,
	FX_Pad,
	Trim_Handle,
	Param_Slider,
	Seq_Slider,
	UI_Click,
}

Pointer :: struct {
	active:       bool,
	id:           i32,
	kind:         Target_Kind,
	idx:          i32,
	start_x:      f32,
	start_y:      f32,
	last_x:       f32,
	last_y:       f32,
}

// Host actions returned out of input handling so `poketop_ui` stays 100% OS-independent.
Host_Action :: struct {
	open_wav_picker: bool,
	wav_slot:        i32,
	request_mic:     bool,
	dirty_save:      bool,
}

State :: struct {
	tab:             Deck_Tab,
	deck_open:       bool,
	guide_open:      bool,
	reset_armed:     bool,
	time_sec:        f32,
	last_knob_tap:   [2]f32,

	layout:          Layout,
	snap:            pe.Snapshot,
	wave_mins:       [WAVE_SAMPLES]f32,
	wave_maxs:       [WAVE_SAMPLES]f32,
	last_wave_ver:   u32,
	last_wave_slot:  i32,

	pointers:        [MAX_POINTERS]Pointer,
	btn_press_cnt:   [23]i32,
	fx_press_cnt:    [17]i32,

	banner_text:     [40]u8,
	banner_timer:    f32,

	in_l, in_t, in_r, in_b: f32,
	density:         f32,
	width, height:   f32,

	draw_list:       Draw_List,
}

state_init :: proc "contextless" (st: ^State, e: ^pe.Engine, w, h, density: f32) {
	st^ = State{}
	st.density = max(f32(1.0), density)
	st.width = max(f32(100), w)
	st.height = max(f32(100), h)
	st.last_wave_ver = max(u32)
	st.last_wave_slot = -1
	st.last_knob_tap = {-10, -10}
	state_sync(st, e, 0)
}

state_show_banner :: proc "contextless" (st: ^State, msg: string) {
	n := min(len(msg), len(st.banner_text) - 1)
	for i in 0 ..< n {st.banner_text[i] = msg[i]}
	for i in n ..< len(st.banner_text) {st.banner_text[i] = 0}
	st.banner_timer = 2.2
}

state_sync :: proc "contextless" (st: ^State, e: ^pe.Engine, dt: f32) {
	st.time_sec += dt
	if st.banner_timer > 0 {
		st.banner_timer = max(f32(0), st.banner_timer - dt)
	}
	pe.poketop_snapshot(e, &st.snap)
	if st.snap.sample_version != st.last_wave_ver || st.snap.active_slot != st.last_wave_slot {
		st.last_wave_ver = st.snap.sample_version
		st.last_wave_slot = st.snap.active_slot
		pe.poketop_get_slot_waveform(e, st.snap.active_slot, &st.wave_mins[0], &st.wave_maxs[0], WAVE_SAMPLES)
	}
	compute_layout(&st.layout, st.width, st.height, st.density, st.in_l, st.in_t, st.in_r, st.in_b, st.deck_open, &st.snap)
}

press_hw_btn :: proc "contextless" (st: ^State, e: ^pe.Engine, id: i32, act: ^Host_Action) {
	if id < 0 || id >= 23 {return}
	st.btn_press_cnt[id] += 1
	if st.btn_press_cnt[id] == 1 {
		pe.poketop_button(e, id, 1)
		act.dirty_save = true
		if id == i32(pe.Button.Record) {
			act.request_mic = true
		}
	}
}

release_hw_btn :: proc "contextless" (st: ^State, e: ^pe.Engine, id: i32) {
	if id < 0 || id >= 23 {return}
	if st.btn_press_cnt[id] > 0 {
		st.btn_press_cnt[id] -= 1
		if st.btn_press_cnt[id] == 0 {
			pe.poketop_button(e, id, 0)
		}
	}
}

press_fx_pad :: proc "contextless" (st: ^State, e: ^pe.Engine, fx: i32) {
	if fx < 1 || fx > 16 {return}
	st.fx_press_cnt[fx] += 1
	if st.fx_press_cnt[fx] == 1 {
		pe.poketop_set_live_fx(e, fx)
	}
}

release_fx_pad :: proc "contextless" (st: ^State, e: ^pe.Engine, fx: i32) {
	if fx < 1 || fx > 16 {return}
	if st.fx_press_cnt[fx] > 0 {
		st.fx_press_cnt[fx] -= 1
		if st.fx_press_cnt[fx] == 0 {
			// Fall back to another held FX pad if any, else 0.
			next: i32 = 0
			for k := i32(16); k >= 1; k -= 1 {
				if st.fx_press_cnt[k] > 0 {next = k; break}
			}
			pe.poketop_set_live_fx(e, next)
		}
	}
}

apply_param_slider :: proc "contextless" (e: ^pe.Engine, idx: i32, norm: f32) {
	v := clamp_f32_ui(norm, 0, 1)
	switch idx {
	case 0: pe.poketop_set_param_mode(e, 0); pe.poketop_knob_set(e, 0, v)
	case 1: pe.poketop_set_param_mode(e, 0); pe.poketop_knob_set(e, 1, v)
	case 2: pe.poketop_set_param_mode(e, 1); pe.poketop_knob_set(e, 0, v)
	case 3: pe.poketop_set_param_mode(e, 1); pe.poketop_knob_set(e, 1, v)
	}
}

apply_seq_slider :: proc "contextless" (e: ^pe.Engine, idx: i32, norm: f32) {
	v := clamp_f32_ui(norm, 0, 1)
	switch idx {
	case 0: pe.poketop_set_bpm(e, 60.0 + v * 180.0)
	case 1: pe.poketop_set_swing(e, v)
	case 2: pe.poketop_set_master_volume(e, 1 + i32(v * 15.0 + 0.5))
	}
}

find_pointer :: proc "contextless" (st: ^State, pid: i32) -> ^Pointer {
	for &p in st.pointers {
		if p.active && p.id == pid {return &p}
	}
	return nil
}

alloc_pointer :: proc "contextless" (st: ^State, pid: i32) -> ^Pointer {
	if existing := find_pointer(st, pid); existing != nil {return existing}
	for &p in st.pointers {
		if !p.active {
			p = Pointer{active = true, id = pid}
			return &p
		}
	}
	return nil
}

// action: 0=down, 1=move, 2=up, 3=cancel
handle_touch :: proc "contextless" (st: ^State, e: ^pe.Engine, pid, action: i32, x, y: f32) -> Host_Action {
	act := Host_Action{}
	l := &st.layout

	if action == 2 || action == 3 {
		ptr := find_pointer(st, pid)
		if ptr == nil {return act}
		switch ptr.kind {
		case .HW_Button:
			release_hw_btn(st, e, ptr.idx)
		case .FX_Pad:
			release_fx_pad(st, e, ptr.idx)
		case .Knob:
			// Double-tap resets knob if finger barely moved
			dx := abs(x - ptr.start_x)
			dy := abs(y - ptr.start_y)
			if action == 2 && dx < 10 * st.density && dy < 10 * st.density {
				if st.time_sec - st.last_knob_tap[ptr.idx] < 0.34 {
					pe.poketop_knob_reset(e, ptr.idx)
					act.dirty_save = true
					st.last_knob_tap[ptr.idx] = -10
				} else {
					st.last_knob_tap[ptr.idx] = st.time_sec
				}
			}
		case .None, .Trim_Handle, .Param_Slider, .Seq_Slider, .UI_Click:
		}
		ptr.active = false
		return act
	}

	if action == 1 {
		ptr := find_pointer(st, pid)
		if ptr == nil {return act}
		dx := x - ptr.last_x
		dy := y - ptr.last_y
		ptr.last_x = x
		ptr.last_y = y

		switch ptr.kind {
		case .Knob:
			delta := (-dy + dx * 0.35) / (145.0 * st.density)
			if abs(delta) > 0.0005 {
				pe.poketop_knob_delta(e, ptr.idx, delta)
				act.dirty_save = true
			}
		case .Param_Slider:
			r := l.param_sliders[ptr.idx]
			norm := (x - (r.x + 8 * st.density)) / max(f32(10), r.w - 16 * st.density)
			apply_param_slider(e, ptr.idx, norm)
			act.dirty_save = true
		case .Seq_Slider:
			r := l.seq_sliders[ptr.idx]
			norm := (x - (r.x + 6 * st.density)) / max(f32(10), r.w - 12 * st.density)
			apply_seq_slider(e, ptr.idx, norm)
			act.dirty_save = true
		case .Trim_Handle:
			wr := l.wave_rect
			nx := clamp_f32_ui((x - wr.x) / max(f32(1), wr.w), 0, 1)
			if ptr.idx == 1 {
				ns := min(nx, st.snap.trim_end - 0.015)
				rem := max(f32(0.01), 1.0 - ns)
				nl := clamp_f32_ui((st.snap.trim_end - ns) / rem, 0.015, 1.0)
				pe.poketop_set_trim(e, ns, nl)
			} else if ptr.idx == 2 {
				ne := max(nx, st.snap.trim_start + 0.015)
				rem := max(f32(0.01), 1.0 - st.snap.trim_start)
				nl := clamp_f32_ui((ne - st.snap.trim_start) / rem, 0.015, 1.0)
				pe.poketop_set_trim(e, st.snap.trim_start, nl)
			}
			act.dirty_save = true
		case .HW_Button:
			// Slide-trigger pads cleanly; give tiny hysteresis around active button
			hit: i32 = -1
			for i in 0 ..< i32(23) {
				if rect_contains(l.buttons[i], x, y) {hit = i; break}
			}
			if hit != ptr.idx {
				if hit < 0 {
					expanded := rect_inset(l.buttons[ptr.idx], -8 * st.density)
					if rect_contains(expanded, x, y) {return act}
				}
				release_hw_btn(st, e, ptr.idx)
				if hit >= 0 {
					ptr.idx = hit
					press_hw_btn(st, e, hit, &act)
				} else {
					ptr.kind = .None
				}
			}
		case .FX_Pad:
			hit: i32 = 0
			for i in 0 ..< i32(16) {
				if rect_contains(l.fx_pads[i], x, y) {hit = i + 1; break}
			}
			if hit != ptr.idx {
				release_fx_pad(st, e, ptr.idx)
				if hit > 0 {
					ptr.idx = hit
					press_fx_pad(st, e, hit)
				} else {
					ptr.kind = .None
				}
			}
		case .None, .UI_Click:
		}
		return act
	}

	// ---- ACTION DOWN ----
	ptr := alloc_pointer(st, pid)
	if ptr == nil {return act}
	ptr.start_x = x
	ptr.start_y = y
	ptr.last_x = x
	ptr.last_y = y

	// Guide overlay intercepts all taps while open
	if st.guide_open {
		if rect_contains(l.guide_close, x, y) || !rect_contains(l.guide_rect, x, y) {
			st.guide_open = false
		}
		ptr.kind = .UI_Click
		return act
	}

	// Modal deck on phone portrait intercepts touches inside deck (tapping outside closes it)
	if l.deck_visible && l.deck_is_modal {
		if rect_contains(l.deck_close, x, y) || !rect_contains(l.deck_rect, x, y) {
			st.deck_open = false
			st.reset_armed = false
			ptr.kind = .UI_Click
			return act
		}
		handle_deck_down(st, e, ptr, x, y, &act)
		return act
	}

	// Non-modal Studio Deck hit test
	if l.deck_visible && rect_contains(l.deck_rect, x, y) {
		handle_deck_down(st, e, ptr, x, y, &act)
		return act
	}

	// Phone portrait top utility bar
	if l.show_top_bar {
		if rect_contains(l.btn_deck, x, y) {
			st.deck_open = !st.deck_open
			ptr.kind = .UI_Click
			return act
		}
		if rect_contains(l.btn_wav_top, x, y) {
			act.open_wav_picker = true
			act.wav_slot = st.snap.active_slot
			ptr.kind = .UI_Click
			return act
		}
		if rect_contains(l.btn_guide_top, x, y) {
			st.guide_open = true
			ptr.kind = .UI_Click
			return act
		}
	}

	// Rotary knobs A & B
	for k in 0 ..< i32(2) {
		if rect_contains(l.knobs[k], x, y) {
			ptr.kind = .Knob
			ptr.idx = k
			return act
		}
	}

	// 23 tactile hardware buttons (simultaneous multi-touch!)
	for i in 0 ..< i32(23) {
		if rect_contains(l.buttons[i], x, y) {
			ptr.kind = .HW_Button
			ptr.idx = i
			press_hw_btn(st, e, i, &act)
			return act
		}
	}

	// Tapping outside reset disarms confirmation
	st.reset_armed = false
	ptr.kind = .None
	return act
}

handle_deck_down :: proc "contextless" (st: ^State, e: ^pe.Engine, ptr: ^Pointer, x, y: f32, act: ^Host_Action) {
	l := &st.layout
	s := &st.snap

	// Tab switches
	for i in 0 ..< i32(4) {
		if rect_contains(l.deck_tabs[i], x, y) {
			st.tab = Deck_Tab(i)
			st.reset_armed = false
			ptr.kind = .UI_Click
			return
		}
	}

	switch st.tab {
	case .Sample:
		if rect_contains(l.btn_audition, x, y) {
			pe.poketop_trigger_pad(e, s.active_pad, 1)
			ptr.kind = .UI_Click
			return
		}
		if rect_contains(l.btn_rec, x, y) {
			act.request_mic = true
			pe.poketop_toggle_record(e, s.active_slot)
			act.dirty_save = true
			ptr.kind = .UI_Click
			return
		}
		if rect_contains(l.btn_import, x, y) {
			act.open_wav_picker = true
			act.wav_slot = s.active_slot
			ptr.kind = .UI_Click
			return
		}
		if rect_contains(l.btn_clear_slot, x, y) {
			pe.poketop_clear_slot(e, s.active_slot)
			act.dirty_save = true
			ptr.kind = .UI_Click
			return
		}
		for m in 0 ..< i32(3) {
			if rect_contains(l.mode_btns[m], x, y) {
				pe.poketop_set_param_mode(e, m)
				ptr.kind = .UI_Click
				return
			}
		}
		if rect_contains(l.btn_lofi, x, y) {
			pe.poketop_set_lofi(e, s.lofi_12bit == 0 ? 1 : 0)
			act.dirty_save = true
			ptr.kind = .UI_Click
			return
		}
		if rect_contains(l.btn_scale, x, y) {
			pe.poketop_set_scale_mode(e, (s.scale_mode + 1) % 4)
			act.dirty_save = true
			ptr.kind = .UI_Click
			return
		}
		if s.active_slot >= 8 && s.slot_has_audio[s.active_slot] != 0 {
			if rect_contains(l.btn_autoslice, x, y) {
				pe.poketop_auto_slice(e, s.active_slot, 0)
				act.dirty_save = true
				ptr.kind = .UI_Click
				return
			}
			if rect_contains(l.btn_even16, x, y) {
				pe.poketop_auto_slice(e, s.active_slot, 1)
				act.dirty_save = true
				ptr.kind = .UI_Click
				return
			}
		}
		if rect_contains(l.wave_rect, x, y) && s.slot_has_audio[s.active_slot] != 0 {
			wr := l.wave_rect
			sx := wr.x + s.trim_start * wr.w
			ex := wr.x + s.trim_end * wr.w
			ds := abs(x - sx)
			de := abs(x - ex)
			if min(ds, de) < 26 * st.density {
				ptr.kind = .Trim_Handle
				ptr.idx = ds <= de ? 1 : 2
				return
			}
			if s.active_slot >= 8 {
				nx := clamp_f32_ui((x - wr.x) / max(f32(1), wr.w), 0, 1)
				for i in 0 ..< i32(16) {
					if nx >= s.slice_starts[i] && nx <= s.slice_ends[i] && s.slice_ends[i] > s.slice_starts[i] {
						pe.poketop_trigger_pad(e, i, 1)
						ptr.kind = .UI_Click
						return
					}
				}
			}
			ptr.kind = .Trim_Handle
			ptr.idx = ds <= de ? 1 : 2
			return
		}
		for i in 0 ..< i32(4) {
			if rect_contains(l.param_sliders[i], x, y) {
				ptr.kind = .Param_Slider
				ptr.idx = i
				r := l.param_sliders[i]
				apply_param_slider(e, i, (x - (r.x + 8 * st.density)) / max(f32(10), r.w - 16 * st.density))
				act.dirty_save = true
				return
			}
		}

	case .Seq:
		for p in 0 ..< i32(16) {
			if rect_contains(l.pat_btns[p], x, y) {
				pe.poketop_select_pattern(e, p)
				ptr.kind = .UI_Click
				return
			}
		}
		if rect_contains(l.btn_pat_cpy, x, y) {
			dst := (s.active_pattern + 1) % 16
			pe.poketop_copy_pattern(e, s.active_pattern, dst)
			pe.poketop_select_pattern(e, dst)
			act.dirty_save = true
			ptr.kind = .UI_Click
			return
		}
		if rect_contains(l.btn_pat_clr, x, y) {
			pe.poketop_clear_pattern(e, s.active_pattern)
			act.dirty_save = true
			ptr.kind = .UI_Click
			return
		}
		if rect_contains(l.btn_chn_add, x, y) {
			pe.poketop_append_chain(e, s.active_pattern)
			act.dirty_save = true
			ptr.kind = .UI_Click
			return
		}
		if rect_contains(l.btn_chn_clr, x, y) {
			pe.poketop_clear_chain(e)
			act.dirty_save = true
			ptr.kind = .UI_Click
			return
		}
		for r in 0 ..< l.seq_row_count {
			slot := l.seq_row_slots[r]
			if rect_contains(l.seq_row_rects[r], x, y) {
				pe.poketop_select_slot(e, slot)
				ptr.kind = .UI_Click
				return
			}
			for st_i in 0 ..< i32(16) {
				if rect_contains(l.seq_cells[r][st_i], x, y) {
					pe.poketop_toggle_step(e, slot, st_i, -1)
					act.dirty_save = true
					ptr.kind = .UI_Click
					return
				}
			}
		}
		for i in 0 ..< i32(3) {
			if rect_contains(l.seq_sliders[i], x, y) {
				ptr.kind = .Seq_Slider
				ptr.idx = i
				r := l.seq_sliders[i]
				apply_seq_slider(e, i, (x - (r.x + 6 * st.density)) / max(f32(10), r.w - 12 * st.density))
				act.dirty_save = true
				return
			}
		}

	case .FX:
		for i in 0 ..< i32(16) {
			if rect_contains(l.fx_pads[i], x, y) {
				ptr.kind = .FX_Pad
				ptr.idx = i + 1
				press_fx_pad(st, e, i + 1)
				return
			}
		}

	case .Slots:
		for i in 0 ..< i32(16) {
			if rect_contains(l.slot_cards[i], x, y) {
				pe.poketop_select_slot(e, i)
				if s.slot_has_audio[i] == 0 {
					act.open_wav_picker = true
					act.wav_slot = i
				} else {
					st.tab = .Sample
				}
				ptr.kind = .UI_Click
				return
			}
		}
		if rect_contains(l.btn_guide_deck, x, y) {
			st.guide_open = true
			ptr.kind = .UI_Click
			return
		}
		if rect_contains(l.btn_reset, x, y) {
			if st.reset_armed {
				pe.poketop_factory_reset(e)
				st.reset_armed = false
				act.dirty_save = true
				state_show_banner(st, "FACTORY KIT RESTORED")
			} else {
				st.reset_armed = true
				state_show_banner(st, "TAP RESET AGAIN TO CONFIRM")
			}
			ptr.kind = .UI_Click
			return
		}
	}
	st.reset_armed = false
	ptr.kind = .UI_Click
}
