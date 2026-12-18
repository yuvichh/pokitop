import SwiftUI

enum DeckTab: Int, CaseIterable, Identifiable {
    case sample = 0
    case seq = 1
    case fx = 2
    case slots = 3

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .sample: "SAMPLE"
        case .seq: "SEQ"
        case .fx: "FX"
        case .slots: "SLOTS"
        }
    }
}

/// Adaptive Studio Deck displayed beside the PO-33 unit on iPad / landscape / macOS,
/// or presented as a sleek drawer on iPhone portrait.
struct StudioDeckView: View {
    let engine: PoketopEngine
    @Binding var selectedTab: DeckTab
    let onImportWAV: (Int32) -> Void
    let onExportWAV: () -> Void
    let onShowGuide: () -> Void

    var body: some View {
        let s = engine.snap
        let memFrac = CGFloat(max(0, min(1, s.used_seconds / max(1, s.total_seconds))))

        VStack(spacing: 10) {
            // Header bar: tab selector + memory meter + utility buttons
            HStack(spacing: 8) {
                HStack(spacing: 3) {
                    ForEach(DeckTab.allCases) { tab in
                        let active = selectedTab == tab
                        Button {
                            Haptics.soft()
                            selectedTab = tab
                        } label: {
                            Text(tab.title)
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                .foregroundStyle(active ? POTheme.backdrop : POTheme.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(active ? POTheme.signalOrange : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(POTheme.deckCard, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(POTheme.deckBorder, lineWidth: 0.8))

                Spacer(minLength: 4)

                // Compact 40s sample memory bar
                VStack(alignment: .trailing, spacing: 2) {
                    Text(String(format: "%.1f / %.0fs", s.used_seconds, s.total_seconds))
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(memFrac > 0.88 ? POTheme.ledRed : POTheme.textSecondary)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(POTheme.deckCardHi)
                            Capsule()
                                .fill(memFrac > 0.88 ? POTheme.ledRed : POTheme.signalOrange)
                                .frame(width: max(2, g.size.width * memFrac))
                        }
                    }
                    .frame(width: 68, height: 4)
                }

                // Scale & 12-bit toggle
                Menu {
                    ForEach(0..<POTheme.scaleNames.count, id: \.self) { i in
                        Button {
                            engine.setScaleMode(Int32(i))
                        } label: {
                            if s.scale_mode == Int32(i) {
                                Label(POTheme.scaleNames[i], systemImage: "checkmark")
                            } else {
                                Text(POTheme.scaleNames[i])
                            }
                        }
                    }
                    Divider()
                    Button(s.lofi_12bit != 0 ? "Switch to Clean DAC" : "Switch to 12-Bit Lo-Fi") {
                        engine.setLofi(s.lofi_12bit == 0)
                    }
                    Divider()
                    Button("Export Active Slot WAV") { onExportWAV() }
                    Button("PO-33 Combo Guide") { onShowGuide() }
                    Button("Factory Reset Kit", role: .destructive) { engine.factoryReset() }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(POTheme.textPrimary)
                        .frame(width: 28, height: 28)
                        .background(POTheme.deckCardHi, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(POTheme.deckBorder, lineWidth: 0.8))
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
            }

            // Tab body
            Group {
                switch selectedTab {
                case .sample: sampleTab(snap: s)
                case .seq: StepMatrixView(engine: engine)
                case .fx: fxTab(snap: s)
                case .slots: slotsTab(snap: s)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(12)
        .background(POTheme.deckBg, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(POTheme.deckBorder.opacity(0.9), lineWidth: 1))
    }

    // MARK: - SAMPLE TAB

    private func sampleTab(snap: PO_Snapshot) -> some View {
        let slot = Int(snap.active_slot)
        let isDrum = slot >= 8
        let accent = isDrum ? POTheme.drumTint : POTheme.melodicTint
        let hasAudio = engine.slotHasAudio(slot)

        return VStack(spacing: 10) {
            // Active slot title & quick actions
            HStack(spacing: 6) {
                Text(String(format: "%@ %02d", isDrum ? "DRM" : "MEL", slot + 1))
                    .font(.system(size: 9.5, weight: .black, design: .monospaced))
                    .foregroundStyle(POTheme.backdrop)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(accent, in: RoundedRectangle(cornerRadius: 4))

                Text(engine.slotName(slot))
                    .font(.system(size: 13, weight: .black, design: .monospaced))
                    .foregroundStyle(POTheme.textPrimary)

                if hasAudio {
                    Text(String(format: "%.2fs", engine.slotDuration(slot)))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(POTheme.textMuted)
                    if isDrum {
                        Text("SLICE \(snap.active_pad + 1)/\(max(1, engine.slotSliceCount(slot)))")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(POTheme.ledAmber)
                    } else {
                        Text(POTheme.scaleNames[Int(snap.scale_mode)])
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(POTheme.melodicTint)
                    }
                }

                Spacer()

                Button {
                    engine.triggerPad(snap.active_pad, down: true)
                } label: {
                    Image(systemName: "play.fill")
                }
                .buttonStyle(DeckChipStyle(tint: accent))
                .disabled(!hasAudio)

                Button(snap.is_recording != 0 ? "STOP" : "REC") {
                    engine.toggleRecord(slot: snap.active_slot)
                }
                .buttonStyle(DeckChipStyle(tint: POTheme.ledRed, filled: snap.is_recording != 0))

                Button("WAV") {
                    onImportWAV(snap.active_slot)
                }
                .buttonStyle(DeckChipStyle(tint: POTheme.textPrimary))

                if hasAudio {
                    Button("CLR") {
                        engine.clearSlot(snap.active_slot)
                    }
                    .buttonStyle(DeckChipStyle(tint: POTheme.ledRed))
                }
            }

            // Interactive waveform + trim handles + slice markers
            WaveformView(engine: engine)
                .frame(minHeight: 96, maxHeight: .infinity)

            // Drum slicing controls or parameter mode quick switch
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { m in
                    let active = snap.param_mode == Int32(m)
                    Button(POTheme.paramModeNames[m]) {
                        engine.setParamMode(Int32(m))
                    }
                    .buttonStyle(DeckChipStyle(tint: POTheme.signalOrange, filled: active))
                }

                Button(snap.lofi_12bit != 0 ? "12-BIT ON" : "CLEAN") {
                    engine.setLofi(snap.lofi_12bit == 0)
                }
                .buttonStyle(DeckChipStyle(tint: snap.lofi_12bit != 0 ? POTheme.ledAmber : POTheme.textMuted))

                Spacer()

                if isDrum && hasAudio {
                    Button("AUTO-SLICE") { engine.autoSlice(slot: snap.active_slot, even: false) }
                        .buttonStyle(DeckChipStyle(tint: POTheme.drumTint))
                    Button("EVEN 16") { engine.autoSlice(slot: snap.active_slot, even: true) }
                        .buttonStyle(DeckChipStyle(tint: POTheme.textSecondary))
                }
            }

            // Direct parameter sliders mirroring Knobs A & B
            let semi = Int(((snap.slot_pitch - 0.5) * 24.0).rounded())
            let cutStr: String = {
                if snap.slot_cutoff >= 0.48 && snap.slot_cutoff <= 0.52 { return "BYP" }
                if snap.slot_cutoff < 0.48 { return "LP \(Int(snap.slot_cutoff / 0.48 * 100))" }
                return "HP \(Int((snap.slot_cutoff - 0.52) / 0.48 * 100))"
            }()

            HStack(spacing: 12) {
                paramCard(title: "PITCH", value: semi >= 0 ? "+\(semi)st" : "\(semi)st") {
                    POSlider(
                        value: Binding(
                            get: { Double(snap.slot_pitch) },
                            set: { engine.setParamMode(0); engine.knobSet(0, value: Float($0)) }
                        ),
                        range: 0...1,
                        tint: accent
                    )
                }
                paramCard(title: "LEVEL", value: "\(Int(snap.slot_volume * 100))%") {
                    POSlider(
                        value: Binding(
                            get: { Double(snap.slot_volume) },
                            set: { engine.setParamMode(0); engine.knobSet(1, value: Float($0)) }
                        ),
                        range: 0...1,
                        tint: accent
                    )
                }
                paramCard(title: "FILTER", value: cutStr) {
                    POSlider(
                        value: Binding(
                            get: { Double(snap.slot_cutoff) },
                            set: { engine.setParamMode(1); engine.knobSet(0, value: Float($0)) }
                        ),
                        range: 0...1,
                        tint: POTheme.ledAmber
                    )
                }
                paramCard(title: "RES", value: "\(Int(snap.slot_resonance * 100))%") {
                    POSlider(
                        value: Binding(
                            get: { Double(snap.slot_resonance) },
                            set: { engine.setParamMode(1); engine.knobSet(1, value: Float($0)) }
                        ),
                        range: 0...1,
                        tint: POTheme.ledAmber
                    )
                }
            }
        }
    }

    private func paramCard<C: View>(title: String, value: String, @ViewBuilder control: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(POTheme.textMuted)
                Spacer()
                Text(value)
                    .font(.system(size: 8.5, weight: .black, design: .monospaced))
                    .foregroundStyle(POTheme.textPrimary)
            }
            control()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(POTheme.deckCard, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(POTheme.deckBorder, lineWidth: 0.7))
    }

    // MARK: - PUNCH-IN FX TAB

    private func fxTab(snap: PO_Snapshot) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text("PUNCH-IN FX  •  HOLD PAD TO PERFORM")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(POTheme.textSecondary)
                Spacer()
                if snap.is_writing != 0 {
                    Text("WRITE ON: AUTOMATING")
                        .font(.system(size: 9, weight: .black, design: .monospaced))
                        .foregroundStyle(POTheme.ledRed)
                } else if snap.active_fx > 0 && snap.active_fx <= 15 {
                    Text(POTheme.fxFullNames[Int(snap.active_fx) - 1])
                        .font(.system(size: 9.5, weight: .black, design: .monospaced))
                        .foregroundStyle(POTheme.ledAmber)
                }
            }

            GeometryReader { geo in
                let gap: CGFloat = 6
                let cw = (geo.size.width - gap * 3) / 4
                let ch = (geo.size.height - gap * 3) / 4
                let regions = makeFXRegions(cw: cw, ch: ch, gap: gap)

                ZStack(alignment: .topLeading) {
                    ForEach(0..<16, id: \.self) { i in
                        fxPadCell(index: i, snap: snap, width: cw, height: ch, rect: regions[i].rect)
                    }

                    MultiTouchOverlay(regions: regions) { fxId, down in
                        if down {
                            engine.setLiveFX(fxId)
                        } else if engine.snap.live_fx == fxId {
                            engine.setLiveFX(0)
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            }
        }
    }

    private func makeFXRegions(cw: CGFloat, ch: CGFloat, gap: CGFloat) -> [TouchRegion] {
        var out: [TouchRegion] = []
        out.reserveCapacity(16)
        for i in 0..<16 {
            let col = CGFloat(i % 4)
            let row = CGFloat(i / 4)
            let rect = CGRect(x: col * (cw + gap), y: row * (ch + gap), width: cw, height: ch)
            out.append(TouchRegion(id: Int32(i + 1), rect: rect))
        }
        return out
    }

    private func fxPadCell(index: Int, snap: PO_Snapshot, width: CGFloat, height: CGFloat, rect: CGRect) -> some View {
        let fxNum = Int32(index + 1)
        let active = snap.live_fx == fxNum || snap.active_fx == fxNum
        let isClear = fxNum == 16
        let numColor: Color = active ? POTheme.backdrop.opacity(0.8) : (isClear ? POTheme.ledRed : POTheme.ledAmber)
        let fillColor: Color = active ? (isClear ? POTheme.ledRed : POTheme.ledAmber) : POTheme.deckCard
        let strokeColor: Color = active ? .clear : (isClear ? POTheme.ledRed.opacity(0.4) : POTheme.deckBorder)

        return VStack(alignment: .leading, spacing: 2) {
            Text(String(format: "%02d", fxNum))
                .font(.system(size: 9, weight: .black, design: .monospaced))
                .foregroundStyle(numColor)
            Spacer()
            Text(POTheme.fxFullNames[index])
                .font(.system(size: 10, weight: .black, design: .monospaced))
                .foregroundStyle(active ? POTheme.backdrop : POTheme.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
        }
        .padding(8)
        .frame(width: width, height: height, alignment: .leading)
        .background(fillColor, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(strokeColor, lineWidth: 1))
        .offset(x: rect.minX, y: rect.minY)
        .allowsHitTesting(false)
    }

    // MARK: - SLOTS BANK TAB

    private func slotsTab(snap: PO_Snapshot) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("MELODIC  01–08  (SCALED KEYBOARD)", color: POTheme.melodicTint)
                slotGrid(range: 0..<8, snap: snap, accent: POTheme.melodicTint)

                sectionLabel("DRUM  09–16  (16 AUTO-SLICES)", color: POTheme.drumTint)
                    .padding(.top, 4)
                slotGrid(range: 8..<16, snap: snap, accent: POTheme.drumTint)
            }
        }
    }

    private func sectionLabel(_ text: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 9, weight: .black, design: .monospaced))
                .foregroundStyle(POTheme.textSecondary)
        }
    }

    private func slotGrid(range: Range<Int>, snap: PO_Snapshot, accent: Color) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
            ForEach(range, id: \.self) { idx in
                let isSel = Int(snap.active_slot) == idx
                let has = engine.slotHasAudio(idx)
                Button {
                    engine.selectSlot(Int32(idx))
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(String(format: "%02d", idx + 1))
                                .font(.system(size: 9, weight: .black, design: .monospaced))
                                .foregroundStyle(isSel ? POTheme.backdrop.opacity(0.8) : accent)
                            Spacer()
                            if has {
                                Text(String(format: "%.1fs", engine.slotDuration(idx)))
                                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                                    .foregroundStyle(isSel ? POTheme.backdrop.opacity(0.8) : POTheme.textMuted)
                            }
                        }
                        Text(has ? engine.slotName(idx) : "EMPTY")
                            .font(.system(size: 11, weight: .black, design: .monospaced))
                            .foregroundStyle(isSel ? POTheme.backdrop : (has ? POTheme.textPrimary : POTheme.textMuted))
                            .lineLimit(1)
                        Text(has ? (idx >= 8 ? "\(engine.slotSliceCount(idx)) SLICES" : "SAMPLE") : "TAP TO LOAD")
                            .font(.system(size: 7.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(isSel ? POTheme.backdrop.opacity(0.75) : POTheme.textMuted)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(isSel ? accent : (has ? POTheme.deckCard : POTheme.deckCard.opacity(0.45)), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(isSel ? .clear : (has ? accent.opacity(0.32) : POTheme.deckBorder), lineWidth: 0.9)
                    )
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Import WAV...") { onImportWAV(Int32(idx)) }
                    Button(snap.is_recording != 0 ? "Stop Recording" : "Record Mic") { engine.toggleRecord(slot: Int32(idx)) }
                    if has {
                        Button("Clear Slot", role: .destructive) { engine.clearSlot(Int32(idx)) }
                    }
                }
            }
        }
    }
}
