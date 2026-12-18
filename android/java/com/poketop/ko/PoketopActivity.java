package com.poketop.ko;

import android.Manifest;
import android.app.NativeActivity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.OpenableColumns;
import android.view.DisplayCutout;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;

/**
 * Minimal NativeActivity subclass for Poketop.
 * All DSP, sequencer, touch input, layout, shaders, and AAudio live in raw Odin (libpoketop.so).
 * This class only forwards Android runtime permissions, SAF WAV file picker, and display insets.
 */
public class PoketopActivity extends NativeActivity {
    private static final int REQ_MIC = 1001;
    private static final int REQ_WAV = 1002;
    private int pendingWavSlot = 12;

    static {
        System.loadLibrary("poketop");
    }

    private static native void nativeOnInsets(float l, float t, float r, float b, float density);
    private static native void nativeOnMicPermission(int granted);
    private static native void nativeOnWavLoaded(int slot, byte[] data, String name);

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        applySystemUi();

        final float density = getResources().getDisplayMetrics().density;
        View decor = getWindow().getDecorView();
        decor.setOnApplyWindowInsetsListener((v, insets) -> {
            float l = 0, t = 0, r = 0, b = 0;
            if (Build.VERSION.SDK_INT >= 30) {
                Insets sys = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                l = sys.left;
                t = sys.top;
                r = sys.right;
                b = sys.bottom;
            } else {
                l = insets.getSystemWindowInsetLeft();
                t = insets.getSystemWindowInsetTop();
                r = insets.getSystemWindowInsetRight();
                b = insets.getSystemWindowInsetBottom();
                DisplayCutout cutout = insets.getDisplayCutout();
                if (cutout != null) {
                    l = Math.max(l, cutout.getSafeInsetLeft());
                    t = Math.max(t, cutout.getSafeInsetTop());
                    r = Math.max(r, cutout.getSafeInsetRight());
                    b = Math.max(b, cutout.getSafeInsetBottom());
                }
            }
            nativeOnInsets(l, t, r, b, density);
            return v.onApplyWindowInsets(insets);
        });
        decor.requestApplyInsets();
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) {
            applySystemUi();
        }
    }

    private void applySystemUi() {
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            WindowInsetsController ctrl = getWindow().getInsetsController();
            if (ctrl != null) {
                ctrl.setSystemBarsAppearance(0, WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                        | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS);
            }
        } else {
            getWindow().getDecorView().setSystemUiVisibility(
                    View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                            | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                            | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
        }
    }

    public boolean hasMicPermission() {
        return checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED;
    }

    public void requestMicPermission() {
        runOnUiThread(() -> {
            if (hasMicPermission()) {
                nativeOnMicPermission(1);
            } else {
                requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, REQ_MIC);
            }
        });
    }

    public void openWavPicker(final int slot) {
        pendingWavSlot = slot;
        runOnUiThread(() -> {
            Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
            intent.addCategory(Intent.CATEGORY_OPENABLE);
            intent.setType("audio/*");
            intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[]{"audio/wav", "audio/x-wav", "audio/wave", "audio/vnd.wave"});
            try {
                startActivityForResult(intent, REQ_WAV);
            } catch (Exception ignored) {
            }
        });
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode == REQ_MIC) {
            int ok = (grantResults.length > 0 && grantResults[0] == PackageManager.PERMISSION_GRANTED) ? 1 : 0;
            nativeOnMicPermission(ok);
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == REQ_WAV && resultCode == RESULT_OK && data != null) {
            Uri uri = data.getData();
            if (uri == null) return;
            final int slot = pendingWavSlot;
            final String name = queryShortName(uri);
            new Thread(() -> {
                try (InputStream is = getContentResolver().openInputStream(uri)) {
                    if (is == null) return;
                    ByteArrayOutputStream bos = new ByteArrayOutputStream();
                    byte[] buf = new byte[16384];
                    int n;
                    while ((n = is.read(buf)) > 0 && bos.size() < 24 * 1024 * 1024) {
                        bos.write(buf, 0, n);
                    }
                    nativeOnWavLoaded(slot, bos.toByteArray(), name);
                } catch (Exception ignored) {
                }
            }).start();
        }
    }

    private String queryShortName(Uri uri) {
        String raw = "WAV";
        try (Cursor c = getContentResolver().query(uri, new String[]{OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (c != null && c.moveToFirst()) {
                String s = c.getString(0);
                if (s != null && !s.isEmpty()) raw = s;
            }
        } catch (Exception ignored) {
        }
        int dot = raw.lastIndexOf('.');
        if (dot > 0) raw = raw.substring(0, dot);
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < raw.length() && sb.length() < 6; i++) {
            char ch = Character.toUpperCase(raw.charAt(i));
            if ((ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9')) sb.append(ch);
        }
        return sb.length() > 0 ? sb.toString() : "WAV";
    }
}
