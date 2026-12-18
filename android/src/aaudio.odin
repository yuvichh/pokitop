package poketop_android

import "core:c"
import pe "pk:engine"

// Raw Odin FFI bindings for Android's native AAudio low-latency audio API (API 28+).
foreign import aaudio "system:aaudio"

AAudioStreamBuilder :: struct {}
AAudioStream        :: struct {}

aaudio_result_t               :: i32
aaudio_direction_t            :: i32
aaudio_format_t               :: i32
aaudio_data_callback_result_t :: i32
aaudio_sharing_mode_t         :: i32
aaudio_performance_mode_t     :: i32

AAUDIO_OK                                 :: aaudio_result_t(0)
AAUDIO_DIRECTION_OUTPUT                   :: aaudio_direction_t(0)
AAUDIO_DIRECTION_INPUT                    :: aaudio_direction_t(1)
AAUDIO_FORMAT_PCM_FLOAT                   :: aaudio_format_t(2)
AAUDIO_CALLBACK_RESULT_CONTINUE           :: aaudio_data_callback_result_t(0)
AAUDIO_CALLBACK_RESULT_STOP               :: aaudio_data_callback_result_t(1)
AAUDIO_SHARING_MODE_SHARED                :: aaudio_sharing_mode_t(1)
AAUDIO_PERFORMANCE_MODE_LOW_LATENCY       :: aaudio_performance_mode_t(12)

AAudioStream_dataCallback :: #type proc "c" (
	stream: ^AAudioStream,
	user_data: rawptr,
	audio_data: rawptr,
	num_frames: i32,
) -> aaudio_data_callback_result_t

AAudioStream_errorCallback :: #type proc "c" (
	stream: ^AAudioStream,
	user_data: rawptr,
	error: aaudio_result_t,
)

@(default_calling_convention = "c")
foreign aaudio {
	AAudio_createStreamBuilder :: proc(builder: ^^AAudioStreamBuilder) -> aaudio_result_t ---
	AAudioStreamBuilder_delete :: proc(builder: ^AAudioStreamBuilder) -> aaudio_result_t ---
	AAudioStreamBuilder_setDirection :: proc(builder: ^AAudioStreamBuilder, direction: aaudio_direction_t) ---
	AAudioStreamBuilder_setChannelCount :: proc(builder: ^AAudioStreamBuilder, channel_count: i32) ---
	AAudioStreamBuilder_setFormat :: proc(builder: ^AAudioStreamBuilder, format: aaudio_format_t) ---
	AAudioStreamBuilder_setSharingMode :: proc(builder: ^AAudioStreamBuilder, mode: aaudio_sharing_mode_t) ---
	AAudioStreamBuilder_setPerformanceMode :: proc(builder: ^AAudioStreamBuilder, mode: aaudio_performance_mode_t) ---
	AAudioStreamBuilder_setDataCallback :: proc(builder: ^AAudioStreamBuilder, cb: AAudioStream_dataCallback, user_data: rawptr) ---
	AAudioStreamBuilder_setErrorCallback :: proc(builder: ^AAudioStreamBuilder, cb: AAudioStream_errorCallback, user_data: rawptr) ---
	AAudioStreamBuilder_openStream :: proc(builder: ^AAudioStreamBuilder, stream: ^^AAudioStream) -> aaudio_result_t ---

	AAudioStream_requestStart :: proc(stream: ^AAudioStream) -> aaudio_result_t ---
	AAudioStream_requestStop :: proc(stream: ^AAudioStream) -> aaudio_result_t ---
	AAudioStream_close :: proc(stream: ^AAudioStream) -> aaudio_result_t ---
	AAudioStream_getSampleRate :: proc(stream: ^AAudioStream) -> i32 ---
	AAudioStream_getFramesPerBurst :: proc(stream: ^AAudioStream) -> i32 ---
	AAudioStream_setBufferSizeInFrames :: proc(stream: ^AAudioStream, num_frames: i32) -> aaudio_result_t ---
}

Audio_Backend :: struct {
	engine:       ^pe.Engine,
	out_stream:   ^AAudioStream,
	in_stream:    ^AAudioStream,
	out_sr:       i32,
	in_sr:        i32,
	out_restart:  bool,
	in_restart:   bool,
}

@(private = "file")
out_data_cb :: proc "c" (stream: ^AAudioStream, user_data, audio_data: rawptr, num_frames: i32) -> aaudio_data_callback_result_t {
	_ = stream
	ab := (^Audio_Backend)(user_data)
	if ab == nil || ab.engine == nil || audio_data == nil || num_frames <= 0 {
		return AAUDIO_CALLBACK_RESULT_CONTINUE
	}
	pe.poketop_render(ab.engine, ([^]f32)(audio_data), num_frames, ab.out_sr)
	return AAUDIO_CALLBACK_RESULT_CONTINUE
}

@(private = "file")
out_err_cb :: proc "c" (stream: ^AAudioStream, user_data: rawptr, err: aaudio_result_t) {
	_ = stream; _ = err
	ab := (^Audio_Backend)(user_data)
	if ab != nil {ab.out_restart = true}
}

@(private = "file")
in_data_cb :: proc "c" (stream: ^AAudioStream, user_data, audio_data: rawptr, num_frames: i32) -> aaudio_data_callback_result_t {
	_ = stream
	ab := (^Audio_Backend)(user_data)
	if ab == nil || ab.engine == nil || audio_data == nil || num_frames <= 0 {
		return AAUDIO_CALLBACK_RESULT_CONTINUE
	}
	pe.poketop_push_mic(ab.engine, ([^]f32)(audio_data), num_frames, ab.in_sr)
	return AAUDIO_CALLBACK_RESULT_CONTINUE
}

@(private = "file")
in_err_cb :: proc "c" (stream: ^AAudioStream, user_data: rawptr, err: aaudio_result_t) {
	_ = stream; _ = err
	ab := (^Audio_Backend)(user_data)
	if ab != nil {ab.in_restart = true}
}

audio_start_output :: proc "contextless" (ab: ^Audio_Backend) {
	if ab.out_stream != nil {return}
	builder: ^AAudioStreamBuilder
	if AAudio_createStreamBuilder(&builder) != AAUDIO_OK || builder == nil {return}
	defer AAudioStreamBuilder_delete(builder)

	AAudioStreamBuilder_setDirection(builder, AAUDIO_DIRECTION_OUTPUT)
	AAudioStreamBuilder_setChannelCount(builder, 2)
	AAudioStreamBuilder_setFormat(builder, AAUDIO_FORMAT_PCM_FLOAT)
	AAudioStreamBuilder_setSharingMode(builder, AAUDIO_SHARING_MODE_SHARED)
	AAudioStreamBuilder_setPerformanceMode(builder, AAUDIO_PERFORMANCE_MODE_LOW_LATENCY)
	AAudioStreamBuilder_setDataCallback(builder, out_data_cb, ab)
	AAudioStreamBuilder_setErrorCallback(builder, out_err_cb, ab)

	stream: ^AAudioStream
	if AAudioStreamBuilder_openStream(builder, &stream) != AAUDIO_OK || stream == nil {return}
	ab.out_sr = AAudioStream_getSampleRate(stream)
	if ab.out_sr <= 0 {ab.out_sr = 48000}
	burst := AAudioStream_getFramesPerBurst(stream)
	if burst > 0 {
		_ = AAudioStream_setBufferSizeInFrames(stream, burst * 2)
	}
	ab.out_stream = stream
	ab.out_restart = false
	if AAudioStream_requestStart(stream) != AAUDIO_OK {
		_ = AAudioStream_close(stream)
		ab.out_stream = nil
	}
}

audio_stop_output :: proc "contextless" (ab: ^Audio_Backend) {
	if ab.out_stream == nil {return}
	_ = AAudioStream_requestStop(ab.out_stream)
	_ = AAudioStream_close(ab.out_stream)
	ab.out_stream = nil
}

audio_start_input :: proc "contextless" (ab: ^Audio_Backend) {
	if ab.in_stream != nil {return}
	builder: ^AAudioStreamBuilder
	if AAudio_createStreamBuilder(&builder) != AAUDIO_OK || builder == nil {return}
	defer AAudioStreamBuilder_delete(builder)

	AAudioStreamBuilder_setDirection(builder, AAUDIO_DIRECTION_INPUT)
	AAudioStreamBuilder_setChannelCount(builder, 1)
	AAudioStreamBuilder_setFormat(builder, AAUDIO_FORMAT_PCM_FLOAT)
	AAudioStreamBuilder_setSharingMode(builder, AAUDIO_SHARING_MODE_SHARED)
	AAudioStreamBuilder_setPerformanceMode(builder, AAUDIO_PERFORMANCE_MODE_LOW_LATENCY)
	AAudioStreamBuilder_setDataCallback(builder, in_data_cb, ab)
	AAudioStreamBuilder_setErrorCallback(builder, in_err_cb, ab)

	stream: ^AAudioStream
	if AAudioStreamBuilder_openStream(builder, &stream) != AAUDIO_OK || stream == nil {return}
	ab.in_sr = AAudioStream_getSampleRate(stream)
	if ab.in_sr <= 0 {ab.in_sr = 48000}
	ab.in_stream = stream
	ab.in_restart = false
	if AAudioStream_requestStart(stream) != AAUDIO_OK {
		_ = AAudioStream_close(stream)
		ab.in_stream = nil
	}
}

audio_stop_input :: proc "contextless" (ab: ^Audio_Backend) {
	if ab.in_stream == nil {return}
	_ = AAudioStream_requestStop(ab.in_stream)
	_ = AAudioStream_close(ab.in_stream)
	ab.in_stream = nil
}

_keep_c :: c.int
