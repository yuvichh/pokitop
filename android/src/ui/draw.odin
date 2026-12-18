package poketop_ui

import "core:math"

MAX_PRIMS :: 16384

PRIM_RECT_FILL   :: f32(0)
PRIM_RECT_STROKE :: f32(1)
PRIM_CIRCLE      :: f32(2)
PRIM_ARC         :: f32(3)
PRIM_LINE        :: f32(4)

Color :: [4]f32

Rect :: struct {
	x, y, w, h: f32,
}

Prim :: struct {
	pos_size: [4]f32, // rect: (x, y, w, h), circle/arc: (cx, cy, r, r), line: (x0, y0, x1, y1)
	color:    [4]f32, // straight RGBA 0..1
	params:   [4]f32, // (radius, thickness, kind, blur)
	extra:    [4]f32, // arc: (start_rad, sweep_rad, 0, 0)
}

Draw_List :: struct {
	prims: [MAX_PRIMS]Prim,
	count: i32,
}

// Color palette matching the iOS/iPadOS SwiftUI app identically.
COL_BACKDROP     :: Color{0.043, 0.047, 0.055, 1.0}
COL_DECK_BG      :: Color{0.075, 0.080, 0.092, 1.0}
COL_DECK_CARD    :: Color{0.105, 0.112, 0.128, 1.0}
COL_DECK_CARD_HI :: Color{0.145, 0.153, 0.174, 1.0}
COL_DECK_BORDER  :: Color{0.200, 0.210, 0.240, 1.0}
COL_WAVE_BG      :: Color{0.045, 0.048, 0.056, 1.0}

COL_PCB_BODY     :: Color{0.088, 0.092, 0.100, 1.0}
COL_PCB_DARK     :: Color{0.068, 0.071, 0.078, 1.0}
COL_PCB_EDGE     :: Color{0.215, 0.205, 0.185, 0.78}
COL_PCB_TRACE    :: Color{0.145, 0.150, 0.162, 0.55}
COL_COPPER_GOLD  :: Color{0.780, 0.620, 0.340, 1.0}
COL_SOLDER       :: Color{0.640, 0.660, 0.700, 1.0}
COL_SILK_WHITE   :: Color{0.890, 0.880, 0.840, 1.0}
COL_SILK_DIM     :: Color{0.560, 0.560, 0.540, 1.0}

COL_ORANGE       :: Color{1.000, 0.353, 0.122, 1.0}
COL_LED_RED      :: Color{1.000, 0.180, 0.120, 1.0}
COL_LED_AMBER    :: Color{1.000, 0.680, 0.160, 1.0}
COL_MELODIC      :: Color{0.340, 0.760, 0.860, 1.0}
COL_DRUM         :: COL_ORANGE

COL_LCD_BG       :: Color{0.735, 0.768, 0.648, 1.0}
COL_LCD_BG_HI    :: Color{0.770, 0.802, 0.685, 1.0}
COL_LCD_INK      :: Color{0.102, 0.125, 0.094, 1.0}
COL_LCD_GHOST    :: Color{0.102, 0.125, 0.094, 0.095}
COL_LCD_BEZEL    :: Color{0.050, 0.053, 0.058, 1.0}

COL_BTN_WELL     :: Color{0.045, 0.047, 0.052, 1.0}
COL_BTN_RING     :: Color{0.250, 0.260, 0.285, 1.0}
COL_BTN_CAP      :: Color{0.175, 0.180, 0.195, 1.0}
COL_BTN_CAP_FN   :: Color{0.215, 0.220, 0.238, 1.0}

COL_TEXT_PRI     :: Color{0.940, 0.940, 0.920, 1.0}
COL_TEXT_SEC     :: Color{0.620, 0.630, 0.660, 1.0}
COL_TEXT_MUTED   :: Color{0.420, 0.430, 0.470, 1.0}
COL_WHITE        :: Color{1.0, 1.0, 1.0, 1.0}
COL_BLACK        :: Color{0.0, 0.0, 0.0, 1.0}

with_alpha :: proc "contextless" (c: Color, a: f32) -> Color {
	return {c[0], c[1], c[2], c[3] * a}
}

rect_contains :: proc "contextless" (r: Rect, px, py: f32) -> bool {
	return px >= r.x && px <= r.x + r.w && py >= r.y && py <= r.y + r.h
}

rect_inset :: proc "contextless" (r: Rect, d: f32) -> Rect {
	return {r.x + d, r.y + d, max(f32(0), r.w - d * 2), max(f32(0), r.h - d * 2)}
}

dl_reset :: proc "contextless" (dl: ^Draw_List) {
	dl.count = 0
}

dl_push :: proc "contextless" (dl: ^Draw_List, p: Prim) {
	if dl.count < MAX_PRIMS {
		dl.prims[dl.count] = p
		dl.count += 1
	}
}

draw_rect :: proc "contextless" (dl: ^Draw_List, r: Rect, radius: f32, col: Color, blur: f32 = 0) {
	if r.w <= 0 || r.h <= 0 || col[3] <= 0.001 {return}
	dl_push(dl, Prim{
		pos_size = {r.x, r.y, r.w, r.h},
		color    = col,
		params   = {radius, 0, PRIM_RECT_FILL, blur},
	})
}

draw_rect_stroke :: proc "contextless" (dl: ^Draw_List, r: Rect, radius, thickness: f32, col: Color) {
	if r.w <= 0 || r.h <= 0 || col[3] <= 0.001 {return}
	dl_push(dl, Prim{
		pos_size = {r.x, r.y, r.w, r.h},
		color    = col,
		params   = {radius, thickness, PRIM_RECT_STROKE, 0},
	})
}

draw_circle :: proc "contextless" (dl: ^Draw_List, cx, cy, r: f32, col: Color, blur: f32 = 0) {
	if r <= 0 || col[3] <= 0.001 {return}
	dl_push(dl, Prim{
		pos_size = {cx, cy, r, r},
		color    = col,
		params   = {r, 0, PRIM_CIRCLE, blur},
	})
}

draw_arc :: proc "contextless" (dl: ^Draw_List, cx, cy, r, thickness, start_rad, sweep_rad: f32, col: Color) {
	if r <= 0 || col[3] <= 0.001 || abs(sweep_rad) < 0.001 {return}
	dl_push(dl, Prim{
		pos_size = {cx, cy, r, r},
		color    = col,
		params   = {r, thickness, PRIM_ARC, 0},
		extra    = {start_rad, sweep_rad, 0, 0},
	})
}

draw_line :: proc "contextless" (dl: ^Draw_List, x0, y0, x1, y1, thickness: f32, col: Color) {
	if col[3] <= 0.001 {return}
	dl_push(dl, Prim{
		pos_size = {x0, y0, x1, y1},
		color    = col,
		params   = {0, thickness, PRIM_LINE, 0},
	})
}

text_width :: proc "contextless" (text: string, scale: f32) -> f32 {
	if len(text) == 0 {return 0}
	return f32(len(text)) * 6.0 * scale - scale
}

text_height :: proc "contextless" (scale: f32) -> f32 {
	return 7.0 * scale
}

// Draws crisp 5x7 bitmap text by merging contiguous horizontal pixel runs into minimal rects.
draw_text :: proc "contextless" (dl: ^Draw_List, text: string, x, y, scale: f32, col: Color, align_x: f32 = 0, align_y: f32 = 0) {
	if len(text) == 0 || col[3] <= 0.001 {return}
	tw := text_width(text, scale)
	th := text_height(scale)
	ox := x - tw * align_x
	oy := y - th * align_y
	px := scale
	for ci in 0 ..< len(text) {
		ch := text[ci]
		gx := ox + f32(ci) * 6.0 * px
		if ch == ' ' {continue}
		g := glyph_5x7(ch)
		for row in 0 ..< 7 {
			bits := g[row]
			if bits == 0 {continue}
			col_i := 0
			for col_i < 5 {
				if (bits & (1 << u32(4 - col_i))) != 0 {
					run := col_i
					for run < 5 && (bits & (1 << u32(4 - run))) != 0 {
						run += 1
					}
					dl_push(dl, Prim{
						pos_size = {gx + f32(col_i) * px, oy + f32(row) * px, f32(run - col_i) * px, px * 1.02},
						color    = col,
						params   = {px * 0.14, 0, PRIM_RECT_FILL, 0},
					})
					col_i = run
				} else {
					col_i += 1
				}
			}
		}
	}
}

draw_seven_seg :: proc "contextless" (dl: ^Draw_List, text: string, r: Rect, ink, ghost: Color) {
	chars: [4]u8 = {' ', ' ', ' ', ' '}
	dots: [4]bool
	cnt := 0
	for i in 0 ..< len(text) {
		ch := text[i]
		if ch == '.' && cnt > 0 {
			dots[cnt - 1] = true
		} else if cnt < 4 {
			chars[cnt] = ch
			cnt += 1
		}
	}
	if cnt < 4 {
		shift := 4 - cnt
		for i := 3; i >= shift; i -= 1 {
			chars[i] = chars[i - shift]
			dots[i] = dots[i - shift]
		}
		for i in 0 ..< shift {
			chars[i] = ' '
			dots[i] = false
		}
	}

	gap := r.w * 0.058
	dw := (r.w - gap * 3.0) * 0.25
	dh := r.h
	t := max(f32(2.2), min(dw * 0.22, dh * 0.135))
	rad := t * 0.36

	for i in 0 ..< 4 {
		x := r.x + f32(i) * (dw + gap)
		y := r.y
		m := seg_mask(chars[i])
		segs := [7]Rect{
			{x + t * 0.55, y, dw - t * 1.1, t},                                   // a
			{x + dw - t, y + t * 0.55, t, dh * 0.5 - t * 0.85},                   // b
			{x + dw - t, y + dh * 0.5 + t * 0.30, t, dh * 0.5 - t * 0.85},        // c
			{x + t * 0.55, y + dh - t, dw - t * 1.1, t},                          // d
			{x, y + dh * 0.5 + t * 0.30, t, dh * 0.5 - t * 0.85},                 // e
			{x, y + t * 0.55, t, dh * 0.5 - t * 0.85},                            // f
			{x + t * 0.55, y + dh * 0.5 - t * 0.5, dw - t * 1.1, t},              // g
		}
		for s_idx in 0 ..< 7 {
			on := (m & (1 << u32(s_idx))) != 0
			draw_rect(dl, segs[s_idx], rad, on ? ink : ghost)
		}
		if i < 3 {
			draw_circle(dl, x + dw + gap * 0.5, y + dh - t * 0.65, t * 0.45, dots[i] ? ink : ghost)
		}
	}
}

// Helper: allocation-free cstring byte buffer to string slice.
cstr_slice :: proc "contextless" (buf: []u8) -> string {
	n := 0
	for n < len(buf) && buf[n] != 0 {n += 1}
	return string(buf[:n])
}

// Allocation-free small integer formatters into caller-provided byte array.
fmt_u32 :: proc "contextless" (buf: []u8, val: i32, pad2: bool = false) -> string {
	v := val
	neg := v < 0
	if neg {v = -v}
	tmp: [16]u8
	tc := 0
	if v == 0 {
		tmp[tc] = '0'; tc += 1
	} else {
		for v > 0 && tc < 15 {
			tmp[tc] = u8('0' + v % 10)
			v /= 10
			tc += 1
		}
	}
	if pad2 && tc == 1 {
		tmp[tc] = '0'; tc += 1
	}
	if neg {
		tmp[tc] = '-'; tc += 1
	}
	out_n := min(tc, len(buf))
	for i in 0 ..< out_n {
		buf[i] = tmp[tc - 1 - i]
	}
	return string(buf[:out_n])
}

fmt_dec1 :: proc "contextless" (buf: []u8, val: f32) -> string {
	t := i32(math.round(val * 10.0))
	if t < 0 {t = 0}
	w := t / 10
	fr := t % 10
	s := fmt_u32(buf, w, false)
	n := len(s)
	if n + 2 <= len(buf) {
		buf[n] = '.'
		buf[n + 1] = u8('0' + fr)
		return string(buf[:n + 2])
	}
	return s
}

DEG2RAD :: f32(0.01745329251994329577)
