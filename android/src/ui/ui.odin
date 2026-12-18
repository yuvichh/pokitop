package poketop_ui

import "core:math"
import pe "pk:engine"

FX_SHORT := [16]string{
	"LP16", "LP12", "LP32", "LP64",
	"UNIS", "ULOW", "OCT+", "OCT-",
	"STT4", "STT3", "SCRT", "SCR+",
	"6/8Q", "RETR", "REV",  "CLR",
}

FX_FULL := [16]string{
	"LOOP 16",    "LOOP 12",    "LOOP SHORT", "LOOP TINY",
	"UNISON",     "UNISON LOW", "OCTAVE UP",  "OCTAVE DN",
	"STUTTER 4",  "STUTTER 3",  "SCRATCH",    "SCRATCH HI",
	"6/8 QUANT",  "RETRIGGER",  "REVERSE",    "NO EFFECT",
}

SCALE_SHORT := [4]string{"AMIN", "CHRM", "CMAJ", "PENT"}
MODE_NAMES  := [3]string{"TON", "FLT", "TRM"}
TAB_NAMES   := [4]string{"SAMPLE", "SEQ", "FX", "SLOTS"}

is_held_ui :: proc "contextless" (s: ^pe.Snapshot, b: pe.Button) -> bool {
	return (s.held_buttons & (u32(1) << u32(b))) != 0
}

draw_chip :: proc "contextless" (dl: ^Draw_List, r: Rect, label: string, tint: Color, filled: bool, dp: f32) {
	rad := 5 * dp
	if filled {
		draw_rect(dl, r, rad, tint)
	} else {
		draw_rect(dl, r, rad, with_alpha(COL_DECK_CARD_HI, 0.82))
		draw_rect_stroke(dl, r, rad, max(f32(1.0), 0.9 * dp), with_alpha(tint, 0.48))
	}
	sc := clamp_f32_ui(min((r.w - 8 * dp) / max(f32(1), f32(len(label)) * 6.0), r.h * 0.42 / 7.0), 0.95 * dp, 1.55 * dp)
	draw_text(dl, label, r.x + r.w * 0.5, r.y + r.h * 0.5, sc, filled ? COL_BACKDROP : tint, 0.5, 0.5)
}

build_frame :: proc "contextless" (st: ^State) {
	dl := &st.draw_list
	dl_reset(dl)
	l := &st.layout
	s := &st.snap
	dp := l.dp

	// Full backdrop
	draw_rect(dl, Rect{0, 0, l.width, l.height}, 0, COL_BACKDROP)

	// Phone portrait top utility bar
	if l.show_top_bar {
		by := l.btn_deck.y + l.btn_deck.h * 0.5
		dot_col := s.is_recording != 0 ? COL_LED_RED : COL_ORANGE
		draw_circle(dl, l.safe.x + 14 * dp, by, 3.8 * dp, dot_col)
		draw_text(dl, "POKETOP", l.safe.x + 23 * dp, by, 1.45 * dp, COL_TEXT_PRI, 0.0, 0.5)
		draw_chip(dl, l.btn_deck, st.deck_open ? "CLOSE" : "DECK", COL_ORANGE, st.deck_open, dp)
		draw_chip(dl, l.btn_wav_top, "WAV", COL_TEXT_PRI, false, dp)
		draw_chip(dl, l.btn_guide_top, "?", COL_TEXT_SEC, false, dp)
	}

	// Main PO-33 K.O! PCB hardware unit
	draw_hardware(dl, l, s, dp)

	// Studio Deck (inline on tablet/landscape, slide-up modal sheet on phone portrait)
	if l.deck_visible {
		if l.deck_is_modal {
			draw_rect(dl, Rect{0, 0, l.width, l.height}, 0, Color{0, 0, 0, 0.56})
		}
		draw_deck(dl, st, dp)
	}

	// Guide modal overlay
	if st.guide_open {
		draw_guide(dl, l, dp)
	}

	// Floating status banner
	if st.banner_timer > 0 {
		msg := cstr_slice(st.banner_text[:])
		if len(msg) > 0 {
			sc := 1.25 * dp
			tw := text_width(msg, sc) + 26 * dp
			th := 26 * dp
			br := Rect{(l.width - tw) * 0.5, l.safe.y + 12 * dp, tw, th}
			draw_rect(dl, br, th * 0.5, with_alpha(COL_DECK_CARD_HI, 0.96), 8 * dp)
			draw_rect_stroke(dl, br, th * 0.5, 1.1 * dp, COL_ORANGE)
			draw_text(dl, msg, br.x + br.w * 0.5, br.y + br.h * 0.5, sc, COL_TEXT_PRI, 0.5, 0.5)
		}
	}
}

draw_hardware :: proc "contextless" (dl: ^Draw_List, l: ^Layout, s: ^pe.Snapshot, dp: f32) {
	// Perforated break-off hanger tab
	if l.show_tab {
		t := l.hw_tab
		draw_rect(dl, Rect{t.x, t.y, t.w, t.h + 6 * dp}, 9 * dp, COL_PCB_BODY)
		draw_rect_stroke(dl, Rect{t.x, t.y, t.w, t.h + 6 * dp}, 9 * dp, 1.0 * dp, COL_PCB_EDGE)
		// Lanyard pill cutout
		lw := t.w * 0.22
		lh := t.h * 0.34
		lr := Rect{t.x + (t.w - lw) * 0.5, t.y + (t.h - lh) * 0.45, lw, lh}
		draw_rect(dl, lr, lh * 0.5, COL_BACKDROP)
		draw_rect_stroke(dl, lr, lh * 0.5, 1.0 * dp, with_alpha(COL_COPPER_GOLD, 0.52))
		// Stamps
		tsc := clamp_f32_ui(t.h * 0.24 / 7.0, 0.85 * dp, 1.2 * dp)
		draw_text(dl, "PO-33", t.x + t.w * 0.10, t.y + t.h * 0.46, tsc, COL_SILK_DIM, 0.0, 0.5)
		draw_text(dl, "K.O!", t.x + t.w * 0.90, t.y + t.h * 0.46, tsc, COL_ORANGE, 1.0, 0.5)
		// Perforated snap dots
		dots := 16
		for i in 0 ..< dots {
			dx := t.x + 12 * dp + (t.w - 24 * dp) * f32(i) / f32(dots - 1)
			draw_circle(dl, dx, t.y + t.h - 1 * dp, 1.3 * dp, COL_BACKDROP)
		}
	}

	b := l.hw_body
	rad := (l.show_tab ? 10.0 : 14.0) * dp
	// Soft drop shadow
	draw_rect(dl, Rect{b.x + 2 * dp, b.y + 8 * dp, b.w, b.h}, rad, Color{0, 0, 0, 0.65}, 14 * dp)
	// Matte black PCB base
	draw_rect(dl, b, rad, COL_PCB_BODY)
	draw_rect_stroke(dl, b, rad, 1.15 * dp, COL_PCB_EDGE)

	// Subtle PCB copper trace lines
	xs := [4]f32{0.055, 0.115, 0.885, 0.945}
	for xf in xs {
		draw_line(dl, b.x + b.w * xf, b.y + b.h * 0.07, b.x + b.w * xf, b.y + b.h * 0.93, 0.9 * dp, COL_PCB_TRACE)
	}
	ys := [3]f32{0.34, 0.66, 0.83}
	for yf in ys {
		draw_line(dl, b.x + b.w * 0.03, b.y + b.h * yf, b.x + b.w * 0.97, b.y + b.h * yf, 0.9 * dp, COL_PCB_TRACE)
	}

	// 4 ENIG gold corner mounting vias
	ins := 9.5 * dp
	corners := [4][2]f32{
		{b.x + ins, b.y + ins},
		{b.x + b.w - ins, b.y + ins},
		{b.x + ins, b.y + b.h - ins},
		{b.x + b.w - ins, b.y + b.h - ins},
	}
	for c in corners {
		draw_circle(dl, c[0], c[1], 3.8 * dp, with_alpha(COL_COPPER_GOLD, 0.55))
		draw_circle(dl, c[0], c[1], 1.8 * dp, COL_BACKDROP)
	}

	// Decorative bottom SMD resistors
	for i in 0 ..< 5 {
		rx := b.x + b.w * 0.22 + f32(i) * 14 * dp
		ry := b.y + b.h - 6.5 * dp
		draw_rect(dl, Rect{rx, ry, 6 * dp, 2.4 * dp}, 0.5 * dp, with_alpha(COL_SOLDER, 0.35))
		draw_rect(dl, Rect{rx + 1.6 * dp, ry, 2.8 * dp, 2.4 * dp}, 0.3 * dp, Color{0, 0, 0, 0.85})
	}

	// Left IN & right OUT 3.5mm jack metallic side tabs
	draw_rect(dl, Rect{b.x, b.y + b.h * 0.16, 2.8 * dp, 18 * dp}, 1 * dp, with_alpha(COL_SOLDER, 0.5))
	draw_rect(dl, Rect{b.x + b.w - 2.8 * dp, b.y + b.h * 0.16, 2.8 * dp, 18 * dp}, 1 * dp, with_alpha(COL_SOLDER, 0.5))

	// Top silkscreen strip: MIC capsule, PO-33 K.O!, speaker grille
	ts := l.top_strip
	tcy := ts.y + ts.h * 0.5
	mic_col := s.is_recording != 0 ? COL_LED_RED : Color{0.24, 0.24, 0.26, 1.0}
	if s.is_recording != 0 {
		draw_circle(dl, ts.x + 6 * dp, tcy, 8 * dp, with_alpha(COL_LED_RED, 0.5), 5 * dp)
	}
	draw_circle(dl, ts.x + 6 * dp, tcy, 4.6 * dp, with_alpha(COL_SOLDER, 0.55))
	draw_circle(dl, ts.x + 6 * dp, tcy, 3.4 * dp, mic_col)
	draw_text(dl, "MIC", ts.x + 14 * dp, tcy, 1.0 * dp, s.is_recording != 0 ? COL_LED_RED : COL_SILK_DIM, 0.0, 0.5)

	bsc := clamp_f32_ui(ts.w / 210.0, 1.0 * dp, 1.5 * dp)
	mid_x := ts.x + ts.w * 0.5
	draw_text(dl, "PO-33", mid_x - 3 * dp, tcy, bsc, COL_SILK_WHITE, 1.0, 0.5)
	draw_text(dl, "K.O!", mid_x + 3 * dp, tcy, bsc, COL_ORANGE, 0.0, 0.5)

	// Speaker hole matrix on right
	for ry in 0 ..< 3 {
		for rx in 0 ..< 4 {
			draw_circle(dl, ts.x + ts.w - f32(4 - rx) * 3.8 * dp, tcy + f32(ry - 1) * 3.4 * dp, 1.0 * dp, with_alpha(COL_SILK_DIM, 0.48))
		}
	}

	// Iconic LCD screen
	draw_lcd(dl, l.lcd_rect, s, dp)

	// Mode & free-memory legend strip below LCD
	lg := l.legend_rect
	lcy := lg.y + lg.h * 0.5
	lsc := 0.92 * dp
	for i in 0 ..< 3 {
		draw_text(dl, MODE_NAMES[i], lg.x + f32(i) * 24 * dp, lcy, lsc, s.param_mode == i32(i) ? COL_ORANGE : with_alpha(COL_SILK_DIM, 0.55), 0.0, 0.5)
	}
	if s.latch_mode != 0 {
		lname: string = "LATCH"
		switch s.latch_mode {
		case i32(pe.Latch_Mode.Sound): lname = "SOUND LATCH"
		case i32(pe.Latch_Mode.Pattern): lname = "PAT LATCH"
		case i32(pe.Latch_Mode.BPM): lname = "BPM LATCH"
		case i32(pe.Latch_Mode.Record): lname = "REC ARMED"
		case i32(pe.Latch_Mode.FX): lname = "FX LATCH"
		}
		pw := text_width(lname, 0.85 * dp) + 10 * dp
		pr := Rect{lg.x + (lg.w - pw) * 0.5, lg.y, pw, lg.h}
		draw_rect(dl, pr, pr.h * 0.5, COL_ORANGE)
		draw_text(dl, lname, pr.x + pr.w * 0.5, lcy, 0.85 * dp, COL_BACKDROP, 0.5, 0.5)
	} else {
		hint := (is_held_ui(s, .BPM) || s.latch_mode == i32(pe.Latch_Mode.BPM)) ? "A:SWG B:BPM 1-16:VOL" : "HOLD FX/SND/PAT + PAD"
		if lg.w > 220 * dp {
			draw_text(dl, hint, lg.x + lg.w * 0.5, lcy, 0.82 * dp, with_alpha(COL_SILK_DIM, 0.72), 0.5, 0.5)
		}
	}
	fbuf: [16]u8
	rem := max(f32(0), s.total_seconds - s.used_seconds)
	fs := fmt_dec1(fbuf[:], rem)
	n := len(fs)
	if n < len(fbuf) {fbuf[n] = 'S'; n += 1}
	draw_text(dl, string(fbuf[:n]), lg.x + lg.w, lcy, lsc, COL_SILK_DIM, 1.0, 0.5)

	// Function buttons Row 0
	draw_hw_button(dl, l.buttons[i32(pe.Button.Sound)], "SOUND", "SND", s.btn_leds[0], is_held_ui(s, .Sound), true, COL_ORANGE, dp)
	draw_hw_button(dl, l.buttons[i32(pe.Button.Pattern)], "PAT", "PAT", s.btn_leds[1], is_held_ui(s, .Pattern), true, COL_ORANGE, dp)
	draw_hw_button(dl, l.buttons[i32(pe.Button.BPM)], "BPM", "BPM", s.btn_leds[2], is_held_ui(s, .BPM), true, COL_MELODIC, dp)

	// Knobs A & B
	bpm_mod := is_held_ui(s, .BPM) || s.latch_mode == i32(pe.Latch_Mode.BPM)
	lbl_a, lbl_b: string
	bip_a := false
	if bpm_mod {
		lbl_a = "A:SWG"; lbl_b = "B:BPM"
	} else {
		switch s.param_mode {
		case 0: lbl_a = "A:PTC"; lbl_b = "B:VOL"; bip_a = true
		case 1: lbl_a = "A:CUT"; lbl_b = "B:RES"; bip_a = true
		case:   lbl_a = "A:STR"; lbl_b = "B:LEN"
		}
	}
	draw_knob(dl, l.knobs[0], l.knob_centers[0][0], l.knob_centers[0][1], l.knob_radius, s.knob_a, bip_a, lbl_a, dp)
	draw_knob(dl, l.knobs[1], l.knob_centers[1][0], l.knob_centers[1][1], l.knob_radius, s.knob_b, false, lbl_b, dp)

	// Subtle divider between Melodic (1-8) and Drum (9-16) when SOUND is held/latched
	snd_mod := is_held_ui(s, .Sound) || s.latch_mode == i32(pe.Latch_Mode.Sound)
	if snd_mod {
		dy := (l.buttons[4].y + l.buttons[4].h + l.buttons[8].y) * 0.5
		draw_line(dl, l.buttons[0].x, dy, l.buttons[3].x + l.buttons[3].w, dy, 1.0 * dp, with_alpha(COL_COPPER_GOLD, 0.55))
	}

	// Pads 1..16
	fx_mod := is_held_ui(s, .FX) || s.latch_mode == i32(pe.Latch_Mode.FX)
	pat_mod := is_held_ui(s, .Pattern) || s.latch_mode == i32(pe.Latch_Mode.Pattern)
	rec_mod := is_held_ui(s, .Record) || s.latch_mode == i32(pe.Latch_Mode.Record)
	for pad in 0 ..< 16 {
		nbuf: [4]u8
		num_s := fmt_u32(nbuf[:], i32(pad + 1))
		sub: string = ""
		sbuf: [8]u8
		accent := s.active_slot < 8 ? COL_MELODIC : COL_ORANGE
		if fx_mod {
			sub = FX_SHORT[pad]
			accent = COL_LED_AMBER
		} else if snd_mod {
			nm := cstr_slice(s.slot_names[pad][:])
			sub = nm == "---" ? (pad < 8 ? "MEL" : "DRM") : nm
			accent = pad < 8 ? COL_MELODIC : COL_DRUM
		} else if pat_mod {
			sbuf[0] = 'P'
			ps := fmt_u32(sbuf[1:], i32(pad + 1))
			ln := 1 + len(ps)
			if s.pattern_has_notes[pad] != 0 && ln < len(sbuf) {sbuf[ln] = '*'; ln += 1}
			sub = string(sbuf[:ln])
			accent = COL_ORANGE
		} else if bpm_mod {
			sbuf[0] = 'V'
			vs := fmt_u32(sbuf[1:], i32(pad + 1))
			sub = string(sbuf[:1 + len(vs)])
			accent = COL_MELODIC
		} else if rec_mod {
			sub = s.slot_has_audio[pad] != 0 ? "OVR" : "FREE"
			accent = COL_LED_RED
		} else if s.active_slot < 8 && pad == 4 {
			sub = "ROOT"
			accent = COL_MELODIC
		}
		draw_hw_button(dl, l.buttons[pad], sub, num_s, s.pad_leds[pad], is_held_ui(s, pe.Button(pad)), false, accent, dp)
	}

	// Column 4 function buttons
	draw_hw_button(dl, l.buttons[i32(pe.Button.Record)], "REC", "O", s.btn_leds[3], is_held_ui(s, .Record), true, COL_LED_RED, dp)
	draw_hw_button(dl, l.buttons[i32(pe.Button.FX)], "FX", "FX", s.btn_leds[4], is_held_ui(s, .FX), true, COL_LED_AMBER, dp)
	draw_hw_button(dl, l.buttons[i32(pe.Button.Play)], "PLAY", ">", s.btn_leds[5], is_held_ui(s, .Play), true, COL_ORANGE, dp)
	draw_hw_button(dl, l.buttons[i32(pe.Button.Write)], "WRITE", "W", s.btn_leds[6], is_held_ui(s, .Write), true, COL_LED_RED, dp)
}

draw_hw_button :: proc "contextless" (
	dl: ^Draw_List,
	r: Rect,
	label, cap_txt: string,
	led: u8,
	pressed: bool,
	is_fn: bool,
	accent: Color,
	dp: f32,
) {
	s := min(r.w, r.h)
	rad := s * 0.14
	draw_rect(dl, r, rad, Color{1, 1, 1, is_fn ? 0.020 : 0.013})
	stroke_col := pressed ? with_alpha(accent, 0.90) : (led >= 3 ? with_alpha(accent, 0.45) : with_alpha(COL_PCB_TRACE, 0.95))
	draw_rect_stroke(dl, r, rad, (pressed ? 1.3 : 0.8) * dp, stroke_col)

	// Corner ENIG vias
	vr := max(f32(1.0), s * 0.020)
	vc := with_alpha(COL_COPPER_GOLD, 0.30)
	draw_circle(dl, r.x + r.w * 0.12, r.y + r.h * 0.12, vr, vc)
	draw_circle(dl, r.x + r.w * 0.88, r.y + r.h * 0.12, vr, vc)
	draw_circle(dl, r.x + r.w * 0.12, r.y + r.h * 0.88, vr, vc)
	draw_circle(dl, r.x + r.w * 0.88, r.y + r.h * 0.88, vr, vc)

	cx := r.x + r.w * 0.5
	// LED dot
	led_r := max(2.1 * dp, s * 0.056)
	led_y := r.y + r.h * 0.165
	led_col := Color{0.19, 0.19, 0.21, 1.0}
	switch led {
	case 4: led_col = accent
	case 3: led_col = COL_LED_RED
	case 2: led_col = COL_LED_RED
	case 1: led_col = with_alpha(COL_LED_RED, 0.42)
	}
	if led >= 2 {
		draw_circle(dl, cx, led_y, led_r * 2.5, with_alpha(led_col, led >= 3 ? 0.58 : 0.32), led_r * 1.4)
	}
	draw_circle(dl, cx, led_y, led_r, led_col)
	if led >= 2 {
		draw_circle(dl, cx - led_r * 0.25, led_y - led_r * 0.25, led_r * 0.36, with_alpha(COL_WHITE, 0.6))
	}

	// Micro-switch housing & tactile cap
	cap_r := s * (is_fn ? 0.255 : 0.265)
	cap_y := r.y + r.h * 0.51
	well_s := cap_r * 2.28
	wr := Rect{cx - well_s * 0.5, cap_y - well_s * 0.5, well_s, well_s}
	draw_rect(dl, wr, well_s * 0.24, COL_BTN_WELL)
	draw_rect_stroke(dl, wr, well_s * 0.24, 0.9 * dp, COL_BTN_RING)

	pr := pressed ? cap_r * 0.90 : cap_r
	cap_col := pressed ? accent : (is_fn ? COL_BTN_CAP_FN : COL_BTN_CAP)
	draw_circle(dl, cx, cap_y, pr, cap_col)
	draw_circle(dl, cx - pr * 0.16, cap_y - pr * 0.16, pr * 0.72, Color{1, 1, 1, pressed ? 0.18 : 0.055})

	// Cap glyph
	txt_col := pressed ? COL_WHITE : (is_fn && label == "REC" ? COL_LED_RED : with_alpha(COL_SILK_WHITE, 0.92))
	if is_fn && label == "REC" {
		draw_circle(dl, cx, cap_y, pr * 0.38, txt_col)
	} else {
		csc := clamp_f32_ui(pr * 0.92 / 7.0, 0.85 * dp, 2.2 * dp)
		if len(cap_txt) >= 3 {csc *= 0.72}
		draw_text(dl, cap_txt, cx, cap_y, csc, txt_col, 0.5, 0.5)
	}

	// Bottom silkscreen label
	if len(label) > 0 {
		lsc := clamp_f32_ui(min((r.w * 0.86) / f32(len(label) * 6), s * 0.135 / 7.0), 0.70 * dp, 1.35 * dp)
		lcol := !is_fn ? with_alpha(accent, 0.95) : with_alpha(COL_SILK_WHITE, 0.88)
		draw_text(dl, label, cx, r.y + r.h * 0.875, lsc, lcol, 0.5, 0.5)
	}
}

draw_knob :: proc "contextless" (dl: ^Draw_List, r: Rect, cx, cy, rad, val: f32, bipolar: bool, label: string, dp: f32) {
	v := clamp_f32_ui(val, 0, 1)
	start := f32(135.0) * DEG2RAD
	total := f32(270.0) * DEG2RAD
	arc_r := rad * 1.18
	tw := max(2.0 * dp, rad * 0.13)

	// Track arc
	draw_arc(dl, cx, cy, arc_r, tw, start, total, with_alpha(COL_BTN_RING, 0.70))
	// Active arc
	if bipolar {
		lo := min(f32(0.5), v)
		hi := max(f32(0.5), v)
		draw_arc(dl, cx, cy, arc_r, tw * 1.15, start + lo * total, max(f32(0.04), (hi - lo) * total), COL_ORANGE)
	} else {
		draw_arc(dl, cx, cy, arc_r, tw * 1.15, start, max(f32(0.04), v * total), COL_ORANGE)
	}

	// Mounting nut & knurled cap
	draw_circle(dl, cx, cy, rad * 0.96, Color{0.34, 0.35, 0.37, 1.0})
	draw_circle(dl, cx, cy, rad * 0.80, Color{0.14, 0.145, 0.158, 1.0})
	draw_circle(dl, cx - rad * 0.14, cy - rad * 0.14, rad * 0.52, Color{1, 1, 1, 0.06})

	// Pointer notch
	ang := start + v * total
	x0 := cx + math.cos(ang) * rad * 0.18
	y0 := cy + math.sin(ang) * rad * 0.18
	x1 := cx + math.cos(ang) * rad * 0.68
	y1 := cy + math.sin(ang) * rad * 0.68
	draw_line(dl, x0, y0, x1, y1, max(2.2 * dp, rad * 0.13), COL_ORANGE)

	// Sub-label
	sc := clamp_f32_ui(min(r.w * 0.94 / f32(len(label) * 6), r.h * 0.14 / 7.0), 0.72 * dp, 1.25 * dp)
	draw_text(dl, label, cx, r.y + r.h * 0.90, sc, COL_SILK_DIM, 0.5, 0.5)
}

draw_lcd :: proc "contextless" (dl: ^Draw_List, r: Rect, s: ^pe.Snapshot, dp: f32) {
	// Outer recessed bezel
	draw_rect(dl, r, 6 * dp, COL_LCD_BEZEL)
	draw_rect_stroke(dl, r, 6 * dp, 1.0 * dp, Color{1, 1, 1, 0.09})
	glass := rect_inset(r, 3.5 * dp)
	draw_rect(dl, glass, 4 * dp, COL_LCD_BG)
	draw_rect_stroke(dl, glass, 4 * dp, 1.8 * dp, Color{0, 0, 0, 0.25})

	inner := rect_inset(glass, 5 * dp)
	ink := COL_LCD_INK
	ghost := COL_LCD_GHOST

	// Top status pill row
	badges := [8]string{"TON", "FLT", "TRM", "12B", "FX", "WRT", "REC", "PLY"}
	active := [8]bool{
		s.param_mode == 0, s.param_mode == 1, s.param_mode == 2,
		s.lofi_12bit != 0, s.active_fx != 0, s.is_writing != 0,
		s.is_recording != 0, s.is_playing != 0,
	}
	pill_h := clamp_f32_ui(inner.h * 0.14, 10 * dp, 16 * dp)
	pw := inner.w / 8.0
	bsc := clamp_f32_ui(min((pw - 4 * dp) / 18.0, (pill_h - 3 * dp) / 7.0), 0.65 * dp, 1.3 * dp)
	for i in 0 ..< 8 {
		pr := Rect{inner.x + f32(i) * pw + 1 * dp, inner.y, pw - 2 * dp, pill_h}
		if active[i] {
			draw_rect(dl, pr, 1.5 * dp, ink)
			draw_text(dl, badges[i], pr.x + pr.w * 0.5, pr.y + pr.h * 0.5, bsc, COL_LCD_BG_HI, 0.5, 0.5)
		} else {
			draw_rect_stroke(dl, pr, 1.5 * dp, 0.6 * dp, ghost)
			draw_text(dl, badges[i], pr.x + pr.w * 0.5, pr.y + pr.h * 0.5, bsc, with_alpha(ink, 0.16), 0.5, 0.5)
		}
	}

	mid_y := inner.y + pill_h + 5 * dp
	bot_h := clamp_f32_ui(inner.h * 0.21, 16 * dp, 24 * dp)
	mid_h := max(24 * dp, inner.h - pill_h - bot_h - 8 * dp)
	draw_line(dl, inner.x, mid_y - 2.5 * dp, inner.x + inner.w, mid_y - 2.5 * dp, 0.8 * dp, with_alpha(ink, 0.24))

	// Left arena: animated K.O! boxer
	arena := Rect{inner.x, mid_y, inner.w * 0.49, mid_h}
	draw_ko_boxer(dl, arena, s, dp)

	// Right side: 4-digit 7-seg + mini oscilloscope
	rx := arena.x + arena.w + 6 * dp
	rw := inner.x + inner.w - rx
	seg_h := mid_h * 0.56
	draw_seven_seg(dl, cstr_slice(s.lcd_text[:]), Rect{rx, mid_y + 2 * dp, rw, seg_h}, ink, ghost)

	sc_r := Rect{rx, mid_y + seg_h + 6 * dp, rw, max(10 * dp, mid_h - seg_h - 8 * dp)}
	draw_rect_stroke(dl, sc_r, 2 * dp, 0.8 * dp, with_alpha(ink, 0.26))
	wcol := with_alpha(ink, s.output_level > 0.01 ? 0.90 : 0.34)
	cy := sc_r.y + sc_r.h * 0.5
	amp := sc_r.h * 0.42
	for i in 0 ..< (pe.SCOPE_LEN - 1) {
		x0 := sc_r.x + 2 * dp + (sc_r.w - 4 * dp) * f32(i) / f32(pe.SCOPE_LEN - 1)
		x1 := sc_r.x + 2 * dp + (sc_r.w - 4 * dp) * f32(i + 1) / f32(pe.SCOPE_LEN - 1)
		y0 := cy - clamp_f32_ui(s.scope[i], -1, 1) * amp * 1.4
		y1 := cy - clamp_f32_ui(s.scope[i + 1], -1, 1) * amp * 1.4
		draw_line(dl, x0, y0, x1, y1, max(f32(1.2), 1.3 * dp), wcol)
	}

	// Bottom row: subtitle + 4-voice pips + 16-segment VU/step bar
	by := mid_y + mid_h + 3 * dp
	ssc := clamp_f32_ui(bot_h * 0.42 / 7.0, 0.80 * dp, 1.45 * dp)
	draw_text(dl, cstr_slice(s.lcd_sub[:]), inner.x + 1 * dp, by + bot_h * 0.26, ssc, ink, 0.0, 0.5)

	pip := clamp_f32_ui(bot_h * 0.32, 3.5 * dp, 6 * dp)
	vx := inner.x + inner.w - 4 * (pip + 2.5 * dp)
	for i in 0 ..< 4 {
		pr := Rect{vx + f32(i) * (pip + 2.5 * dp), by + bot_h * 0.26 - pip * 0.5, pip, pip}
		draw_rect(dl, pr, 1 * dp, i32(i) < s.active_voices ? ink : ghost)
	}

	bar_y := by + bot_h * 0.62
	bar_h := max(3 * dp, inner.y + inner.h - bar_y)
	bgap := 1.6 * dp
	sw := (inner.w - bgap * 15) / 16.0
	lvl := i32((s.is_recording != 0 ? s.mic_level : s.output_level) * 18.0)
	for i in 0 ..< 16 {
		sr := Rect{inner.x + f32(i) * (sw + bgap), bar_y, sw, bar_h}
		is_st := s.is_playing != 0 && s.current_step == i32(i)
		col := (is_st || i32(i) < lvl) ? ink : (i % 4 == 0 ? with_alpha(ink, 0.25) : ghost)
		draw_rect(dl, sr, 0.8 * dp, col)
	}
}

draw_ko_boxer :: proc "contextless" (dl: ^Draw_List, r: Rect, s: ^pe.Snapshot, dp: f32) {
	ink := COL_LCD_INK
	ghost := COL_LCD_GHOST
	cx := r.x + r.w * 0.37
	cy := r.y + r.h * 0.56
	u := min(r.w, r.h) * 0.040

	// Boxing ring ropes
	for i in 0 ..< 3 {
		ry := r.y + r.h * (0.38 + f32(i) * 0.22)
		draw_line(dl, r.x + 2 * dp, ry, r.x + r.w - 2 * dp, ry, 0.8 * dp, with_alpha(ink, 0.14))
	}
	draw_rect(dl, Rect{r.x + 2 * dp, r.y + r.h * 0.22, u * 1.1, r.h * 0.70}, 0.5 * dp, with_alpha(ink, 0.34))

	punching := s.kick_energy > 0.36 || s.beat_pulse > 0.68
	alt := (i32(s.anim_phase * 2.0) & 1) == 0
	bob := s.is_playing != 0 ? math.sin(s.anim_phase * 6.2831853) * u * 1.1 : f32(0)
	bx := cx + (punching ? u * 2.2 : 0)
	by := cy + bob

	// Head + headband
	hr := u * 2.35
	draw_circle(dl, bx, by - u * 5.6, hr, ink)
	draw_rect(dl, Rect{bx - hr, by - u * 6.4, hr * 2, u * 0.72}, 0, COL_LCD_BG_HI)

	// Torso & shorts
	draw_rect(dl, Rect{bx - u * 2.5, by - u * 2.9, u * 5.0, u * 5.1}, u * 0.8, ink)
	draw_rect(dl, Rect{bx - u * 2.6, by + u * 2.0, u * 5.2, u * 2.3}, u * 0.5, ink)
	draw_rect(dl, Rect{bx - u * 2.6, by + u * 2.0, u * 5.2, u * 0.55}, 0, COL_LCD_BG_HI)

	// Legs
	draw_line(dl, bx - u * 1.3, by + u * 4.2, bx - u * 3.3, by + u * 8.1, u * 1.35, ink)
	draw_line(dl, bx + u * 1.3, by + u * 4.2, bx + u * (punching ? 4.8 : 3.6), by + u * 8.1, u * 1.35, ink)

	// Guard arm
	draw_line(dl, bx - u * 2.2, by - u * 2.0, bx - u * 4.5, by - u * 0.3, u * 1.15, ink)
	draw_line(dl, bx - u * 4.5, by - u * 0.3, bx - u * 2.2, by - u * 3.5, u * 1.15, ink)
	draw_circle(dl, bx - u * 2.1, by - u * 3.7, u * 1.45, ink)

	// Punching arm + glove
	ex := bx + u * (punching ? (alt ? 9.8 : 8.5) : 4.8)
	ey := by - u * (punching ? (alt ? 3.8 : 1.5) : 2.8)
	draw_line(dl, bx + u * 2.0, by - u * 2.0, ex, ey, u * 1.25, ink)
	draw_circle(dl, ex, ey, u * 1.95, ink)

	// Starburst impact lines
	fx_hit := s.active_fx != 0
	bcol := (punching || fx_hit) ? ink : ghost
	bsx := bx + u * 12.2
	bsy := by - u * 3.6
	for k in 0 ..< 6 {
		ang := f32(k) * 1.0471975 + (fx_hit ? 0.3 : 0)
		draw_line(
			dl,
			bsx + math.cos(ang) * u * 1.2,
			bsy + math.sin(ang) * u * 1.2,
			bsx + math.cos(ang) * u * (fx_hit ? 3.3 : 2.5),
			bsy + math.sin(ang) * u * (fx_hit ? 3.3 : 2.5),
			u * 0.65,
			bcol,
		)
	}

	tag := s.is_recording != 0 ? "MIC" : (fx_hit ? "FX!" : "K.O!")
	tsc := clamp_f32_ui(u * 2.8 / 7.0, 0.72 * dp, 1.4 * dp)
	draw_text(dl, tag, r.x + r.w - 3 * dp, r.y + 4 * dp, tsc, (punching || fx_hit || s.is_recording != 0) ? ink : with_alpha(ink, 0.18), 1.0, 0.0)
	draw_text(dl, s.active_slot < 8 ? "MEL" : "DRM", r.x + u * 2.2, r.y + 3 * dp, clamp_f32_ui(u * 2.1 / 7.0, 0.65 * dp, 1.15 * dp), with_alpha(ink, 0.68), 0.0, 0.0)
}

draw_deck :: proc "contextless" (dl: ^Draw_List, st: ^State, dp: f32) {
	l := &st.layout
	s := &st.snap
	d := l.deck_rect

	draw_rect(dl, d, 14 * dp, COL_DECK_BG)
	draw_rect_stroke(dl, d, 14 * dp, 1.0 * dp, COL_DECK_BORDER)

	// Tab buttons
	for i in 0 ..< 4 {
		active := i32(st.tab) == i32(i)
		r := l.deck_tabs[i]
		draw_rect(dl, r, 6 * dp, active ? COL_ORANGE : COL_DECK_CARD)
		if !active {draw_rect_stroke(dl, r, 6 * dp, 0.8 * dp, COL_DECK_BORDER)}
		draw_text(dl, TAB_NAMES[i], r.x + r.w * 0.5, r.y + r.h * 0.5, clamp_f32_ui(r.w / 46.0, 0.85 * dp, 1.3 * dp), active ? COL_BACKDROP : COL_TEXT_SEC, 0.5, 0.5)
	}

	// Memory gauge
	mr := l.deck_mem_rect
	frac := clamp_f32_ui(s.used_seconds / max(f32(1), s.total_seconds), 0, 1)
	mbuf: [20]u8
	us := fmt_dec1(mbuf[:], s.used_seconds)
	n := len(us)
	tail := "/40S"
	for i in 0 ..< len(tail) {
		if n < len(mbuf) {mbuf[n] = tail[i]; n += 1}
	}
	draw_text(dl, string(mbuf[:n]), mr.x + mr.w, mr.y + 3 * dp, 0.85 * dp, frac > 0.88 ? COL_LED_RED : COL_TEXT_SEC, 1.0, 0.0)
	bar := Rect{mr.x, mr.y + mr.h - 6 * dp, mr.w, 4.5 * dp}
	draw_rect(dl, bar, 2.2 * dp, COL_DECK_CARD_HI)
	draw_rect(dl, Rect{bar.x, bar.y, max(2 * dp, bar.w * frac), bar.h}, 2.2 * dp, frac > 0.88 ? COL_LED_RED : COL_ORANGE)

	if l.deck_is_modal {
		draw_chip(dl, l.deck_close, "X", COL_TEXT_PRI, false, dp)
	}

	switch st.tab {
	case .Sample: draw_sample_tab(dl, st, dp)
	case .Seq:    draw_seq_tab(dl, st, dp)
	case .FX:     draw_fx_tab(dl, st, dp)
	case .Slots:  draw_slots_tab(dl, st, dp)
	}
}

draw_slider_card :: proc "contextless" (dl: ^Draw_List, r: Rect, title, val_str: string, norm: f32, accent: Color, dp: f32) {
	v := clamp_f32_ui(norm, 0, 1)
	draw_rect(dl, r, 7 * dp, COL_DECK_CARD)
	draw_rect_stroke(dl, r, 7 * dp, 0.7 * dp, COL_DECK_BORDER)
	sc := clamp_f32_ui(r.h * 0.19 / 7.0, 0.78 * dp, 1.15 * dp)
	draw_text(dl, title, r.x + 8 * dp, r.y + 7 * dp, sc, COL_TEXT_MUTED, 0.0, 0.0)
	draw_text(dl, val_str, r.x + r.w - 8 * dp, r.y + 7 * dp, sc, COL_TEXT_PRI, 1.0, 0.0)

	tr := Rect{r.x + 8 * dp, r.y + r.h - 13 * dp, max(f32(8), r.w - 16 * dp), 4.5 * dp}
	draw_rect(dl, tr, 2.2 * dp, COL_DECK_CARD_HI)
	draw_rect(dl, Rect{tr.x, tr.y, max(2 * dp, tr.w * v), tr.h}, 2.2 * dp, accent)
	draw_circle(dl, tr.x + tr.w * v, tr.y + tr.h * 0.5, 5.5 * dp, COL_WHITE)
	draw_circle(dl, tr.x + tr.w * v, tr.y + tr.h * 0.5, 3.0 * dp, accent)
}

draw_sample_tab :: proc "contextless" (dl: ^Draw_List, st: ^State, dp: f32) {
	l := &st.layout
	s := &st.snap
	si := s.active_slot
	is_drum := si >= 8
	has := s.slot_has_audio[si] != 0
	accent := is_drum ? COL_DRUM : COL_MELODIC
	b := l.deck_body

	// Slot tag badge + name
	tag_r := Rect{b.x, b.y + 3 * dp, 48 * dp, 20 * dp}
	draw_rect(dl, tag_r, 4 * dp, accent)
	tbuf: [8]u8
	tbuf[0] = is_drum ? 'D' : 'M'; tbuf[1] = ' '
	ns := fmt_u32(tbuf[2:], si + 1, true)
	draw_text(dl, string(tbuf[:2 + len(ns)]), tag_r.x + tag_r.w * 0.5, tag_r.y + tag_r.h * 0.5, 1.05 * dp, COL_BACKDROP, 0.5, 0.5)
	draw_text(dl, cstr_slice(s.slot_names[si][:]), tag_r.x + tag_r.w + 8 * dp, tag_r.y + tag_r.h * 0.5, 1.35 * dp, COL_TEXT_PRI, 0.0, 0.5)

	if has && b.w > 340 * dp {
		dbuf: [12]u8
		ds := fmt_dec1(dbuf[:], s.slot_durations[si])
		dn := len(ds)
		if dn < len(dbuf) {dbuf[dn] = 'S'; dn += 1}
		draw_text(dl, string(dbuf[:dn]), tag_r.x + tag_r.w + 68 * dp, tag_r.y + tag_r.h * 0.5, 1.0 * dp, COL_TEXT_MUTED, 0.0, 0.5)
	}

	draw_chip(dl, l.btn_audition, ">", accent, false, dp)
	draw_chip(dl, l.btn_rec, s.is_recording != 0 ? "STOP" : "REC", COL_LED_RED, s.is_recording != 0, dp)
	draw_chip(dl, l.btn_import, "WAV", COL_TEXT_PRI, false, dp)
	draw_chip(dl, l.btn_clear_slot, "CLR", COL_LED_RED, false, dp)

	// Waveform box
	wr := l.wave_rect
	draw_rect(dl, wr, 8 * dp, COL_WAVE_BG)
	draw_rect_stroke(dl, wr, 8 * dp, 1.0 * dp, COL_DECK_BORDER)
	if has {
		mid_y := wr.y + wr.h * 0.5
		draw_line(dl, wr.x + 2, mid_y, wr.x + wr.w - 2, mid_y, 0.8 * dp, Color{1, 1, 1, 0.08})
		sx := wr.x + s.trim_start * wr.w
		ex := wr.x + s.trim_end * wr.w
		draw_rect(dl, Rect{sx, wr.y + 1, max(f32(2), ex - sx), wr.h - 2}, 0, with_alpha(accent, 0.12))

		if is_drum {
			for i in 0 ..< 16 {
				if s.slice_ends[i] <= s.slice_starts[i] {continue}
				lx := wr.x + s.slice_starts[i] * wr.w
				sel := i32(i) == s.active_pad
				draw_line(dl, lx, wr.y + 2, lx, wr.y + wr.h - 2, (sel ? 1.4 : 0.7) * dp, sel ? accent : Color{1, 1, 1, 0.18})
				nb: [4]u8
				draw_text(dl, fmt_u32(nb[:], i32(i + 1)), lx + 2.5 * dp, wr.y + 4 * dp, 0.75 * dp, sel ? accent : COL_TEXT_MUTED)
			}
		}

		bw := wr.w / f32(WAVE_SAMPLES)
		for i in 0 ..< WAVE_SAMPLES {
			x := wr.x + (f32(i) + 0.5) * bw
			y0 := mid_y - st.wave_maxs[i] * wr.h * 0.42
			y1 := mid_y - st.wave_mins[i] * wr.h * 0.42
			inside := x >= sx && x <= ex
			draw_line(dl, x, min(y0, mid_y - 0.8), x, max(y1, mid_y + 0.8), max(f32(1.2), bw * 0.72), inside ? accent : with_alpha(accent, 0.28))
		}

		if s.playhead_norm >= 0 {
			px := wr.x + s.playhead_norm * wr.w
			draw_line(dl, px, wr.y + 2, px, wr.y + wr.h - 2, 1.8 * dp, COL_WHITE)
		}

		// Trim START & END handles
		draw_line(dl, sx, wr.y + 2, sx, wr.y + wr.h - 2, 2.0 * dp, accent)
		sr := Rect{sx, wr.y + wr.h - 15 * dp, 13 * dp, 13 * dp}
		draw_rect(dl, sr, 2.5 * dp, accent)
		draw_text(dl, "S", sr.x + sr.w * 0.5, sr.y + sr.h * 0.5, 0.85 * dp, COL_BACKDROP, 0.5, 0.5)

		draw_line(dl, ex, wr.y + 2, ex, wr.y + wr.h - 2, 2.0 * dp, COL_LED_AMBER)
		er := Rect{ex - 13 * dp, wr.y + wr.h - 15 * dp, 13 * dp, 13 * dp}
		draw_rect(dl, er, 2.5 * dp, COL_LED_AMBER)
		draw_text(dl, "E", er.x + er.w * 0.5, er.y + er.h * 0.5, 0.85 * dp, COL_BACKDROP, 0.5, 0.5)
	} else {
		draw_text(dl, is_drum ? "EMPTY DRUM SLOT" : "EMPTY MELODIC SLOT", wr.x + wr.w * 0.5, wr.y + wr.h * 0.44, 1.15 * dp, COL_TEXT_SEC, 0.5, 0.5)
		draw_text(dl, "TAP REC OR WAV TO LOAD", wr.x + wr.w * 0.5, wr.y + wr.h * 0.62, 0.90 * dp, COL_TEXT_MUTED, 0.5, 0.5)
	}

	// Mode & slice bar
	for m in 0 ..< 3 {
		draw_chip(dl, l.mode_btns[m], MODE_NAMES[m], COL_ORANGE, s.param_mode == i32(m), dp)
	}
	draw_chip(dl, l.btn_lofi, s.lofi_12bit != 0 ? "12-BIT" : "CLEAN", s.lofi_12bit != 0 ? COL_LED_AMBER : COL_TEXT_MUTED, false, dp)
	draw_chip(dl, l.btn_scale, SCALE_SHORT[s.scale_mode], COL_MELODIC, false, dp)
	if is_drum && has && l.btn_autoslice.x > l.btn_scale.x + l.btn_scale.w + 4 * dp {
		draw_chip(dl, l.btn_autoslice, "SLICE", COL_DRUM, false, dp)
		draw_chip(dl, l.btn_even16, "EVEN16", COL_TEXT_SEC, false, dp)
	}

	// 4 parameter sliders
	pb: [12]u8
	semi := i32(math.round((s.slot_pitch - 0.5) * 24.0))
	if semi > 0 {
		pb[0] = '+'
		ps := fmt_u32(pb[1:], semi)
		draw_slider_card(dl, l.param_sliders[0], "PITCH", string(pb[:1 + len(ps)]), s.slot_pitch, accent, dp)
	} else {
		draw_slider_card(dl, l.param_sliders[0], "PITCH", fmt_u32(pb[:], semi), s.slot_pitch, accent, dp)
	}
	vb: [12]u8
	vs := fmt_u32(vb[:], i32(s.slot_volume * 100))
	if len(vs) < len(vb) {vb[len(vs)] = '%'}
	draw_slider_card(dl, l.param_sliders[1], "LEVEL", string(vb[:min(len(vb), len(vs) + 1)]), s.slot_volume, accent, dp)

	cut_s: string = "BYP"
	cb: [12]u8
	if s.slot_cutoff < 0.48 {
		cb[0] = 'L'; cb[1] = ' '
		cs := fmt_u32(cb[2:], i32(s.slot_cutoff / 0.48 * 100))
		cut_s = string(cb[:2 + len(cs)])
	} else if s.slot_cutoff > 0.52 {
		cb[0] = 'H'; cb[1] = ' '
		cs := fmt_u32(cb[2:], i32((s.slot_cutoff - 0.52) / 0.48 * 100))
		cut_s = string(cb[:2 + len(cs)])
	}
	draw_slider_card(dl, l.param_sliders[2], "FILTER", cut_s, s.slot_cutoff, COL_LED_AMBER, dp)

	rb: [12]u8
	rs := fmt_u32(rb[:], i32(s.slot_resonance * 100))
	if len(rs) < len(rb) {rb[len(rs)] = '%'}
	draw_slider_card(dl, l.param_sliders[3], "RES", string(rb[:min(len(rb), len(rs) + 1)]), s.slot_resonance, COL_LED_AMBER, dp)
}

draw_seq_tab :: proc "contextless" (dl: ^Draw_List, st: ^State, dp: f32) {
	l := &st.layout
	s := &st.snap
	b := l.deck_body

	draw_text(dl, "PAT", b.x, l.pat_btns[0].y + l.pat_btns[0].h * 0.5, 0.90 * dp, COL_TEXT_MUTED, 0.0, 0.5)
	for p in 0 ..< 16 {
		pr := l.pat_btns[p]
		sel := s.active_pattern == i32(p)
		has := s.pattern_has_notes[p] != 0
		draw_rect(dl, pr, 3.5 * dp, sel ? COL_ORANGE : (has ? COL_DECK_CARD_HI : COL_DECK_CARD))
		if !sel {draw_rect_stroke(dl, pr, 3.5 * dp, 0.7 * dp, has ? with_alpha(COL_ORANGE, 0.45) : COL_DECK_BORDER)}
		nb: [4]u8
		draw_text(dl, fmt_u32(nb[:], i32(p + 1)), pr.x + pr.w * 0.5, pr.y + pr.h * 0.5, 0.88 * dp, sel ? COL_BACKDROP : (has ? COL_TEXT_PRI : COL_TEXT_MUTED), 0.5, 0.5)
	}
	draw_chip(dl, l.btn_pat_cpy, "CPY", COL_TEXT_SEC, false, dp)
	draw_chip(dl, l.btn_pat_clr, "CLR", COL_LED_RED, false, dp)

	// Chain strip
	draw_text(dl, "CHN", b.x, l.chain_rect.y + l.chain_rect.h * 0.5, 0.90 * dp, COL_TEXT_MUTED, 0.0, 0.5)
	shown := min(s.chain_len, i32(16))
	cx := l.chain_rect.x
	for i in 0 ..< shown {
		if cx + 26 * dp > l.chain_rect.x + l.chain_rect.w {break}
		p := i32(s.chain_patterns[i])
		cur := i == s.chain_pos % max(i32(1), s.chain_len)
		pr := Rect{cx, l.chain_rect.y + 1 * dp, 24 * dp, l.chain_rect.h - 2 * dp}
		draw_rect(dl, pr, pr.h * 0.5, cur ? COL_LED_AMBER : COL_DECK_CARD_HI)
		cb: [6]u8
		cb[0] = 'P'
		ps := fmt_u32(cb[1:], p + 1)
		draw_text(dl, string(cb[:1 + len(ps)]), pr.x + pr.w * 0.5, pr.y + pr.h * 0.5, 0.80 * dp, cur ? COL_BACKDROP : COL_TEXT_PRI, 0.5, 0.5)
		cx += 27 * dp
	}
	draw_chip(dl, l.btn_chn_add, "+PAT", COL_LED_AMBER, false, dp)
	draw_chip(dl, l.btn_chn_clr, "1X", COL_TEXT_SEC, false, dp)

	// Beat ruler
	gr := l.seq_grid_rect
	if l.seq_row_count > 0 {
		for st_i in 0 ..< 16 {
			c := l.seq_cells[0][st_i]
			is_p := s.is_playing != 0 && s.current_step == i32(st_i)
			bb: [4]u8
			lbl := st_i % 4 == 0 ? fmt_u32(bb[:], i32(st_i / 4 + 1)) : "."
			draw_text(dl, lbl, c.x + c.w * 0.5, gr.y + 6 * dp, 0.85 * dp, is_p ? COL_ORANGE : (st_i % 4 == 0 ? COL_TEXT_SEC : COL_TEXT_MUTED), 0.5, 0.5)
		}
	}

	// Step matrix rows
	for r in 0 ..< l.seq_row_count {
		slot := l.seq_row_slots[r]
		is_act := slot == s.active_slot
		accent := slot >= 8 ? COL_DRUM : COL_MELODIC
		rr := l.seq_row_rects[r]
		draw_circle(dl, rr.x + 3 * dp, rr.y + rr.h * 0.5, 2.3 * dp, is_act ? accent : with_alpha(accent, 0.35))
		draw_text(dl, cstr_slice(s.slot_names[slot][:]), rr.x + 8 * dp, rr.y + rr.h * 0.5, clamp_f32_ui(rr.h * 0.44 / 7.0, 0.72 * dp, 1.05 * dp), is_act ? COL_TEXT_PRI : COL_TEXT_SEC, 0.0, 0.5)
		for st_i in 0 ..< 16 {
			cr := l.seq_cells[r][st_i]
			val := s.step_grid[slot][st_i]
			is_p := s.is_playing != 0 && s.current_step == i32(st_i)
			base := ((st_i / 4) & 1) == 0 ? COL_DECK_CARD : Color{0.088, 0.094, 0.108, 1.0}
			col := val > 0 ? (is_p ? COL_WHITE : with_alpha(accent, is_act ? 0.96 : 0.65)) : (is_p ? Color{1, 1, 1, 0.14} : base)
			draw_rect(dl, cr, 2.5 * dp, col)
			if val == 2 {
				draw_circle(dl, cr.x + cr.w * 0.5, cr.y + cr.h * 0.5, min(cr.w, cr.h) * 0.2, COL_LED_AMBER)
			}
		}
	}

	// FX automation lane
	if l.seq_row_count > 0 {
		last := l.seq_cells[l.seq_row_count - 1][0]
		fy := last.y + last.h + 3 * dp
		fh := max(6 * dp, gr.y + gr.h - fy)
		draw_text(dl, "FX", gr.x, fy + fh * 0.5, 0.80 * dp, COL_LED_AMBER, 0.0, 0.5)
		for st_i in 0 ..< 16 {
			c := l.seq_cells[0][st_i]
			fx := s.pattern_fx[st_i]
			fr := Rect{c.x, fy, c.w, fh}
			draw_rect(dl, fr, 2 * dp, fx > 0 ? with_alpha(COL_LED_AMBER, 0.85) : with_alpha(COL_DECK_CARD, 0.7))
			if fx > 0 {
				fb: [4]u8
				draw_text(dl, fmt_u32(fb[:], i32(fx)), fr.x + fr.w * 0.5, fr.y + fr.h * 0.5, 0.72 * dp, COL_BACKDROP, 0.5, 0.5)
			}
		}
	}

	// BPM / Swing / Vol sliders
	bb: [8]u8
	draw_slider_card(dl, l.seq_sliders[0], "BPM", fmt_u32(bb[:], i32(math.round(s.bpm))), (s.bpm - 60.0) / 180.0, COL_ORANGE, dp)
	sb: [8]u8
	ss := fmt_u32(sb[:], i32(s.swing * 100))
	if len(ss) < len(sb) {sb[len(ss)] = '%'}
	draw_slider_card(dl, l.seq_sliders[1], "SWING", string(sb[:min(len(sb), len(ss) + 1)]), s.swing, COL_ORANGE, dp)
	vb: [8]u8
	draw_slider_card(dl, l.seq_sliders[2], "VOL", fmt_u32(vb[:], s.master_volume), f32(s.master_volume - 1) / 15.0, COL_ORANGE, dp)
}

draw_fx_tab :: proc "contextless" (dl: ^Draw_List, st: ^State, dp: f32) {
	l := &st.layout
	s := &st.snap
	b := l.deck_body

	draw_text(dl, "PUNCH-IN FX - HOLD TO PERFORM", b.x, b.y + 4 * dp, 0.90 * dp, COL_TEXT_SEC)
	if s.is_writing != 0 {
		draw_text(dl, "WRITE: RECORDING FX", b.x + b.w, b.y + 4 * dp, 0.90 * dp, COL_LED_RED, 1.0, 0.0)
	}

	for i in 0 ..< 16 {
		r := l.fx_pads[i]
		fx_num := i32(i + 1)
		act := s.live_fx == fx_num || s.active_fx == fx_num
		is_clr := fx_num == 16
		tint := is_clr ? COL_LED_RED : COL_LED_AMBER
		draw_rect(dl, r, 8 * dp, act ? tint : COL_DECK_CARD)
		if !act {draw_rect_stroke(dl, r, 8 * dp, 1.0 * dp, is_clr ? with_alpha(COL_LED_RED, 0.45) : COL_DECK_BORDER)}
		nb: [4]u8
		draw_text(dl, fmt_u32(nb[:], fx_num, true), r.x + 8 * dp, r.y + 7 * dp, 0.92 * dp, act ? with_alpha(COL_BACKDROP, 0.8) : tint)
		nm := FX_FULL[i]
		sc := clamp_f32_ui((r.w - 14 * dp) / f32(len(nm) * 6), 0.72 * dp, 1.25 * dp)
		draw_text(dl, nm, r.x + 8 * dp, r.y + r.h - 10 * dp, sc, act ? COL_BACKDROP : COL_TEXT_PRI, 0.0, 1.0)
	}
}

draw_slots_tab :: proc "contextless" (dl: ^Draw_List, st: ^State, dp: f32) {
	l := &st.layout
	s := &st.snap
	b := l.deck_body

	draw_circle(dl, b.x + 3 * dp, b.y + 6 * dp, 2.8 * dp, COL_MELODIC)
	draw_text(dl, "MELODIC 01-08", b.x + 10 * dp, b.y + 6 * dp, 0.90 * dp, COL_TEXT_SEC, 0.0, 0.5)

	d_y := l.slot_cards[8].y - 11 * dp
	draw_circle(dl, b.x + 3 * dp, d_y, 2.8 * dp, COL_DRUM)
	draw_text(dl, "DRUM 09-16 (16 SLICES)", b.x + 10 * dp, d_y, 0.90 * dp, COL_TEXT_SEC, 0.0, 0.5)

	for i in 0 ..< 16 {
		r := l.slot_cards[i]
		sel := s.active_slot == i32(i)
		has := s.slot_has_audio[i] != 0
		accent := i >= 8 ? COL_DRUM : COL_MELODIC
		draw_rect(dl, r, 7 * dp, sel ? accent : (has ? COL_DECK_CARD : with_alpha(COL_DECK_CARD, 0.45)))
		if !sel {draw_rect_stroke(dl, r, 7 * dp, 0.9 * dp, has ? with_alpha(accent, 0.35) : COL_DECK_BORDER)}
		nb: [4]u8
		draw_text(dl, fmt_u32(nb[:], i32(i + 1), true), r.x + 7 * dp, r.y + 6 * dp, 0.85 * dp, sel ? COL_BACKDROP : accent)
		if has {
			db: [8]u8
			ds := fmt_dec1(db[:], s.slot_durations[i])
			if len(ds) < len(db) {db[len(ds)] = 'S'}
			draw_text(dl, string(db[:min(len(db), len(ds) + 1)]), r.x + r.w - 7 * dp, r.y + 6 * dp, 0.78 * dp, sel ? with_alpha(COL_BACKDROP, 0.8) : COL_TEXT_MUTED, 1.0, 0.0)
		}
		nm := has ? cstr_slice(s.slot_names[i][:]) : "EMPTY"
		sc := clamp_f32_ui((r.w - 14 * dp) / f32(max(len(nm), 4) * 6), 0.80 * dp, 1.25 * dp)
		draw_text(dl, nm, r.x + 7 * dp, r.y + r.h * 0.58, sc, sel ? COL_BACKDROP : (has ? COL_TEXT_PRI : COL_TEXT_MUTED), 0.0, 0.5)
	}

	draw_chip(dl, l.btn_guide_deck, "GUIDE", COL_TEXT_SEC, false, dp)
	draw_chip(dl, l.btn_reset, st.reset_armed ? "CONFIRM!" : "RESET KIT", COL_LED_RED, st.reset_armed, dp)
}

draw_guide :: proc "contextless" (dl: ^Draw_List, l: ^Layout, dp: f32) {
	draw_rect(dl, Rect{0, 0, l.width, l.height}, 0, Color{0, 0, 0, 0.72})
	g := l.guide_rect
	draw_rect(dl, g, 14 * dp, COL_DECK_BG)
	draw_rect_stroke(dl, g, 14 * dp, 1.2 * dp, COL_ORANGE)
	draw_text(dl, "PO-33 K.O! GUIDE", g.x + 16 * dp, g.y + 23 * dp, 1.45 * dp, COL_TEXT_PRI, 0.0, 0.5)
	draw_chip(dl, l.guide_close, "X", COL_ORANGE, false, dp)

	lines := [14][2]string{
		{"SOUND + 1-8",  "SELECT MELODIC SLOT"},
		{"SOUND + 9-16", "SELECT DRUM SLOT"},
		{"SOUND + REC",  "CLEAR ACTIVE SOUND"},
		{"PAT + 1-16",   "SELECT OR CHAIN PATTERNS"},
		{"PAT + REC",    "CLEAR ACTIVE PATTERN"},
		{"WRT+PAT+PAD",  "COPY ACTIVE PATTERN"},
		{"WRT+SND+PAD",  "COPY ACTIVE SOUND"},
		{"REC + 1-16",   "HOLD TO RECORD MIC"},
		{"FX (TAP)",     "CYCLE TON / FLT / TRM"},
		{"FX + 1-15",    "HOLD PUNCH-IN EFFECT"},
		{"FX + 16",      "DRY / CLEAR FX AUTO"},
		{"BPM (TAP)",    "80 / 120 / 140 BPM"},
		{"BPM + 1-16",   "MASTER VOLUME 1-16"},
		{"BPM + A / B",  "SWING / EXACT BPM"},
	}
	y := g.y + 52 * dp
	step := (g.h - 68 * dp) / 14.0
	sc := clamp_f32_ui(min(g.w / 320.0, step * 0.42 / 7.0), 0.78 * dp, 1.15 * dp)
	for row in lines {
		draw_text(dl, row[0], g.x + 16 * dp, y + step * 0.5, sc, COL_ORANGE, 0.0, 0.5)
		draw_text(dl, row[1], g.x + g.w * 0.42, y + step * 0.5, sc, COL_TEXT_PRI, 0.0, 0.5)
		y += step
	}
}
