package poketop_android

import "core:c"
import ui "./ui"

// Raw Odin EGL + OpenGL ES 3.0 instanced SDF 2D renderer.
// Renders the entire PO-33 K.O! UI (up to 16,384 anti-aliased primitives) in a SINGLE draw call!

foreign import lib_egl "system:EGL"
foreign import lib_gl  "system:GLESv3"

EGLDisplay :: rawptr
EGLConfig  :: rawptr
EGLSurface :: rawptr
EGLContext :: rawptr
EGLint     :: i32
EGLBoolean :: u32

EGL_NO_DISPLAY         :: uintptr(0)
EGL_NO_SURFACE         :: uintptr(0)
EGL_NO_CONTEXT         :: uintptr(0)
EGL_DEFAULT_DISPLAY    :: uintptr(0)
EGL_NONE               :: EGLint(0x3038)
EGL_SURFACE_TYPE       :: EGLint(0x3033)
EGL_WINDOW_BIT         :: EGLint(0x0004)
EGL_RENDERABLE_TYPE    :: EGLint(0x3040)
EGL_OPENGL_ES3_BIT     :: EGLint(0x0040)
EGL_RED_SIZE           :: EGLint(0x3024)
EGL_GREEN_SIZE         :: EGLint(0x3023)
EGL_BLUE_SIZE          :: EGLint(0x3022)
EGL_ALPHA_SIZE         :: EGLint(0x3021)
EGL_CONTEXT_CLIENT_VER :: EGLint(0x3098)

GLuint    :: u32
GLint     :: i32
GLenum    :: u32
GLsizei   :: i32
GLsizeiptr :: int
GLboolean :: u8
GLfloat   :: f32

GL_FALSE           :: GLboolean(0)
GL_FLOAT           :: GLenum(0x1406)
GL_TRIANGLE_STRIP  :: GLenum(0x0005)
GL_BLEND           :: GLenum(0x0BE2)
GL_SRC_ALPHA       :: GLenum(0x0302)
GL_ONE_MINUS_SRC_A :: GLenum(0x0303)
GL_COLOR_BUFFER_BIT:: u32(0x00004000)
GL_ARRAY_BUFFER    :: GLenum(0x8892)
GL_STREAM_DRAW     :: GLenum(0x88E0)
GL_FRAGMENT_SHADER :: GLenum(0x8B30)
GL_VERTEX_SHADER   :: GLenum(0x8B31)

@(default_calling_convention = "c")
foreign lib_egl {
	eglGetDisplay :: proc(display_id: rawptr) -> EGLDisplay ---
	eglInitialize :: proc(dpy: EGLDisplay, major, minor: ^EGLint) -> EGLBoolean ---
	eglChooseConfig :: proc(dpy: EGLDisplay, attrib_list: [^]EGLint, configs: [^]EGLConfig, config_size: EGLint, num_config: ^EGLint) -> EGLBoolean ---
	eglCreateWindowSurface :: proc(dpy: EGLDisplay, config: EGLConfig, win: rawptr, attrib_list: [^]EGLint) -> EGLSurface ---
	eglCreateContext :: proc(dpy: EGLDisplay, config: EGLConfig, share_context: EGLContext, attrib_list: [^]EGLint) -> EGLContext ---
	eglMakeCurrent :: proc(dpy: EGLDisplay, draw, read: EGLSurface, ctx: EGLContext) -> EGLBoolean ---
	eglSwapBuffers :: proc(dpy: EGLDisplay, surface: EGLSurface) -> EGLBoolean ---
	eglDestroySurface :: proc(dpy: EGLDisplay, surface: EGLSurface) -> EGLBoolean ---
	eglDestroyContext :: proc(dpy: EGLDisplay, ctx: EGLContext) -> EGLBoolean ---
	eglTerminate :: proc(dpy: EGLDisplay) -> EGLBoolean ---
	eglSwapInterval :: proc(dpy: EGLDisplay, interval: EGLint) -> EGLBoolean ---
}

@(default_calling_convention = "c")
foreign lib_gl {
	glViewport :: proc(x, y: GLint, w, h: GLsizei) ---
	glClearColor :: proc(r, g, b, a: GLfloat) ---
	glClear :: proc(mask: u32) ---
	glEnable :: proc(cap: GLenum) ---
	glBlendFunc :: proc(sfactor, dfactor: GLenum) ---
	glCreateShader :: proc(shader_type: GLenum) -> GLuint ---
	glShaderSource :: proc(shader: GLuint, count: GLsizei, strs: [^]cstring, lengths: [^]GLint) ---
	glCompileShader :: proc(shader: GLuint) ---
	glCreateProgram :: proc() -> GLuint ---
	glAttachShader :: proc(program, shader: GLuint) ---
	glLinkProgram :: proc(program: GLuint) ---
	glDeleteShader :: proc(shader: GLuint) ---
	glDeleteProgram :: proc(program: GLuint) ---
	glUseProgram :: proc(program: GLuint) ---
	glGetUniformLocation :: proc(program: GLuint, name: cstring) -> GLint ---
	glUniform2f :: proc(location: GLint, v0, v1: GLfloat) ---
	glGenVertexArrays :: proc(n: GLsizei, arrays: [^]GLuint) ---
	glBindVertexArray :: proc(array: GLuint) ---
	glDeleteVertexArrays :: proc(n: GLsizei, arrays: [^]GLuint) ---
	glGenBuffers :: proc(n: GLsizei, buffers: [^]GLuint) ---
	glBindBuffer :: proc(target: GLenum, buffer: GLuint) ---
	glBufferData :: proc(target: GLenum, size: GLsizeiptr, data: rawptr, usage: GLenum) ---
	glBufferSubData :: proc(target: GLenum, offset: int, size: GLsizeiptr, data: rawptr) ---
	glDeleteBuffers :: proc(n: GLsizei, buffers: [^]GLuint) ---
	glEnableVertexAttribArray :: proc(index: GLuint) ---
	glVertexAttribPointer :: proc(index: GLuint, size: GLint, type: GLenum, normalized: GLboolean, stride: GLsizei, ptr: uintptr) ---
	glVertexAttribDivisor :: proc(index: GLuint, divisor: GLuint) ---
	glDrawArraysInstanced :: proc(mode: GLenum, first: GLint, count: GLsizei, instance_count: GLsizei) ---
}

VERT_SRC :: cstring(`#version 300 es
precision highp float;

layout(location = 0) in vec4 aPosSize;
layout(location = 1) in vec4 aColor;
layout(location = 2) in vec4 aParams; // radius, thickness, kind, blur
layout(location = 3) in vec4 aExtra;  // start_rad, sweep_rad, 0, 0

uniform vec2 uViewport;

out vec2 vPos;
out vec4 vPosSize;
out vec4 vColor;
out vec4 vParams;
out vec4 vExtra;

void main() {
    vec2 corner = vec2(float(gl_VertexID & 1), float((gl_VertexID >> 1) & 1));
    float kind = aParams.z;
    float blur = aParams.w;
    float thick = aParams.y;
    float pad = max(2.0, blur * 2.0 + 1.5);

    vec2 bmin, bmax;
    if (kind < 1.5) {
        // Rect fill / stroke
        bmin = aPosSize.xy - pad - thick;
        bmax = aPosSize.xy + aPosSize.zw + pad + thick;
    } else if (kind < 3.5) {
        // Circle / arc
        float r = aParams.x + pad + thick;
        bmin = aPosSize.xy - r;
        bmax = aPosSize.xy + r;
    } else {
        // Line capsule
        float r = thick * 0.5 + pad;
        bmin = min(aPosSize.xy, aPosSize.zw) - r;
        bmax = max(aPosSize.xy, aPosSize.zw) + r;
    }

    vec2 p = mix(bmin, bmax, corner);
    vPos = p;
    vPosSize = aPosSize;
    vColor = aColor;
    vParams = aParams;
    vExtra = aExtra;

    vec2 ndc = (p / uViewport) * 2.0 - 1.0;
    gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
}
`)

FRAG_SRC :: cstring(`#version 300 es
precision highp float;

in vec2 vPos;
in vec4 vPosSize;
in vec4 vColor;
in vec4 vParams;
in vec4 vExtra;

out vec4 oColor;

float sdRoundBox(vec2 p, vec2 b, float r) {
    float rr = min(r, min(b.x, b.y));
    vec2 q = abs(p) - b + rr;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - rr;
}

float sdSegment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a;
    vec2 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h);
}

void main() {
    float kind = vParams.z;
    float rad = vParams.x;
    float thick = vParams.y;
    float blur = vParams.w;
    float aa = max(1.0, blur);
    float d = 1e6;

    if (kind < 0.5) {
        vec2 halfSz = vPosSize.zw * 0.5;
        vec2 c = vPosSize.xy + halfSz;
        d = sdRoundBox(vPos - c, halfSz, rad);
    } else if (kind < 1.5) {
        vec2 halfSz = vPosSize.zw * 0.5;
        vec2 c = vPosSize.xy + halfSz;
        d = abs(sdRoundBox(vPos - c, halfSz, rad)) - thick * 0.5;
    } else if (kind < 2.5) {
        d = length(vPos - vPosSize.xy) - rad;
    } else if (kind < 3.5) {
        // Circular arc with rounded caps
        vec2 rel = vPos - vPosSize.xy;
        float ang = atan(rel.y, rel.x);
        float a0 = vExtra.x;
        float sw = vExtra.y;
        const float TAU = 6.2831853;
        float diff = mod(ang - a0 + TAU * 2.0, TAU);
        if (diff <= sw) {
            d = abs(length(rel) - rad) - thick * 0.5;
        } else {
            vec2 p0 = vec2(cos(a0), sin(a0)) * rad;
            vec2 p1 = vec2(cos(a0 + sw), sin(a0 + sw)) * rad;
            d = min(length(rel - p0), length(rel - p1)) - thick * 0.5;
        }
    } else {
        d = sdSegment(vPos, vPosSize.xy, vPosSize.zw) - thick * 0.5;
    }

    float cov = 1.0 - smoothstep(-aa * 0.5, aa * 0.5, d);
    float alpha = vColor.a * cov;
    if (alpha < 0.002) discard;
    oColor = vec4(vColor.rgb, alpha);
}
`)

Renderer :: struct {
	dpy:        EGLDisplay,
	surf:       EGLSurface,
	ctx:        EGLContext,
	program:    GLuint,
	vao:        GLuint,
	vbo:        GLuint,
	u_viewport: GLint,
	width:      i32,
	height:     i32,
	ready:      bool,
}

renderer_init :: proc "contextless" (r: ^Renderer, native_window: rawptr, w, h: i32) -> bool {
	renderer_destroy(r)
	dpy := eglGetDisplay(nil)
	if dpy == nil {return false}
	if eglInitialize(dpy, nil, nil) == 0 {return false}

	attribs := [?]EGLint{
		EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT,
		EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
		EGL_RED_SIZE, 8,
		EGL_GREEN_SIZE, 8,
		EGL_BLUE_SIZE, 8,
		EGL_ALPHA_SIZE, 8,
		EGL_NONE,
	}
	cfg: EGLConfig
	ncfg: EGLint
	if eglChooseConfig(dpy, &attribs[0], &cfg, 1, &ncfg) == 0 || ncfg == 0 {
		eglTerminate(dpy)
		return false
	}
	surf := eglCreateWindowSurface(dpy, cfg, native_window, nil)
	if surf == nil {
		eglTerminate(dpy)
		return false
	}
	ctx_attribs := [?]EGLint{EGL_CONTEXT_CLIENT_VER, 3, EGL_NONE}
	ctx := eglCreateContext(dpy, cfg, nil, &ctx_attribs[0])
	if ctx == nil {
		eglDestroySurface(dpy, surf)
		eglTerminate(dpy)
		return false
	}
	if eglMakeCurrent(dpy, surf, surf, ctx) == 0 {
		eglDestroyContext(dpy, ctx)
		eglDestroySurface(dpy, surf)
		eglTerminate(dpy)
		return false
	}
	_ = eglSwapInterval(dpy, 1)

	vs := glCreateShader(GL_VERTEX_SHADER)
	vsrc := VERT_SRC
	glShaderSource(vs, 1, &vsrc, nil)
	glCompileShader(vs)

	fs := glCreateShader(GL_FRAGMENT_SHADER)
	fsrc := FRAG_SRC
	glShaderSource(fs, 1, &fsrc, nil)
	glCompileShader(fs)

	prog := glCreateProgram()
	glAttachShader(prog, vs)
	glAttachShader(prog, fs)
	glLinkProgram(prog)
	glDeleteShader(vs)
	glDeleteShader(fs)

	vao, vbo: GLuint
	glGenVertexArrays(1, &vao)
	glBindVertexArray(vao)
	glGenBuffers(1, &vbo)
	glBindBuffer(GL_ARRAY_BUFFER, vbo)
	glBufferData(GL_ARRAY_BUFFER, ui.MAX_PRIMS * size_of(ui.Prim), nil, GL_STREAM_DRAW)

	stride := GLsizei(size_of(ui.Prim))
	for loc in u32(0) ..< 4 {
		glEnableVertexAttribArray(loc)
		glVertexAttribPointer(loc, 4, GL_FLOAT, GL_FALSE, stride, uintptr(loc * 16))
		glVertexAttribDivisor(loc, 1)
	}
	glBindVertexArray(0)

	glEnable(GL_BLEND)
	glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_A)

	r.dpy = dpy
	r.surf = surf
	r.ctx = ctx
	r.program = prog
	r.vao = vao
	r.vbo = vbo
	r.u_viewport = glGetUniformLocation(prog, "uViewport")
	r.width = max(i32(1), w)
	r.height = max(i32(1), h)
	r.ready = true
	return true
}

renderer_destroy :: proc "contextless" (r: ^Renderer) {
	if !r.ready {return}
	if r.vbo != 0 {glDeleteBuffers(1, &r.vbo)}
	if r.vao != 0 {glDeleteVertexArrays(1, &r.vao)}
	if r.program != 0 {glDeleteProgram(r.program)}
	if r.dpy != nil {
		eglMakeCurrent(r.dpy, nil, nil, nil)
		if r.ctx != nil {eglDestroyContext(r.dpy, r.ctx)}
		if r.surf != nil {eglDestroySurface(r.dpy, r.surf)}
		eglTerminate(r.dpy)
	}
	r^ = Renderer{}
}

renderer_draw :: proc "contextless" (r: ^Renderer, dl: ^ui.Draw_List) {
	if !r.ready || dl.count <= 0 {return}
	glViewport(0, 0, r.width, r.height)
	glClearColor(0.043, 0.047, 0.055, 1.0)
	glClear(GL_COLOR_BUFFER_BIT)

	glUseProgram(r.program)
	glUniform2f(r.u_viewport, f32(r.width), f32(r.height))
	glBindVertexArray(r.vao)
	glBindBuffer(GL_ARRAY_BUFFER, r.vbo)
	glBufferSubData(GL_ARRAY_BUFFER, 0, int(dl.count) * size_of(ui.Prim), &dl.prims[0])
	glDrawArraysInstanced(GL_TRIANGLE_STRIP, 0, 4, dl.count)
	glBindVertexArray(0)

	eglSwapBuffers(r.dpy, r.surf)
}

_keep_gl_c :: c.int
