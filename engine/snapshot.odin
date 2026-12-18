package poketop_engine

// Compact little-endian project serialization storing sample pool as int16 PCM (~2x smaller than f32)
// plus all slots, slices, patterns, chain, and global settings.

Save_Header :: struct #packed {
	magic:          u32,
	version:        u32,
	pool_used:      i32,
	active_slot:    i32,
	active_pattern: i32,
	master_volume:  i32,
	scale_mode:     i32,
	lofi_12bit:     i32,
	chain_len:      i32,
	bpm:            f32,
	swing:          f32,
	chain:          [MAX_CHAIN]u8,
	slots:          [NUM_SLOTS]Sound_Slot,
	patterns:       [NUM_PATTERNS]Pattern,
}

engine_serialized_size :: proc "contextless" (e: ^Engine) -> i32 {
	return i32(size_of(Save_Header)) + e.pool_used * 2
}

engine_serialize :: proc "contextless" (e: ^Engine, out_buf: []u8) -> i32 {
	if e.is_recording {
		record_stop(e)
	}
	pool_compact(e)
	needed := engine_serialized_size(e)
	if len(out_buf) < int(needed) {
		return needed
	}
	hdr := Save_Header{
		magic          = SNAPSHOT_MAGIC,
		version        = SNAPSHOT_VERSION,
		pool_used      = e.pool_used,
		active_slot    = e.active_slot,
		active_pattern = e.active_pattern,
		master_volume  = e.master_volume,
		scale_mode     = i32(e.scale_mode),
		lofi_12bit     = e.lofi_12bit ? 1 : 0,
		chain_len      = e.chain_len,
		bpm            = e.bpm,
		swing          = e.swing,
		chain          = e.chain,
		slots          = e.slots,
		patterns       = e.patterns,
	}
	hdr_bytes := ([^]u8)(&hdr)
	hsz := size_of(Save_Header)
	for i in 0 ..< hsz {
		out_buf[i] = hdr_bytes[i]
	}
	for i in 0 ..< e.pool_used {
		s := clamp_f32(e.sample_pool[i], -1.0, 1.0)
		v := i16(s * 32767.0)
		write_u16_le(out_buf, hsz + int(i) * 2, u16(v))
	}
	return needed
}

engine_deserialize :: proc "contextless" (e: ^Engine, data: []u8) -> bool {
	hsz := size_of(Save_Header)
	if len(data) < hsz {return false}
	hdr: Save_Header
	hdr_bytes := ([^]u8)(&hdr)
	for i in 0 ..< hsz {
		hdr_bytes[i] = data[i]
	}
	if hdr.magic != SNAPSHOT_MAGIC || hdr.version != SNAPSHOT_VERSION {
		return false
	}
	if hdr.pool_used < 0 || hdr.pool_used > POOL_SAMPLES {
		return false
	}
	if len(data) < hsz + int(hdr.pool_used) * 2 {
		return false
	}
	// Validate slot bounds before applying.
	for i in 0 ..< NUM_SLOTS {
		sl := hdr.slots[i]
		if sl.offset < 0 || sl.length < 0 || sl.offset + sl.length > hdr.pool_used {
			return false
		}
	}

	e.is_playing = false
	e.is_recording = false
	for &v in e.voices {v.active = false}

	e.pool_used = hdr.pool_used
	e.active_slot = clamp_i32(hdr.active_slot, 0, NUM_SLOTS - 1)
	e.active_pattern = clamp_i32(hdr.active_pattern, 0, NUM_PATTERNS - 1)
	e.master_volume = clamp_i32(hdr.master_volume, 1, 16)
	e.scale_mode = Scale_Mode(clamp_i32(hdr.scale_mode, 0, 3))
	e.lofi_12bit = hdr.lofi_12bit != 0
	e.chain_len = clamp_i32(hdr.chain_len, 1, MAX_CHAIN)
	e.chain_pos = 0
	e.bpm = clamp_f32(hdr.bpm, 60.0, 240.0)
	e.swing = clamp_f32(hdr.swing, 0.0, 1.0)
	e.chain = hdr.chain
	for i in 0 ..< e.chain_len {
		if e.chain[i] >= NUM_PATTERNS {e.chain[i] = 0}
	}
	e.slots = hdr.slots
	e.patterns = hdr.patterns
	for i in 0 ..< e.pool_used {
		v := i16(read_u16_le(data, hsz + int(i) * 2))
		e.sample_pool[i] = f32(v) / 32768.0
	}
	e.sample_version += 1
	return true
}
