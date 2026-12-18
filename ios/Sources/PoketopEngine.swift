import AVFoundation
import Foundation
import Observation

/// Thread-safe holder for the opaque Odin engine pointer and a scratch stereo buffer
/// used on real-time audio callbacks (zero allocations on the audio thread).
final class EngineHandle: @unchecked Sendable {
    let ptr: OpaquePointer
    private let scratchCapacity = 8192 * 2
    let scratch: UnsafeMutablePointer<Float>
    init(ptr: OpaquePointer) {
        self.ptr = ptr
        self.scratch = UnsafeMutablePointer<Float>.allocate(capacity: scratchCapacity)
    }
    deinit {
        scratch.deallocate()
        poketop_destroy(ptr)
    }
    func renderDeinterleaved(frameCount: Int, sampleRate: Int32, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>?) {
        var remaining = frameCount
        var offset = 0
        let maxFrames = scratchCapacity / 2
        while remaining > 0 {
            let chunk = min(remaining, maxFrames)
            poketop_render(ptr, scratch, Int32(chunk), sampleRate)
            if let r = right {
                for i in 0..<chunk {
                    left[offset + i] = scratch[i * 2]
                    r[offset + i] = scratch[i * 2 + 1]
                }
            } else {
                for i in 0..<chunk {
                    left[offset + i] = 0.5 * (scratch[i * 2] + scratch[i * 2 + 1])
                }
            }
            offset += chunk
            remaining -= chunk
        }
    }
}

private final class TimerBox: @unchecked Sendable {
    var timer: Timer?
    deinit { timer?.invalidate() }
}

@MainActor
@Observable
final class PoketopEngine {
    private let handle: EngineHandle
    private let audioEnabled: Bool
    private let audioEngine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var audioStarted = false
    private var micTapInstalled = false
    private let timerBox = TimerBox()
    private var lastSampleVersion: UInt32 = .max
    private var lastWaveformSlot: Int32 = -1
    private var lastSaveTime: Date = .distantPast
    private var pendingAutoSave = false

    // Published snapshot state
    var snap = PO_Snapshot()
    var waveformMins = [Float](repeating: 0, count: 160)
    var waveformMaxs = [Float](repeating: 0, count: 160)
    var micPermissionDenied = false
    var statusBanner: String?

    init(startAudio: Bool = true) {
        guard let p = poketop_create() else {
            fatalError("Failed to allocate PoketopEngine")
        }
        self.handle = EngineHandle(ptr: p)
        self.audioEnabled = startAudio
        restoreAutosave()
        refreshSnapshot()
        Haptics.prepare()
        if startAudio {
            setupAudio()
            startPolling()
        }
    }

    deinit {
        timerBox.timer?.invalidate()
        audioEngine.stop()
    }

    private static var autosaveURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = dir.appendingPathComponent("Poketop", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("session.po33")
    }

    private func setupAudio() {
        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playAndRecord,
                mode: .measurement,
                options: [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers]
            )
            try session.setPreferredIOBufferDuration(0.005)
            try session.setPreferredSampleRate(48000)
            try session.setActive(true)
        } catch {
            // Fallback to playback-only if microphone hardware is unavailable.
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                try session.setActive(true)
            } catch {
                return
            }
        }
        #endif

        let mainMixer = audioEngine.mainMixerNode
        let outFormat = audioEngine.outputNode.outputFormat(forBus: 0)
        let sampleRate = outFormat.sampleRate > 8000 ? outFormat.sampleRate : 48000.0
        guard let renderFormat = AVAudioFormat(
            standardFormatWithSampleRate: sampleRate,
            channels: 2
        ) else { return }

        let engHandle = self.handle
        let srInt = Int32(sampleRate)
        let node = AVAudioSourceNode(format: renderFormat) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let frames = Int(frameCount)
            if abl.count >= 2,
               let lData = abl[0].mData?.assumingMemoryBound(to: Float.self),
               let rData = abl[1].mData?.assumingMemoryBound(to: Float.self) {
                engHandle.renderDeinterleaved(frameCount: frames, sampleRate: srInt, left: lData, right: rData)
            } else if let mData = abl.first?.mData?.assumingMemoryBound(to: Float.self) {
                engHandle.renderDeinterleaved(frameCount: frames, sampleRate: srInt, left: mData, right: nil)
            }
            return noErr
        }
        self.sourceNode = node
        audioEngine.attach(node)
        audioEngine.connect(node, to: mainMixer, format: renderFormat)
        mainMixer.outputVolume = 1.0

        do {
            audioEngine.prepare()
            try audioEngine.start()
            audioStarted = true
        } catch {
            audioStarted = false
        }
    }

    func ensureAudioRunning() {
        guard audioEnabled else { return }
        if !audioStarted {
            setupAudio()
        } else if !audioEngine.isRunning {
            try? audioEngine.start()
        }
    }

    private func startPolling() {
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickUI()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timerBox.timer = timer
    }

    private func tickUI() {
        refreshSnapshot()
        if snap.want_mic != 0 && !micTapInstalled {
            requestAndStartMic()
        } else if snap.want_mic == 0 && micTapInstalled {
            stopMicTap()
        }
        if pendingAutoSave && Date().timeIntervalSince(lastSaveTime) > 1.5 {
            pendingAutoSave = false
            saveAutosave()
        }
    }

    func renderOffline(frames: Int32, sampleRate: Int32 = 48000) {
        var buf = [Float](repeating: 0, count: Int(frames) * 2)
        let ptr = handle.ptr
        buf.withUnsafeMutableBufferPointer { raw in
            poketop_render(ptr, raw.baseAddress, frames, sampleRate)
        }
        refreshSnapshot()
    }

    func refreshSnapshot() {
        var next = PO_Snapshot()
        poketop_snapshot(handle.ptr, &next)
        snap = next
        if next.sample_version != lastSampleVersion || next.active_slot != lastWaveformSlot {
            lastSampleVersion = next.sample_version
            lastWaveformSlot = next.active_slot
            reloadWaveform(slot: next.active_slot)
        }
    }

    private func reloadWaveform(slot: Int32) {
        var mins = [Float](repeating: 0, count: 160)
        var maxs = [Float](repeating: 0, count: 160)
        let count = Int32(mins.count)
        let ptr = handle.ptr
        mins.withUnsafeMutableBufferPointer { minBuf in
            maxs.withUnsafeMutableBufferPointer { maxBuf in
                _ = poketop_get_slot_waveform(ptr, slot, minBuf.baseAddress, maxBuf.baseAddress, count)
            }
        }
        waveformMins = mins
        waveformMaxs = maxs
    }

    private func requestAndStartMic() {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            installMicTap()
        case .denied:
            micPermissionDenied = true
            if snap.is_recording != 0 {
                poketop_toggle_record(handle.ptr, snap.active_slot)
            }
        case .undetermined:
            Task { @MainActor [weak self] in
                let granted = await AVAudioApplication.requestRecordPermission()
                guard let self else { return }
                if granted {
                    self.micPermissionDenied = false
                    self.installMicTap()
                } else {
                    self.micPermissionDenied = true
                    if self.snap.is_recording != 0 {
                        poketop_toggle_record(self.handle.ptr, self.snap.active_slot)
                    }
                }
            }
        @unknown default:
            break
        }
    }

    private func installMicTap() {
        guard !micTapInstalled else { return }
        ensureAudioRunning()
        let input = audioEngine.inputNode
        let fmt = input.outputFormat(forBus: 0)
        guard fmt.channelCount > 0, fmt.sampleRate > 0 else { return }
        let sr = Int32(fmt.sampleRate)
        let engHandle = self.handle
        input.installTap(onBus: 0, bufferSize: 512, format: fmt) { buffer, _ in
            guard let ch = buffer.floatChannelData else { return }
            let n = Int32(buffer.frameLength)
            if n > 0 {
                poketop_push_mic(engHandle.ptr, ch[0], n, sr)
            }
        }
        micTapInstalled = true
    }

    private func stopMicTap() {
        guard micTapInstalled else { return }
        audioEngine.inputNode.removeTap(onBus: 0)
        micTapInstalled = false
    }

    private func markDirty() {
        pendingAutoSave = true
    }

    // MARK: - Hardware actions

    func setButton(_ button: Int32, down: Bool) {
        ensureAudioRunning()
        if down {
            if button < 16 { Haptics.tapPad() } else { Haptics.tapFunction() }
        }
        poketop_button(handle.ptr, button, down ? 1 : 0)
        refreshSnapshot()
        markDirty()
    }

    func knobDelta(_ knob: Int32, delta: Float) {
        poketop_knob_delta(handle.ptr, knob, delta)
        refreshSnapshot()
        markDirty()
    }

    func knobSet(_ knob: Int32, value: Float) {
        poketop_knob_set(handle.ptr, knob, value)
        refreshSnapshot()
        markDirty()
    }

    func knobReset(_ knob: Int32) {
        Haptics.knobDetent()
        poketop_knob_reset(handle.ptr, knob)
        refreshSnapshot()
        markDirty()
    }

    // MARK: - Direct Studio Deck controls

    func setParamMode(_ mode: Int32) {
        Haptics.soft()
        poketop_set_param_mode(handle.ptr, mode)
        refreshSnapshot()
    }

    func setScaleMode(_ mode: Int32) {
        Haptics.soft()
        poketop_set_scale_mode(handle.ptr, mode)
        refreshSnapshot()
        markDirty()
    }

    func setLofi(_ enabled: Bool) {
        Haptics.soft()
        poketop_set_lofi(handle.ptr, enabled ? 1 : 0)
        refreshSnapshot()
        markDirty()
    }

    func setBPM(_ bpm: Float) {
        poketop_set_bpm(handle.ptr, bpm)
        refreshSnapshot()
        markDirty()
    }

    func setSwing(_ swing: Float) {
        poketop_set_swing(handle.ptr, swing)
        refreshSnapshot()
        markDirty()
    }

    func setMasterVolume(_ vol: Int32) {
        poketop_set_master_volume(handle.ptr, vol)
        refreshSnapshot()
        markDirty()
    }

    func selectSlot(_ slot: Int32) {
        Haptics.soft()
        poketop_select_slot(handle.ptr, slot)
        refreshSnapshot()
    }

    func selectPattern(_ pat: Int32) {
        Haptics.soft()
        poketop_select_pattern(handle.ptr, pat)
        refreshSnapshot()
    }

    func toggleStep(slot: Int32, step: Int32, pad: Int32 = -1) {
        ensureAudioRunning()
        Haptics.soft()
        poketop_toggle_step(handle.ptr, slot, step, pad)
        refreshSnapshot()
        markDirty()
    }

    func clearPattern(_ pat: Int32) {
        Haptics.tapFunction()
        poketop_clear_pattern(handle.ptr, pat)
        refreshSnapshot()
        markDirty()
    }

    func copyPattern(from src: Int32, to dst: Int32) {
        Haptics.tapFunction()
        poketop_copy_pattern(handle.ptr, src, dst)
        refreshSnapshot()
        markDirty()
    }

    func clearChain() {
        Haptics.soft()
        poketop_clear_chain(handle.ptr)
        refreshSnapshot()
        markDirty()
    }

    func appendChain(_ pat: Int32) {
        Haptics.soft()
        poketop_append_chain(handle.ptr, pat)
        refreshSnapshot()
        markDirty()
    }

    func setTrim(start: Float, length: Float) {
        poketop_set_trim(handle.ptr, start, length)
        refreshSnapshot()
        markDirty()
    }

    func autoSlice(slot: Int32, even: Bool) {
        Haptics.tapFunction()
        poketop_auto_slice(handle.ptr, slot, even ? 1 : 0)
        refreshSnapshot()
        markDirty()
    }

    func clearSlot(_ slot: Int32) {
        Haptics.tapFunction()
        poketop_clear_slot(handle.ptr, slot)
        refreshSnapshot()
        markDirty()
    }

    func toggleRecord(slot: Int32) {
        ensureAudioRunning()
        Haptics.tapFunction()
        poketop_toggle_record(handle.ptr, slot)
        refreshSnapshot()
        if snap.want_mic != 0 {
            requestAndStartMic()
        }
        markDirty()
    }

    func setLiveFX(_ fx: Int32) {
        if fx != 0 { Haptics.tapPad() }
        poketop_set_live_fx(handle.ptr, fx)
        refreshSnapshot()
    }

    func triggerPad(_ pad: Int32, down: Bool) {
        ensureAudioRunning()
        if down { Haptics.tapPad() }
        poketop_trigger_pad(handle.ptr, pad, down ? 1 : 0)
        refreshSnapshot()
    }

    func clearLatch() {
        poketop_clear_latch(handle.ptr)
        refreshSnapshot()
    }

    func factoryReset() {
        Haptics.tapFunction()
        poketop_factory_reset(handle.ptr)
        refreshSnapshot()
        saveAutosave()
        showBanner("Factory PO-33 kit restored")
    }

    // MARK: - WAV import / export & autosave

    func importWAV(from url: URL, into slot: Int32? = nil) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            showBanner("Could not read audio file")
            return
        }
        let target = slot ?? snap.active_slot
        let base = url.deletingPathExtension().lastPathComponent
            .uppercased()
            .filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let shortName = String(base.prefix(6))
        let ptr = handle.ptr
        let ok: Int32 = data.withUnsafeBytes { raw in
            guard let baseAddr = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return shortName.withCString { cstr in
                poketop_load_wav(ptr, target, baseAddr, Int32(data.count), cstr)
            }
        }
        refreshSnapshot()
        if ok != 0 {
            saveAutosave()
            showBanner("Loaded \(shortName.isEmpty ? "WAV" : shortName) -> slot \(target + 1)")
        } else {
            showBanner("Unsupported WAV or memory full")
        }
    }

    func exportActiveSlotWAV() -> Data? {
        let slot = snap.active_slot
        let need = poketop_export_wav(handle.ptr, slot, nil, 0)
        guard need > 0 else { return nil }
        var data = Data(count: Int(need))
        let ptr = handle.ptr
        let written: Int32 = data.withUnsafeMutableBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return poketop_export_wav(ptr, slot, base, need)
        }
        return written == need ? data : nil
    }

    func saveAutosave() {
        let need = poketop_serialize(handle.ptr, nil, 0)
        guard need > 0 else { return }
        var data = Data(count: Int(need))
        let ptr = handle.ptr
        let written: Int32 = data.withUnsafeMutableBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return poketop_serialize(ptr, base, need)
        }
        if written == need {
            try? data.write(to: Self.autosaveURL, options: .atomic)
            lastSaveTime = Date()
        }
    }

    private func restoreAutosave() {
        guard let data = try? Data(contentsOf: Self.autosaveURL), !data.isEmpty else { return }
        let ptr = handle.ptr
        _ = data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return Int32(0) }
            return poketop_deserialize(ptr, base, Int32(data.count))
        }
    }

    func showBanner(_ text: String) {
        statusBanner = text
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            if self?.statusBanner == text {
                self?.statusBanner = nil
            }
        }
    }

    // MARK: - Snapshot tuple readers

    func isHeld(_ btn: Int32) -> Bool {
        (snap.held_buttons & (1 << UInt32(btn))) != 0
    }

    var lcdText: String {
        withUnsafeBytes(of: snap.lcd_text) { raw in
            let bytes = raw.prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
    }

    var lcdSub: String {
        withUnsafeBytes(of: snap.lcd_sub) { raw in
            let bytes = raw.prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
    }

    func slotName(_ idx: Int) -> String {
        guard idx >= 0 && idx < 16 else { return "---" }
        return withUnsafeBytes(of: snap.slot_names) { raw in
            let slice = raw[(idx * 8)..<(idx * 8 + 8)].prefix { $0 != 0 }
            return String(decoding: slice, as: UTF8.self)
        }
    }

    func padLED(_ idx: Int) -> UInt8 {
        withUnsafeBytes(of: snap.pad_leds) { $0[idx] }
    }

    func btnLED(_ idx: Int) -> UInt8 {
        withUnsafeBytes(of: snap.btn_leds) { $0[idx] }
    }

    func slotHasAudio(_ idx: Int) -> Bool {
        withUnsafeBytes(of: snap.slot_has_audio) { $0[idx] != 0 }
    }

    func slotSliceCount(_ idx: Int) -> Int {
        withUnsafeBytes(of: snap.slot_slice_count) { Int($0[idx]) }
    }

    func slotDuration(_ idx: Int) -> Float {
        withUnsafeBytes(of: snap.slot_durations) { raw in
            raw.load(fromByteOffset: idx * 4, as: Float.self)
        }
    }

    func patternHasNotes(_ idx: Int) -> Bool {
        withUnsafeBytes(of: snap.pattern_has_notes) { $0[idx] != 0 }
    }

    func patternFX(_ step: Int) -> UInt8 {
        withUnsafeBytes(of: snap.pattern_fx) { $0[step] }
    }

    func stepState(slot: Int, step: Int) -> UInt8 {
        withUnsafeBytes(of: snap.step_grid) { $0[slot * 16 + step] }
    }

    func sliceStart(_ idx: Int) -> Float {
        withUnsafeBytes(of: snap.slice_starts) { $0.load(fromByteOffset: idx * 4, as: Float.self) }
    }

    func sliceEnd(_ idx: Int) -> Float {
        withUnsafeBytes(of: snap.slice_ends) { $0.load(fromByteOffset: idx * 4, as: Float.self) }
    }

    func chainPattern(_ idx: Int) -> Int {
        withUnsafeBytes(of: snap.chain_patterns) { Int($0[idx]) }
    }

    func scopeSample(_ idx: Int) -> Float {
        withUnsafeBytes(of: snap.scope) { $0.load(fromByteOffset: idx * 4, as: Float.self) }
    }
}
