# Poketop — PO-33 K.O! Micro Sampler Emulator

Native **PO-33 K.O!** emulator built around a single zero-allocation **Odin** DSP & sequencer engine shared across:

- **iOS & iPadOS** (plus macOS preview target) — native **Swift 6 + SwiftUI + UIKit multi-touch + AVAudioEngine**
- **Android** (phones & tablets) — **raw Odin** (`NativeActivity` + **EGL / OpenGL ES 3.0** single-draw-call SDF renderer + **AAudio** low-latency playback & mic capture), packaged directly into a signed dual-ABI APK (`arm64-v8a` + `x86_64`, 16 KB page-aligned) with no Gradle required.

## Features

- **Authentic PO-33 K.O! Sampler Core** (`engine/`)
  - `23,810 Hz` internal sample rate, **40-second** contiguous mono sample pool with automatic compaction
  - Optional **12-bit DAC quantization** & warm soft-clip bus glue
  - **16 sound slots**: Slots `1–8` Melodic (playable across `A MIN`, `CHROM`, `C MAJ`, `PENT` scales with root on Pad 5), Slots `9–16` Drum (up to **16 slices** each, mono choke per drum slot, **transient auto-slicer** + even-16 slicer)
  - **4-voice polyphony** with voice stealing and per-voice bipolar resonant **TPT State-Variable Filter** (`LP / BYP / HP`)
  - **16-step × 16-pattern sequencer** with swing, **128-step pattern chaining**, live quantized recording, per-step parameter locks, and recorded FX automation
  - **All 16 Punch-in FX**: `LOOP 16`, `LOOP 12`, `LOOP SHORT`, `LOOP TINY`, `UNISON`, `UNISON LOW`, `OCTAVE UP`, `OCTAVE DN`, `STUTTER 4`, `STUTTER 3`, `SCRATCH`, `SCRATCH HI`, `6/8 QUANT`, `RETRIGGER`, `REVERSE`, `NO EFFECT / CLEAR`
  - **All hardware button combos** (`SOUND+1-16`, `SOUND+REC`, `PAT+1-16` hold-to-chain, `PAT+REC`, `WRITE+PAT/SND+1-16` copy, `REC+1-16` mic record, `FX` tap `TON/FLT/TRM`, `FX+1-16`, `BPM` tap `80/120/140`, `BPM+1-16` master volume, `BPM+A/B` swing/BPM), plus **one-handed tap-latch** on `SOUND`, `PAT`, and `REC`
  - **Synthesized factory kit** (8 melodic + 4 drum kits: `808`, `BOOMB`, `PERC`, `CHOP`, leaving slots `13–16` and ~20s free) + 4 starter patterns
  - **WAV import** (PCM 8/16/24/32-bit int & 32-bit float), **16-bit WAV export** (iOS/iPadOS/macOS), and automatic binary session save/restore (`session.po33`)
- **Adaptive UI**
  - **Phones (portrait)**: Full tactile PO-33 K.O! PCB layout with segmented olive-sage LCD, animated beat-reactive K.O! boxer, live oscilloscope, multi-touch 5×5 micro-switch matrix, knobs A & B (drag + double-tap reset), and slide-up **Studio Deck** drawer (`DECK`)
  - **iPad, Android Tablets & Landscape**: Two-pane / stacked **Studio Workstation** pairing the PO-33 hardware unit with the live 4-tab **Studio Deck** (`SAMPLE` waveform + draggable trim handles + slice markers, `SEQ` 16-step matrix + chain strip, `FX` 4×4 performance pad board, `SLOTS` 16-slot bank)

## Build

Requires `odin`, `xcodebuild` + `xcodegen` (for Apple), and Android SDK/NDK (for Android).

```bash
# Run Odin engine unit tests
make test

# Build shared universal XCFramework + iOS/iPadOS & macOS Xcode project & apps
make ios

# Build signed Android APK (arm64-v8a + x86_64) -> build/poketop-android-debug.apk
make android

# Build everything
make all

# Install onto a connected Android device/emulator
make install-android
```

To run on a physical iPhone or iPad, open `ios/Poketop.xcodeproj` in Xcode, pick your signing team on the `Poketop` target, and hit Run.

## Project Layout

- `engine/` — Shared Odin DSP, sequencer, factory synth, WAV codec, snapshot serializer, and C ABI header (`engine/include/poketop.h`)
- `ios/` — Swift 6 + SwiftUI iOS/iPadOS (and macOS preview) app + `project.yml`
- `android/` — Raw Odin Android app (`src/ui/` portable SDF UI, `src/gles.odin` EGL/GLES3 renderer, `src/aaudio.odin` AAudio backend, `jni/android_bridge.c` `native_app_glue` glue, minimal `PoketopActivity.java` for mic permission, WAV picker & insets)
- `scripts/` — Build & offline visual preview scripts
