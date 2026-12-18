#include <android_native_app_glue.h>
#include <android/input.h>
#include <android/log.h>
#include <android/native_window.h>
#include <android/configuration.h>
#include <jni.h>
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <pthread.h>

#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, "POKETOP", __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, "POKETOP", __VA_ARGS__)

/* Exported by raw Odin (android/src/main.odin) */
extern void po_android_init(const char *data_path, float density);
extern void po_android_surface_created(void *native_window, int32_t w, int32_t h);
extern void po_android_surface_resized(int32_t w, int32_t h);
extern void po_android_surface_destroyed(void);
extern void po_android_insets(float l, float t, float r, float b, float density);
extern void po_android_touch(int32_t pointer_id, int32_t action, float x, float y);
extern void po_android_lifecycle(int32_t resumed);
extern void po_android_frame(void);
extern void po_android_shutdown(void);
extern void po_android_mic_permission(int32_t granted);
extern void po_android_wav_loaded(int32_t slot, const uint8_t *data, int32_t len, const char *name);

static struct android_app *g_app = NULL;
static int g_has_window = 0;
static int g_resumed = 0;
static int32_t g_win_w = 0;
static int32_t g_win_h = 0;

/* Pending JNI callbacks delivered safely on the native app thread */
static pthread_mutex_t g_jni_mu = PTHREAD_MUTEX_INITIALIZER;
static int g_pending_insets = 0;
static float g_in_l = 0, g_in_t = 0, g_in_r = 0, g_in_b = 0, g_in_d = 0;
static int g_pending_mic = -1;
static int g_pending_wav = 0;
static int32_t g_wav_slot = 0;
static uint8_t *g_wav_bytes = NULL;
static int32_t g_wav_len = 0;
static char g_wav_name[16];

static JNIEnv *attach_env(int *did_attach) {
    *did_attach = 0;
    if (!g_app || !g_app->activity || !g_app->activity->vm) return NULL;
    JavaVM *vm = g_app->activity->vm;
    JNIEnv *env = NULL;
    if ((*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_6) != JNI_OK) {
        if ((*vm)->AttachCurrentThread(vm, &env, NULL) != JNI_OK) return NULL;
        *did_attach = 1;
    }
    return env;
}

static void detach_env(int did_attach) {
    if (did_attach && g_app && g_app->activity && g_app->activity->vm) {
        (*g_app->activity->vm)->DetachCurrentThread(g_app->activity->vm);
    }
}

/* Helpers called from raw Odin */
void po_bridge_log(const char *msg) {
    if (msg) LOGI("%s", msg);
}

int32_t po_bridge_has_mic(void) {
    int attached = 0;
    JNIEnv *env = attach_env(&attached);
    if (!env) return 0;
    jobject act = g_app->activity->clazz;
    jclass cls = (*env)->GetObjectClass(env, act);
    jmethodID mid = (*env)->GetMethodID(env, cls, "hasMicPermission", "()Z");
    jboolean ok = mid ? (*env)->CallBooleanMethod(env, act, mid) : JNI_FALSE;
    (*env)->DeleteLocalRef(env, cls);
    detach_env(attached);
    return ok ? 1 : 0;
}

void po_bridge_request_mic(void) {
    int attached = 0;
    JNIEnv *env = attach_env(&attached);
    if (!env) return;
    jobject act = g_app->activity->clazz;
    jclass cls = (*env)->GetObjectClass(env, act);
    jmethodID mid = (*env)->GetMethodID(env, cls, "requestMicPermission", "()V");
    if (mid) (*env)->CallVoidMethod(env, act, mid);
    (*env)->DeleteLocalRef(env, cls);
    detach_env(attached);
}

void po_bridge_open_wav_picker(int32_t slot) {
    int attached = 0;
    JNIEnv *env = attach_env(&attached);
    if (!env) return;
    jobject act = g_app->activity->clazz;
    jclass cls = (*env)->GetObjectClass(env, act);
    jmethodID mid = (*env)->GetMethodID(env, cls, "openWavPicker", "(I)V");
    if (mid) (*env)->CallVoidMethod(env, act, mid, (jint)slot);
    (*env)->DeleteLocalRef(env, cls);
    detach_env(attached);
}

int32_t po_bridge_read_file(const char *path, uint8_t **out_data, int32_t *out_len) {
    *out_data = NULL;
    *out_len = 0;
    if (!path) return 0;
    FILE *f = fopen(path, "rb");
    if (!f) return 0;
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (sz <= 0 || sz > 32 * 1024 * 1024) {
        fclose(f);
        return 0;
    }
    uint8_t *buf = (uint8_t *)malloc((size_t)sz);
    if (!buf) {
        fclose(f);
        return 0;
    }
    size_t got = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    if ((long)got != sz) {
        free(buf);
        return 0;
    }
    *out_data = buf;
    *out_len = (int32_t)sz;
    return 1;
}

void po_bridge_write_file(const char *path, const uint8_t *data, int32_t len) {
    if (!path || !data || len <= 0) return;
    FILE *f = fopen(path, "wb");
    if (!f) return;
    fwrite(data, 1, (size_t)len, f);
    fclose(f);
}

void po_bridge_free(void *ptr) {
    free(ptr);
}

/* JNI callbacks from PoketopActivity.java */
JNIEXPORT void JNICALL
Java_com_poketop_ko_PoketopActivity_nativeOnInsets(JNIEnv *env, jclass cls, jfloat l, jfloat t, jfloat r, jfloat b, jfloat density) {
    (void)env; (void)cls;
    pthread_mutex_lock(&g_jni_mu);
    g_in_l = l; g_in_t = t; g_in_r = r; g_in_b = b; g_in_d = density;
    g_pending_insets = 1;
    pthread_mutex_unlock(&g_jni_mu);
}

JNIEXPORT void JNICALL
Java_com_poketop_ko_PoketopActivity_nativeOnMicPermission(JNIEnv *env, jclass cls, jint granted) {
    (void)env; (void)cls;
    pthread_mutex_lock(&g_jni_mu);
    g_pending_mic = granted ? 1 : 0;
    pthread_mutex_unlock(&g_jni_mu);
}

JNIEXPORT void JNICALL
Java_com_poketop_ko_PoketopActivity_nativeOnWavLoaded(JNIEnv *env, jclass cls, jint slot, jbyteArray data, jstring name) {
    (void)cls;
    if (!data) return;
    jsize len = (*env)->GetArrayLength(env, data);
    if (len <= 0) return;
    uint8_t *copy = (uint8_t *)malloc((size_t)len);
    if (!copy) return;
    (*env)->GetByteArrayRegion(env, data, 0, len, (jbyte *)copy);

    char nbuf[16];
    memset(nbuf, 0, sizeof(nbuf));
    if (name) {
        const char *utf = (*env)->GetStringUTFChars(env, name, NULL);
        if (utf) {
            strncpy(nbuf, utf, sizeof(nbuf) - 1);
            (*env)->ReleaseStringUTFChars(env, name, utf);
        }
    }

    pthread_mutex_lock(&g_jni_mu);
    free(g_wav_bytes);
    g_wav_slot = (int32_t)slot;
    g_wav_bytes = copy;
    g_wav_len = (int32_t)len;
    memcpy(g_wav_name, nbuf, sizeof(nbuf));
    g_pending_wav = 1;
    pthread_mutex_unlock(&g_jni_mu);
}

static void flush_pending_jni(void) {
    pthread_mutex_lock(&g_jni_mu);
    int pi = g_pending_insets;
    float l = g_in_l, t = g_in_t, r = g_in_r, b = g_in_b, d = g_in_d;
    g_pending_insets = 0;

    int pm = g_pending_mic;
    g_pending_mic = -1;

    int pw = g_pending_wav;
    int32_t ws = g_wav_slot;
    uint8_t *wb = g_wav_bytes;
    int32_t wl = g_wav_len;
    char wn[16];
    memcpy(wn, g_wav_name, sizeof(wn));
    g_wav_bytes = NULL;
    g_pending_wav = 0;
    pthread_mutex_unlock(&g_jni_mu);

    if (pi) po_android_insets(l, t, r, b, d);
    if (pm >= 0) po_android_mic_permission(pm);
    if (pw && wb) {
        po_android_wav_loaded(ws, wb, wl, wn);
        free(wb);
    }
}

static int32_t handle_input(struct android_app *app, AInputEvent *event) {
    (void)app;
    if (AInputEvent_getType(event) != AINPUT_EVENT_TYPE_MOTION) {
        return 0;
    }
    int32_t raw_action = AMotionEvent_getAction(event);
    int32_t action = raw_action & AMOTION_EVENT_ACTION_MASK;
    int32_t ptr_idx = (raw_action & AMOTION_EVENT_ACTION_POINTER_INDEX_MASK)
                      >> AMOTION_EVENT_ACTION_POINTER_INDEX_SHIFT;

    switch (action) {
        case AMOTION_EVENT_ACTION_DOWN:
        case AMOTION_EVENT_ACTION_POINTER_DOWN: {
            int32_t pid = AMotionEvent_getPointerId(event, (size_t)ptr_idx);
            float x = AMotionEvent_getX(event, (size_t)ptr_idx);
            float y = AMotionEvent_getY(event, (size_t)ptr_idx);
            po_android_touch(pid, 0, x, y);
            return 1;
        }
        case AMOTION_EVENT_ACTION_MOVE: {
            size_t cnt = AMotionEvent_getPointerCount(event);
            for (size_t i = 0; i < cnt; i++) {
                int32_t pid = AMotionEvent_getPointerId(event, i);
                float x = AMotionEvent_getX(event, i);
                float y = AMotionEvent_getY(event, i);
                po_android_touch(pid, 1, x, y);
            }
            return 1;
        }
        case AMOTION_EVENT_ACTION_UP:
        case AMOTION_EVENT_ACTION_POINTER_UP: {
            int32_t pid = AMotionEvent_getPointerId(event, (size_t)ptr_idx);
            float x = AMotionEvent_getX(event, (size_t)ptr_idx);
            float y = AMotionEvent_getY(event, (size_t)ptr_idx);
            po_android_touch(pid, 2, x, y);
            return 1;
        }
        case AMOTION_EVENT_ACTION_CANCEL: {
            size_t cnt = AMotionEvent_getPointerCount(event);
            for (size_t i = 0; i < cnt; i++) {
                int32_t pid = AMotionEvent_getPointerId(event, i);
                po_android_touch(pid, 3, 0, 0);
            }
            return 1;
        }
        default:
            return 0;
    }
}

static void handle_cmd(struct android_app *app, int32_t cmd) {
    switch (cmd) {
        case APP_CMD_INIT_WINDOW:
            if (app->window != NULL) {
                g_win_w = ANativeWindow_getWidth(app->window);
                g_win_h = ANativeWindow_getHeight(app->window);
                po_android_surface_created(app->window, g_win_w, g_win_h);
                g_has_window = 1;
            }
            break;
        case APP_CMD_TERM_WINDOW:
            g_has_window = 0;
            po_android_surface_destroyed();
            break;
        case APP_CMD_WINDOW_RESIZED:
        case APP_CMD_CONFIG_CHANGED:
            if (app->window != NULL && g_has_window) {
                int32_t nw = ANativeWindow_getWidth(app->window);
                int32_t nh = ANativeWindow_getHeight(app->window);
                if (nw > 0 && nh > 0) {
                    g_win_w = nw;
                    g_win_h = nh;
                    po_android_surface_resized(nw, nh);
                }
            }
            break;
        case APP_CMD_RESUME:
            g_resumed = 1;
            po_android_lifecycle(1);
            break;
        case APP_CMD_PAUSE:
            g_resumed = 0;
            po_android_lifecycle(0);
            break;
        default:
            break;
    }
}

void android_main(struct android_app *app) {
    g_app = app;
    app->onAppCmd = handle_cmd;
    app->onInputEvent = handle_input;

    int32_t dpi = AConfiguration_getDensity(app->config);
    float density = (dpi > 0 && dpi < 2000) ? ((float)dpi / 160.0f) : 2.5f;
    if (density < 1.0f) density = 1.0f;

    po_android_init(app->activity->internalDataPath, density);

    for (;;) {
        int events = 0;
        struct android_poll_source *source = NULL;
        int timeout_ms = (g_has_window && g_resumed) ? 0 : -1;
        while (ALooper_pollOnce(timeout_ms, NULL, &events, (void **)&source) >= 0) {
            if (source != NULL) {
                source->process(app, source);
            }
            if (app->destroyRequested != 0) {
                po_android_shutdown();
                return;
            }
            timeout_ms = 0;
        }

        flush_pending_jni();

        if (g_has_window && app->window != NULL) {
            int32_t nw = ANativeWindow_getWidth(app->window);
            int32_t nh = ANativeWindow_getHeight(app->window);
            if (nw > 0 && nh > 0 && (nw != g_win_w || nh != g_win_h)) {
                g_win_w = nw;
                g_win_h = nh;
                po_android_surface_resized(nw, nh);
            }
            po_android_frame();
        }
    }
}
