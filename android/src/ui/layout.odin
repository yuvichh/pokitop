package poketop_ui

import pe "pk:engine"

Deck_Tab :: enum i32 {
	Sample = 0,
	Seq    = 1,
	FX     = 2,
	Slots  = 3,
}

Layout_Mode :: enum i32 {
	Phone_Portrait,
	Side_Deck,   // Phone landscape or Tablet landscape
	Bottom_Deck, // Tablet portrait
}

Layout :: struct {
	mode:          Layout_Mode,
	width, height: f32,
	dp:            f32, // pixels per dp (density)
	safe:          Rect,

	// Hardware PO-33 unit rects
	hw_outer:      Rect,
	hw_tab:        Rect,
	hw_body:       Rect,
	show_tab:      bool,
	top_strip:     Rect,
	lcd_rect:      Rect,
	legend_rect:   Rect,
	matrix_rect:   Rect,
	buttons:       [23]Rect,
	knobs:         [2]Rect,
	knob_centers:  [2][2]f32,
	knob_radius:   f32,

	// Phone portrait utility bar buttons
	show_top_bar:  bool,
	btn_deck:      Rect,
	btn_wav_top:   Rect,
	btn_guide_top: Rect,

	// Studio Deck rects (visible in Side_Deck, Bottom_Deck, or when deck_open on phone)
	deck_visible:  bool,
	deck_is_modal: bool,
	deck_rect:     Rect,
	deck_tabs:     [4]Rect,
	deck_mem_rect: Rect,
	deck_close:    Rect, // only when modal on phone
	deck_body:     Rect,

	// Sample tab controls
	btn_audition:  Rect,
	btn_rec:       Rect,
	btn_import:    Rect,
	btn_clear_slot:Rect,
	wave_rect:     Rect,
	mode_btns:     [3]Rect,
	btn_lofi:      Rect,
	btn_scale:     Rect,
	btn_autoslice: Rect,
	btn_even16:    Rect,
	param_sliders: [4]Rect, // pitch, vol, cutoff, res

	// Seq tab controls
	pat_btns:      [16]Rect,
	btn_pat_cpy:   Rect,
	btn_pat_clr:   Rect,
	chain_rect:    Rect,
	btn_chn_add:   Rect,
	btn_chn_clr:   Rect,
	seq_grid_rect: Rect,
	seq_row_slots: [16]i32,
	seq_row_count: i32,
	seq_row_rects: [16]Rect,
	seq_cells:     [16][16]Rect,
	seq_sliders:   [3]Rect, // bpm, swing, vol

	// FX tab controls
	fx_pads:       [16]Rect,

	// Slots tab controls
	slot_cards:    [16]Rect,
	btn_reset:     Rect,
	btn_guide_deck:Rect,

	// Guide modal overlay
	guide_rect:    Rect,
	guide_close:   Rect,
}

compute_layout :: proc "contextless" (
	l: ^Layout,
	w, h, density: f32,
	in_l, in_t, in_r, in_b: f32,
	deck_open: bool,
	snap: ^pe.Snapshot,
) {
	l^ = Layout{}
	dp := max(f32(1.0), density)
	l.width = max(f32(100), w)
	l.height = max(f32(100), h)
	l.dp = dp

	l.safe = Rect{
		x = in_l,
		y = in_t,
		w = max(f32(100), w - in_l - in_r),
		h = max(f32(100), h - in_t - in_b),
	}

	w_dp := l.safe.w / dp
	h_dp := l.safe.h / dp
	min_dp := min(w_dp, h_dp)
	is_landscape := l.safe.w > l.safe.h * 1.10
	is_tablet := min_dp >= 580.0

	if is_landscape && w_dp >= 600.0 {
		l.mode = .Side_Deck
	} else if is_tablet && !is_landscape {
		l.mode = .Bottom_Deck
	} else {
		l.mode = .Phone_Portrait
	}

	pad := (is_tablet ? 14.0 : 8.0) * dp
	sx := l.safe.x + pad
	sy := l.safe.y + pad * 0.7
	sw := l.safe.w - pad * 2
	sh := l.safe.h - pad * 1.4

	switch l.mode {
	case .Side_Deck:
		gap := 12.0 * dp
		hw_w := clamp_f32_ui(min(sw * 0.40, sh * 0.60), 270.0 * dp, 480.0 * dp)
		l.hw_outer = Rect{sx, sy, hw_w, sh}
		l.show_tab = h_dp >= 500.0
		l.deck_visible = true
		l.deck_rect = Rect{sx + hw_w + gap, sy, sw - hw_w - gap, sh}
	case .Bottom_Deck:
		gap := 12.0 * dp
		deck_h := clamp_f32_ui(sh * 0.39, 250.0 * dp, 380.0 * dp)
		hw_h := sh - deck_h - gap
		hw_w := min(sw, hw_h * 0.64)
		l.hw_outer = Rect{sx + (sw - hw_w) * 0.5, sy, hw_w, hw_h}
		l.show_tab = true
		l.deck_visible = true
		l.deck_rect = Rect{sx, sy + hw_h + gap, sw, deck_h}
	case .Phone_Portrait:
		l.show_top_bar = true
		bar_h := 32.0 * dp
		bw := 54.0 * dp
		qw := 30.0 * dp
		bgap := 6.0 * dp
		ry := sy + 2.0 * dp
		l.btn_guide_top = Rect{sx + sw - qw, ry, qw, bar_h - 4 * dp}
		l.btn_wav_top = Rect{l.btn_guide_top.x - bgap - 48 * dp, ry, 48 * dp, bar_h - 4 * dp}
		l.btn_deck = Rect{l.btn_wav_top.x - bgap - bw, ry, bw, bar_h - 4 * dp}

		avail_h := sh - bar_h - 6.0 * dp
		hw_w := min(sw, avail_h * 0.60)
		l.hw_outer = Rect{sx + (sw - hw_w) * 0.5, sy + bar_h + 6.0 * dp, hw_w, avail_h}
		l.show_tab = h_dp >= 640.0
		if deck_open {
			l.deck_visible = true
			l.deck_is_modal = true
			mh := min(sh * 0.72, 500.0 * dp)
			l.deck_rect = Rect{sx, sy + sh - mh, sw, mh}
		}
	}

	compute_hardware_layout(l)
	if l.deck_visible {
		compute_deck_layout(l, snap)
	}

	// Guide modal centered
	gw := min(sw, 440.0 * dp)
	gh := min(sh * 0.86, 520.0 * dp)
	l.guide_rect = Rect{sx + (sw - gw) * 0.5, sy + (sh - gh) * 0.5, gw, gh}
	l.guide_close = Rect{l.guide_rect.x + l.guide_rect.w - 44 * dp, l.guide_rect.y + 10 * dp, 34 * dp, 26 * dp}
}

compute_hardware_layout :: proc "contextless" (l: ^Layout) {
	dp := l.dp
	o := l.hw_outer
	tab_h := l.show_tab ? clamp_f32_ui(o.h * 0.064, 22 * dp, 38 * dp) : f32(0)
	if l.show_tab {
		tw := o.w * 0.72
		l.hw_tab = Rect{o.x + (o.w - tw) * 0.5, o.y, tw, tab_h}
	}
	b := Rect{o.x, o.y + tab_h, o.w, o.h - tab_h}
	l.hw_body = b

	px := max(9 * dp, b.w * 0.042)
	py_top := max(8 * dp, b.h * 0.018)
	py_bot := max(10 * dp, b.h * 0.022)
	gap := max(5 * dp, b.h * 0.016)

	iw := b.w - px * 2
	ix := b.x + px
	cy := b.y + py_top

	top_h := 16 * dp
	l.top_strip = Rect{ix, cy, iw, top_h}
	cy += top_h + gap

	lcd_h := clamp_f32_ui(b.h * 0.272, 78 * dp, 192 * dp)
	l.lcd_rect = Rect{ix, cy, iw, lcd_h}
	cy += lcd_h + gap * 0.85

	leg_h := 13 * dp
	l.legend_rect = Rect{ix, cy, iw, leg_h}
	cy += leg_h + gap * 0.85

	mat_h := max(40 * dp, (b.y + b.h - py_bot) - cy)
	l.matrix_rect = Rect{ix, cy, iw, mat_h}

	// Exact 5x5 PO-33 K.O! matrix
	cg := clamp_f32_ui(min(iw, mat_h) * 0.024, 4 * dp, 10 * dp)
	cw := (iw - cg * 4) * 0.20
	ch := (mat_h - cg * 4) * 0.20
	cell := proc "contextless" (m: Rect, cw, ch, cg: f32, col, row: i32) -> Rect {
		return Rect{m.x + f32(col) * (cw + cg), m.y + f32(row) * (ch + cg), cw, ch}
	}

	l.buttons[i32(pe.Button.Sound)] = cell(l.matrix_rect, cw, ch, cg, 0, 0)
	l.buttons[i32(pe.Button.Pattern)] = cell(l.matrix_rect, cw, ch, cg, 1, 0)
	l.buttons[i32(pe.Button.BPM)] = cell(l.matrix_rect, cw, ch, cg, 2, 0)
	l.knobs[0] = cell(l.matrix_rect, cw, ch, cg, 3, 0)
	l.knobs[1] = cell(l.matrix_rect, cw, ch, cg, 4, 0)
	for k in 0 ..< 2 {
		kr := l.knobs[k]
		l.knob_centers[k] = {kr.x + kr.w * 0.5, kr.y + kr.h * 0.44}
	}
	l.knob_radius = min(cw, ch) * 0.36

	for pad in 0 ..< 16 {
		l.buttons[pad] = cell(l.matrix_rect, cw, ch, cg, i32(pad % 4), 1 + i32(pad / 4))
	}
	l.buttons[i32(pe.Button.Record)] = cell(l.matrix_rect, cw, ch, cg, 4, 1)
	l.buttons[i32(pe.Button.FX)] = cell(l.matrix_rect, cw, ch, cg, 4, 2)
	l.buttons[i32(pe.Button.Play)] = cell(l.matrix_rect, cw, ch, cg, 4, 3)
	l.buttons[i32(pe.Button.Write)] = cell(l.matrix_rect, cw, ch, cg, 4, 4)
}

compute_deck_layout :: proc "contextless" (l: ^Layout, snap: ^pe.Snapshot) {
	dp := l.dp
	d := l.deck_rect
	pad := 10 * dp
	ix := d.x + pad
	iy := d.y + pad
	iw := d.w - pad * 2
	ih := d.h - pad * 2

	hdr_h := 30 * dp
	tab_w := min(68 * dp, (iw - (l.deck_is_modal ? 110 * dp : 90 * dp)) * 0.25)
	for i in 0 ..< 4 {
		l.deck_tabs[i] = Rect{ix + f32(i) * (tab_w + 3 * dp), iy + 2 * dp, tab_w, hdr_h - 4 * dp}
	}
	right_x := ix + iw
	if l.deck_is_modal {
		cw := 32 * dp
		l.deck_close = Rect{right_x - cw, iy + 2 * dp, cw, hdr_h - 4 * dp}
		right_x -= cw + 6 * dp
	}
	mem_w := min(88 * dp, max(48 * dp, right_x - (ix + 4 * (tab_w + 3 * dp)) - 8 * dp))
	l.deck_mem_rect = Rect{right_x - mem_w, iy + 2 * dp, mem_w, hdr_h - 4 * dp}

	by := iy + hdr_h + 8 * dp
	bh := max(40 * dp, ih - hdr_h - 8 * dp)
	l.deck_body = Rect{ix, by, iw, bh}

	// --- SAMPLE TAB ---
	{
		row_h := 26 * dp
		rx := ix + iw
		gap := 5 * dp
		l.btn_clear_slot = Rect{rx - 38 * dp, by, 38 * dp, row_h}; rx -= 38 * dp + gap
		l.btn_import = Rect{rx - 44 * dp, by, 44 * dp, row_h}; rx -= 44 * dp + gap
		l.btn_rec = Rect{rx - 46 * dp, by, 46 * dp, row_h}; rx -= 46 * dp + gap
		l.btn_audition = Rect{rx - 34 * dp, by, 34 * dp, row_h}

		sl_h := clamp_f32_ui(bh * 0.20, 38 * dp, 52 * dp)
		mid_h := 26 * dp
		wy := by + row_h + 8 * dp
		wh := max(48 * dp, bh - row_h - mid_h - sl_h - 24 * dp)
		l.wave_rect = Rect{ix, wy, iw, wh}

		my := wy + wh + 8 * dp
		mx := ix
		for i in 0 ..< 3 {
			l.mode_btns[i] = Rect{mx, my, 40 * dp, mid_h}
			mx += 40 * dp + 4 * dp
		}
		l.btn_lofi = Rect{mx + 2 * dp, my, 50 * dp, mid_h}
		l.btn_scale = Rect{mx + 56 * dp, my, 52 * dp, mid_h}
		l.btn_even16 = Rect{ix + iw - 54 * dp, my, 54 * dp, mid_h}
		l.btn_autoslice = Rect{l.btn_even16.x - 4 * dp - 64 * dp, my, 64 * dp, mid_h}

		sly := my + mid_h + 8 * dp
		sg := 6 * dp
		sw := (iw - sg * 3) * 0.25
		for i in 0 ..< 4 {
			l.param_sliders[i] = Rect{ix + f32(i) * (sw + sg), sly, sw, sl_h}
		}
	}

	// --- SEQ TAB ---
	{
		row_h := 22 * dp
		rx := ix + iw
		l.btn_pat_clr = Rect{rx - 36 * dp, by, 36 * dp, row_h}; rx -= 40 * dp
		l.btn_pat_cpy = Rect{rx - 36 * dp, by, 36 * dp, row_h}; rx -= 40 * dp
		px := ix + 28 * dp
		pw_avail := max(80 * dp, rx - px)
		pw := (pw_avail - 15 * 2 * dp) / 16.0
		for i in 0 ..< 16 {
			l.pat_btns[i] = Rect{px + f32(i) * (pw + 2 * dp), by, pw, row_h}
		}

		cy := by + row_h + 6 * dp
		l.btn_chn_clr = Rect{ix + iw - 30 * dp, cy, 30 * dp, 20 * dp}
		l.btn_chn_add = Rect{l.btn_chn_clr.x - 4 * dp - 40 * dp, cy, 40 * dp, 20 * dp}
		l.chain_rect = Rect{ix + 28 * dp, cy, max(40 * dp, l.btn_chn_add.x - (ix + 32 * dp)), 20 * dp}

		sl_h := 36 * dp
		gy := cy + 26 * dp
		gh := max(48 * dp, bh - (row_h + 26 * dp + sl_h + 18 * dp))
		l.seq_grid_rect = Rect{ix, gy, iw, gh}

		// Visible slots (populated + active slot, capped to fit comfortably)
		cnt: i32 = 0
		for i in 0 ..< 16 {
			if snap.slot_has_audio[i] != 0 || i32(i) == snap.active_slot {
				l.seq_row_slots[cnt] = i32(i)
				cnt += 1
			}
		}
		l.seq_row_count = cnt
		lbl_w := min(64 * dp, iw * 0.20)
		ruler_h := 13 * dp
		fx_h := 13 * dp
		rows_h := max(20 * dp, gh - ruler_h - fx_h - 4 * dp)
		rh := rows_h / f32(max(i32(1), cnt))
		cg := 2 * dp
		cw := (iw - lbl_w - cg * 15) / 16.0
		for r in 0 ..< cnt {
			ry := gy + ruler_h + f32(r) * rh
			l.seq_row_rects[r] = Rect{ix, ry, lbl_w, max(f32(4), rh - 2 * dp)}
			for st in 0 ..< 16 {
				l.seq_cells[r][st] = Rect{ix + lbl_w + f32(st) * (cw + cg), ry, cw, max(f32(4), rh - 2 * dp)}
			}
		}

		sly := gy + gh + 6 * dp
		sg := 8 * dp
		sw := (iw - sg * 2) / 3.0
		for i in 0 ..< 3 {
			l.seq_sliders[i] = Rect{ix + f32(i) * (sw + sg), sly, sw, sl_h}
		}
	}

	// --- FX TAB ---
	{
		hdr := 18 * dp
		fg := 6 * dp
		fw := (iw - fg * 3) * 0.25
		fh := (bh - hdr - fg * 3) * 0.25
		for i in 0 ..< 16 {
			l.fx_pads[i] = Rect{ix + f32(i % 4) * (fw + fg), by + hdr + f32(i / 4) * (fh + fg), fw, fh}
		}
	}

	// --- SLOTS TAB ---
	{
		hdr := 16 * dp
		foot := 28 * dp
		sg := 5 * dp
		avail_h := max(60 * dp, bh - hdr * 2 - foot - 16 * dp)
		cw := (iw - sg * 3) * 0.25
		ch := (avail_h - sg * 2) * 0.25
		y0 := by + hdr
		for i in 0 ..< 8 {
			l.slot_cards[i] = Rect{ix + f32(i % 4) * (cw + sg), y0 + f32(i / 4) * (ch + sg), cw, ch}
		}
		y1 := y0 + 2 * (ch + sg) + hdr + 6 * dp
		for i in 0 ..< 8 {
			l.slot_cards[8 + i] = Rect{ix + f32(i % 4) * (cw + sg), y1 + f32(i / 4) * (ch + sg), cw, ch}
		}
		fy := by + bh - foot + 2 * dp
		l.btn_reset = Rect{ix + iw - 92 * dp, fy, 92 * dp, foot - 4 * dp}
		l.btn_guide_deck = Rect{l.btn_reset.x - 6 * dp - 72 * dp, fy, 72 * dp, foot - 4 * dp}
	}
}

clamp_f32_ui :: proc "contextless" (x, lo, hi: f32) -> f32 {
	if x < lo {return lo}
	if x > hi {return hi}
	return x
}
