package poketop_android

import "core:c/libc"
import pe "pk:engine"
import ui "./ui"

@(default_calling_convention = "c")
foreign {
	po_bridge_log :: proc(msg: cstring) ---
	po_bridge_has_mic :: proc() -> i32 ---
	po_bridge_request_mic :: proc() ---
	po_bridge_open_wav_picker :: proc(slot: i32) ---
	po_bridge_read_file :: proc(path: cstring, out_data: ^([^]u8), out_len: ^i32) -> i32 ---
	po_bridge_write_file :: proc(path: cstring, data: [^]u8, len: i32) ---
	po_bridge_free :: proc(ptr: rawptr) ---
}

App :: struct {
	engine:          ^pe.Engine,
	audio:           Audio_Backend,
	renderer:        Renderer,
	ui_state:        ^ui.State,
	save_path:       [512]u8,
	has_save_path:   bool,
	dirty_save:      bool,
	save_cooldown:   f32,
	mic_requested:   bool,
	mic_granted:     bool,
	resumed:         bool,
}

@(private = "file")
g_app: App

build_save_path :: proc "contextless" (base: cstring) {
	if base == nil {return}
	s := string(base)
	suffix := "/session.po33"
	if len(s) + len(suffix) + 1 >= len(g_app.save_path) {return}
	pos := 0
	for i in 0 ..< len(s) {
		g_app.save_path[pos] = s[i]; pos += 1
	}
	for i in 0 ..< len(suffix) {
		g_app.save_path[pos] = suffix[i]; pos += 1
	}
	g_app.save_path[pos] = 0
	g_app.has_save_path = true
}

save_session :: proc "contextless" () {
	if !g_app.has_save_path || g_app.engine == nil {return}
	need := pe.poketop_serialize(g_app.engine, nil, 0)
	if need <= 0 {return}
	buf := ([^]u8)(libc.malloc(uint(need)))
	if buf == nil {return}
	defer libc.free(buf)
	written := pe.poketop_serialize(g_app.engine, buf, need)
	if written == need {
		po_bridge_write_file(cstring(&g_app.save_path[0]), buf, written)
	}
	g_app.dirty_save = false
	g_app.save_cooldown = 0
}

restore_session :: proc "contextless" () {
	if !g_app.has_save_path || g_app.engine == nil {return}
	data: [^]u8
	length: i32
	if po_bridge_read_file(cstring(&g_app.save_path[0]), &data, &length) != 0 && data != nil {
		_ = pe.poketop_deserialize(g_app.engine, data, length)
		po_bridge_free(data)
	}
}

@(export)
po_android_init :: proc "c" (data_path: cstring, density: f32) {
	g_app.engine = pe.poketop_create()
	g_app.ui_state = (^ui.State)(libc.calloc(1, size_of(ui.State)))
	build_save_path(data_path)
	restore_session()
	if g_app.ui_state != nil && g_app.engine != nil {
		ui.state_init(g_app.ui_state, g_app.engine, 1080, 2400, density)
	}
	g_app.audio.engine = g_app.engine
	g_app.mic_granted = po_bridge_has_mic() != 0
	po_bridge_log("Poketop raw Odin PO-33 engine initialized")
}

@(export)
po_android_surface_created :: proc "c" (native_window: rawptr, w, h: i32) {
	_ = renderer_init(&g_app.renderer, native_window, w, h)
	if g_app.ui_state != nil {
		g_app.ui_state.width = f32(max(i32(100), w))
		g_app.ui_state.height = f32(max(i32(100), h))
	}
	if g_app.resumed {
		audio_start_output(&g_app.audio)
	}
}

@(export)
po_android_surface_resized :: proc "c" (w, h: i32) {
	g_app.renderer.width = max(i32(1), w)
	g_app.renderer.height = max(i32(1), h)
	if g_app.ui_state != nil {
		g_app.ui_state.width = f32(max(i32(100), w))
		g_app.ui_state.height = f32(max(i32(100), h))
	}
}

@(export)
po_android_surface_destroyed :: proc "c" () {
	renderer_destroy(&g_app.renderer)
}

@(export)
po_android_insets :: proc "c" (l, t, r, b, density: f32) {
	if g_app.ui_state == nil {return}
	g_app.ui_state.in_l = l
	g_app.ui_state.in_t = t
	g_app.ui_state.in_r = r
	g_app.ui_state.in_b = b
	if density >= 0.75 {
		g_app.ui_state.density = density
	}
}

@(export)
po_android_lifecycle :: proc "c" (resumed: i32) {
	g_app.resumed = resumed != 0
	if g_app.resumed {
		audio_start_output(&g_app.audio)
	} else {
		audio_stop_input(&g_app.audio)
		audio_stop_output(&g_app.audio)
		save_session()
	}
}

@(export)
po_android_touch :: proc "c" (pointer_id, action: i32, x, y: f32) {
	if g_app.ui_state == nil || g_app.engine == nil {return}
	act := ui.handle_touch(g_app.ui_state, g_app.engine, pointer_id, action, x, y)
	if act.dirty_save {
		g_app.dirty_save = true
		g_app.save_cooldown = 1.5
	}
	if act.open_wav_picker {
		po_bridge_open_wav_picker(act.wav_slot)
	}
	if act.request_mic && !g_app.mic_granted && !g_app.mic_requested {
		g_app.mic_requested = true
		po_bridge_request_mic()
	}
}

@(export)
po_android_mic_permission :: proc "c" (granted: i32) {
	g_app.mic_granted = granted != 0
	g_app.mic_requested = false
	if g_app.mic_granted {
		if g_app.ui_state != nil {ui.state_show_banner(g_app.ui_state, "MICROPHONE READY")}
		audio_start_input(&g_app.audio)
	} else {
		if g_app.ui_state != nil {ui.state_show_banner(g_app.ui_state, "MIC PERMISSION DENIED")}
	}
}

@(export)
po_android_wav_loaded :: proc "c" (slot: i32, data: [^]u8, length: i32, name: cstring) {
	if g_app.engine == nil || data == nil || length <= 0 {return}
	ok := pe.poketop_load_wav(g_app.engine, slot, data, length, name)
	if g_app.ui_state != nil {
		if ok != 0 {
			ui.state_show_banner(g_app.ui_state, "WAV SAMPLE LOADED")
			save_session()
		} else {
			ui.state_show_banner(g_app.ui_state, "WAV LOAD FAILED")
		}
	}
}

@(export)
po_android_frame :: proc "c" () {
	if g_app.engine == nil || g_app.ui_state == nil {return}

	dt := f32(1.0 / 60.0)
	if g_app.audio.out_restart && g_app.resumed {
		audio_stop_output(&g_app.audio)
		audio_start_output(&g_app.audio)
	}
	if g_app.audio.in_restart && g_app.resumed && g_app.mic_granted {
		audio_stop_input(&g_app.audio)
		audio_start_input(&g_app.audio)
	}

	ui.state_sync(g_app.ui_state, g_app.engine, dt)

	// Start/stop mic capture on demand
	if g_app.ui_state.snap.want_mic != 0 {
		if g_app.mic_granted {
			audio_start_input(&g_app.audio)
		} else if !g_app.mic_requested {
			g_app.mic_requested = true
			po_bridge_request_mic()
		}
	} else if g_app.audio.in_stream != nil {
		audio_stop_input(&g_app.audio)
	}

	if g_app.dirty_save {
		g_app.save_cooldown -= dt
		if g_app.save_cooldown <= 0 {
			save_session()
		}
	}

	if g_app.renderer.ready {
		ui.build_frame(g_app.ui_state)
		renderer_draw(&g_app.renderer, &g_app.ui_state.draw_list)
	}
}

@(export)
po_android_shutdown :: proc "c" () {
	save_session()
	audio_stop_input(&g_app.audio)
	audio_stop_output(&g_app.audio)
	renderer_destroy(&g_app.renderer)
	if g_app.ui_state != nil {
		libc.free(g_app.ui_state)
		g_app.ui_state = nil
	}
	if g_app.engine != nil {
		pe.poketop_destroy(g_app.engine)
		g_app.engine = nil
	}
}
