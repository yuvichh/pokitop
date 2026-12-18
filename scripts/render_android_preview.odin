package main

import "core:fmt"
import "core:math"
import "core:os"
import pe "pk:engine"
import ui "pk:android/src/ui"

// Exact CPU mirror of the GLES 3.00 SDF fragment shader in android/src/gles.odin
// so we can visually inspect Android phone & tablet renders without an emulator.
sd_round_box :: proc(px, py, bx, by, r: f32) -> f32 {
	rr := min(r, min(bx, by))
	qx := abs(px) - bx + rr
	qy := abs(py) - by + rr
	ox := max(qx, f32(0))
	oy := max(qy, f32(0))
	return math.sqrt(ox * ox + oy * oy) + min(max(qx, qy), f32(0)) - rr
}

sd_segment :: proc(px, py, ax, ay, bx, by: f32) -> f32 {
	pax := px - ax
	pay := py - ay
	bax := bx - ax
	bay := by - ay
	h := clamp((pax * bax + pay * bay) / max(bax * bax + bay * bay, f32(1e-6)), f32(0), f32(1))
	dx := pax - bax * h
	dy := pay - bay * h
	return math.sqrt(dx * dx + dy * dy)
}

smoothstep :: proc(e0, e1, x: f32) -> f32 {
	t := clamp((x - e0) / max(e1 - e0, f32(1e-6)), f32(0), f32(1))
	return t * t * (3.0 - 2.0 * t)
}

rasterize :: proc(dl: ^ui.Draw_List, w, h: i32, out_path: string) {
	pixels := make([]u8, int(w) * int(h) * 4)
	defer delete(pixels)
	for i := 0; i < len(pixels); i += 4 {
		pixels[i + 0] = 11
		pixels[i + 1] = 12
		pixels[i + 2] = 14
		pixels[i + 3] = 255
	}

	for pi in 0 ..< dl.count {
		p := dl.prims[pi]
		kind := p.params[2]
		rad := p.params[0]
		thick := p.params[1]
		blur := p.params[3]
		aa := max(f32(1.0), blur)
		pad := max(f32(2.0), blur * 2.0 + 1.5)

		min_x, min_y, max_x, max_y: f32
		if kind < 1.5 {
			min_x = p.pos_size[0] - pad - thick
			min_y = p.pos_size[1] - pad - thick
			max_x = p.pos_size[0] + p.pos_size[2] + pad + thick
			max_y = p.pos_size[1] + p.pos_size[3] + pad + thick
		} else if kind < 3.5 {
			r := rad + pad + thick
			min_x = p.pos_size[0] - r
			min_y = p.pos_size[1] - r
			max_x = p.pos_size[0] + r
			max_y = p.pos_size[1] + r
		} else {
			r := thick * 0.5 + pad
			min_x = min(p.pos_size[0], p.pos_size[2]) - r
			min_y = min(p.pos_size[1], p.pos_size[3]) - r
			max_x = max(p.pos_size[0], p.pos_size[2]) + r
			max_y = max(p.pos_size[1], p.pos_size[3]) + r
		}

		ix0 := clamp(i32(math.floor(min_x)), 0, w - 1)
		iy0 := clamp(i32(math.floor(min_y)), 0, h - 1)
		ix1 := clamp(i32(math.ceil(max_x)), 0, w - 1)
		iy1 := clamp(i32(math.ceil(max_y)), 0, h - 1)

		sr := p.color[0] * 255.0
		sg := p.color[1] * 255.0
		sb := p.color[2] * 255.0
		sa := p.color[3]

		for y := iy0; y <= iy1; y += 1 {
			py := f32(y) + 0.5
			row_off := int(y) * int(w) * 4
			for x := ix0; x <= ix1; x += 1 {
				px := f32(x) + 0.5
				d: f32 = 1e6
				if kind < 0.5 {
					hx := p.pos_size[2] * 0.5
					hy := p.pos_size[3] * 0.5
					d = sd_round_box(px - (p.pos_size[0] + hx), py - (p.pos_size[1] + hy), hx, hy, rad)
				} else if kind < 1.5 {
					hx := p.pos_size[2] * 0.5
					hy := p.pos_size[3] * 0.5
					d = abs(sd_round_box(px - (p.pos_size[0] + hx), py - (p.pos_size[1] + hy), hx, hy, rad)) - thick * 0.5
				} else if kind < 2.5 {
					dx := px - p.pos_size[0]
					dy := py - p.pos_size[1]
					d = math.sqrt(dx * dx + dy * dy) - rad
				} else if kind < 3.5 {
					rx := px - p.pos_size[0]
					ry := py - p.pos_size[1]
					ang := math.atan2(ry, rx)
					a0 := p.extra[0]
					sw := p.extra[1]
					TAU :: f32(6.2831853)
					diff := math.mod(ang - a0 + TAU * 2.0, TAU)
					if diff <= sw {
						d = abs(math.sqrt(rx * rx + ry * ry) - rad) - thick * 0.5
					} else {
						p0x := math.cos(a0) * rad
						p0y := math.sin(a0) * rad
						p1x := math.cos(a0 + sw) * rad
						p1y := math.sin(a0 + sw) * rad
						d0 := math.sqrt((rx - p0x) * (rx - p0x) + (ry - p0y) * (ry - p0y))
						d1 := math.sqrt((rx - p1x) * (rx - p1x) + (ry - p1y) * (ry - p1y))
						d = min(d0, d1) - thick * 0.5
					}
				} else {
					d = sd_segment(px, py, p.pos_size[0], p.pos_size[1], p.pos_size[2], p.pos_size[3]) - thick * 0.5
				}
				cov := 1.0 - smoothstep(-aa * 0.5, aa * 0.5, d)
				a := sa * cov
				if a < 0.002 {continue}
				inv := 1.0 - a
				idx := row_off + int(x) * 4
				pixels[idx + 0] = u8(clamp(sr * a + f32(pixels[idx + 0]) * inv, f32(0), f32(255)))
				pixels[idx + 1] = u8(clamp(sg * a + f32(pixels[idx + 1]) * inv, f32(0), f32(255)))
				pixels[idx + 2] = u8(clamp(sb * a + f32(pixels[idx + 2]) * inv, f32(0), f32(255)))
				pixels[idx + 3] = 255
			}
		}
	}
	hdr := fmt.tprintf("P6\n%d %d\n255\n", w, h)
	rgb := make([]u8, len(hdr) + int(w) * int(h) * 3)
	defer delete(rgb)
	copy(rgb[:len(hdr)], hdr)
	di := len(hdr)
	for i := 0; i < len(pixels); i += 4 {
		rgb[di + 0] = pixels[i + 0]
		rgb[di + 1] = pixels[i + 1]
		rgb[di + 2] = pixels[i + 2]
		di += 3
	}
	_ = os.write_entire_file(out_path, rgb)
	fmt.printf("Wrote %s (%dx%d, %d prims)\n", out_path, w, h, dl.count)
}

main :: proc() {
	e := pe.poketop_create()
	defer pe.poketop_destroy(e)

	// Start playback and advance into beat 1 so boxer, oscilloscope, and LEDs are alive!
	pe.poketop_button(e, i32(pe.Button.Play), 1)
	pe.poketop_button(e, i32(pe.Button.Play), 0)
	buf := make([]f32, 1024 * 2)
	defer delete(buf)
	for _ in 0 ..< 140 {
		pe.poketop_render(e, raw_data(buf), 1024, 48000)
	}
	// Let startup toast expire and trigger a crisp kick pulse
	pe.poketop_trigger_pad(e, 0, 1)
	pe.poketop_render(e, raw_data(buf), 512, 48000)

	st := new(ui.State)
	defer free(st)

	// 1. Android Phone Portrait (390x844dp @ 1.5x = 585x1266)
	ui.state_init(st, e, 585, 1266, 1.5)
	st.in_t = 36
	st.in_b = 24
	ui.state_sync(st, e, 0)
	ui.build_frame(st)
	rasterize(&st.draw_list, 585, 1266, "build/preview_android_phone.ppm")

	// 2. Android Phone Portrait with DECK drawer open (FX tab)
	st.deck_open = true
	st.tab = .FX
	pe.poketop_set_live_fx(e, 1) // LOOP 16 highlighted
	ui.state_sync(st, e, 0)
	ui.build_frame(st)
	rasterize(&st.draw_list, 585, 1266, "build/preview_android_phone_fx.ppm")
	pe.poketop_set_live_fx(e, 0)

	// 3. Android Tablet Landscape (1024x640dp @ 1.25x = 1280x800, SAMPLE tab)
	st.deck_open = false
	st.tab = .Sample
	st.in_t = 18
	st.in_b = 18
	st.width = 1280
	st.height = 800
	st.density = 1.25
	ui.state_sync(st, e, 0)
	ui.build_frame(st)
	rasterize(&st.draw_list, 1280, 800, "build/preview_android_tablet_sample.ppm")

	// 4. Android Tablet Landscape (SEQ tab)
	st.tab = .Seq
	ui.state_sync(st, e, 0)
	ui.build_frame(st)
	rasterize(&st.draw_list, 1280, 800, "build/preview_android_tablet_seq.ppm")

	// 5. Android Phone Landscape (800x380dp @ 1.5x = 1200x570, SLOTS tab)
	st.tab = .Slots
	st.width = 1200
	st.height = 570
	st.density = 1.5
	st.in_l = 32
	st.in_r = 16
	st.in_t = 8
	st.in_b = 12
	ui.state_sync(st, e, 0)
	ui.build_frame(st)
	rasterize(&st.draw_list, 1200, 570, "build/preview_android_phone_land.ppm")
}
