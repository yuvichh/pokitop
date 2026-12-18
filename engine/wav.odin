package poketop_engine

import "core:math"

read_u16_le :: proc "contextless" (d: []u8, off: int) -> u16 {
	return u16(d[off]) | (u16(d[off + 1]) << 8)
}

read_u32_le :: proc "contextless" (d: []u8, off: int) -> u32 {
	return u32(d[off]) | (u32(d[off + 1]) << 8) | (u32(d[off + 2]) << 16) | (u32(d[off + 3]) << 24)
}

write_u16_le :: proc "contextless" (d: []u8, off: int, v: u16) {
	d[off] = u8(v & 0xFF)
	d[off + 1] = u8((v >> 8) & 0xFF)
}

write_u32_le :: proc "contextless" (d: []u8, off: int, v: u32) {
	d[off] = u8(v & 0xFF)
	d[off + 1] = u8((v >> 8) & 0xFF)
	d[off + 2] = u8((v >> 16) & 0xFF)
	d[off + 3] = u8((v >> 24) & 0xFF)
}

// Decodes a RIFF/WAVE file (PCM 8/16/24/32-bit int or 32-bit IEEE float, mono or multi-channel),
// mixes down to mono, resamples linearly to SAMPLE_RATE, and writes directly into the slot.
// Zero heap allocations!
wav_load_into_slot :: proc "contextless" (e: ^Engine, slot_idx: i32, data: []u8, name: string) -> bool {
	if slot_idx < 0 || slot_idx >= NUM_SLOTS {return false}
	if len(data) < 44 {return false}
	if read_u32_le(data, 0) != 0x46464952 || read_u32_le(data, 8) != 0x45564157 { // 'RIFF', 'WAVE'
		return false
	}

	audio_fmt: u16 = 0
	channels: u16 = 0
	sr: u32 = 0
	bits: u16 = 0
	has_fmt := false
	data_off := 0
	data_size := 0

	pos := 12
	for pos + 8 <= len(data) {
		id := read_u32_le(data, pos)
		sz := int(read_u32_le(data, pos + 4))
		pos += 8
		if sz < 0 || pos + sz > len(data) {
			sz = len(data) - pos
		}
		if id == 0x20746D66 && sz >= 16 { // 'fmt '
			audio_fmt = read_u16_le(data, pos)
			channels = read_u16_le(data, pos + 2)
			sr = read_u32_le(data, pos + 4)
			bits = read_u16_le(data, pos + 14)
			if audio_fmt == 0xFFFE && sz >= 26 { // WAVE_FORMAT_EXTENSIBLE
				sub := read_u16_le(data, pos + 24)
				audio_fmt = sub
			}
			has_fmt = true
		} else if id == 0x61746164 { // 'data'
			data_off = pos
			data_size = sz
			break
		}
		pos += sz
		if (sz & 1) != 0 {pos += 1}
	}

	if !has_fmt || data_size <= 0 || channels == 0 || sr < 2000 || sr > 384000 {
		return false
	}
	valid_pcm := audio_fmt == 1 && (bits == 8 || bits == 16 || bits == 24 || bits == 32)
	valid_flt := audio_fmt == 3 && bits == 32
	if !valid_pcm && !valid_flt {
		return false
	}

	bytes_per_sample := int(bits / 8)
	frame_stride := bytes_per_sample * int(channels)
	num_in_frames := data_size / frame_stride
	if num_in_frames <= 0 {return false}

	// Free slot first and compact so we get maximum contiguous space.
	silence_slot_voices(e, slot_idx)
	e.slots[slot_idx].length = 0
	pool_compact(e)
	avail := POOL_SAMPLES - e.pool_used
	if avail <= 64 {
		set_toast(e, "FUL ", "MEMORY FULL")
		return false
	}

	ratio := f64(sr) / f64(SAMPLE_RATE)
	out_frames := i32(math.floor(f64(num_in_frames) / ratio))
	if out_frames < 1 {out_frames = 1}
	if out_frames > avail {out_frames = avail}

	read_mono :: proc "contextless" (
		data: []u8,
		base: int,
		frame: int,
		stride: int,
		channels: int,
		audio_fmt: u16,
		bits: u16,
	) -> f32 {
		sum: f32 = 0
		bps := int(bits / 8)
		foff := base + frame * stride
		for ch in 0 ..< channels {
			o := foff + ch * bps
			s: f32 = 0
			if audio_fmt == 3 && bits == 32 {
				u := read_u32_le(data, o)
				s = transmute(f32)u
			} else {
				switch bits {
				case 8:
					s = (f32(data[o]) - 128.0) / 128.0
				case 16:
					v := i16(read_u16_le(data, o))
					s = f32(v) / 32768.0
				case 24:
					v := i32(data[o]) | (i32(data[o + 1]) << 8) | (i32(data[o + 2]) << 16)
					if (v & 0x800000) != 0 {v |= -0x1000000}
					s = f32(v) / 8388608.0
				case 32:
					v := i32(read_u32_le(data, o))
					s = f32(f64(v) / 2147483648.0)
				}
			}
			sum += s
		}
		return clamp_f32(sum / f32(channels), -1.0, 1.0)
	}

	dst_off := e.pool_used
	for i in 0 ..< out_frames {
		src_f := f64(i) * ratio
		i0 := int(src_f)
		i1 := i0 + 1
		if i0 >= num_in_frames {i0 = num_in_frames - 1}
		if i1 >= num_in_frames {i1 = num_in_frames - 1}
		frac := f32(src_f - f64(i0))
		s0 := read_mono(data, data_off, i0, frame_stride, int(channels), audio_fmt, bits)
		s1 := read_mono(data, data_off, i1, frame_stride, int(channels), audio_fmt, bits)
		e.sample_pool[dst_off + i] = s0 + (s1 - s0) * frac
	}

	sl := &e.slots[slot_idx]
	init_slot_defaults(sl, slot_idx)
	sl.offset = dst_off
	sl.length = out_frames
	e.pool_used = dst_off + out_frames
	label := len(name) > 0 ? name : (sl.is_drum ? "KIT" : "SMPL")
	set_cstr_buf(sl.name[:], label)

	if sl.is_drum {
		slot_auto_slice(e, slot_idx, false)
	} else {
		sl.slice_count = 1
		sl.slices[0].offset = 0
		sl.slices[0].length = out_frames
	}
	e.sample_version += 1
	set_toast(e, "LOD ", "WAV IMPORTED")
	return true
}

// Exports a slot as 16-bit mono PCM WAV at SAMPLE_RATE.
// If out_buf is nil or empty, returns the exact byte size needed.
wav_export_slot :: proc "contextless" (e: ^Engine, slot_idx: i32, out_buf: []u8) -> i32 {
	if slot_idx < 0 || slot_idx >= NUM_SLOTS {return 0}
	sl := &e.slots[slot_idx]
	if sl.length <= 0 {return 0}
	data_bytes := sl.length * 2
	total := 44 + data_bytes
	if len(out_buf) < int(total) {
		return total
	}
	write_u32_le(out_buf, 0, 0x46464952) // 'RIFF'
	write_u32_le(out_buf, 4, u32(36 + data_bytes))
	write_u32_le(out_buf, 8, 0x45564157) // 'WAVE'
	write_u32_le(out_buf, 12, 0x20746D66) // 'fmt '
	write_u32_le(out_buf, 16, 16)
	write_u16_le(out_buf, 20, 1) // PCM
	write_u16_le(out_buf, 22, 1) // mono
	write_u32_le(out_buf, 24, SAMPLE_RATE)
	write_u32_le(out_buf, 28, SAMPLE_RATE * 2)
	write_u16_le(out_buf, 32, 2)
	write_u16_le(out_buf, 34, 16)
	write_u32_le(out_buf, 36, 0x61746164) // 'data'
	write_u32_le(out_buf, 40, u32(data_bytes))

	for i in 0 ..< sl.length {
		s := clamp_f32(e.sample_pool[sl.offset + i], -1.0, 1.0)
		v := i16(s * 32767.0)
		write_u16_le(out_buf, 44 + int(i) * 2, u16(v))
	}
	return total
}
