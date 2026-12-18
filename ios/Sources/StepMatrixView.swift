import SwiftUI

/// Full 16-step polyphonic pattern editor + pattern selector + chain strip
/// for the iPad and landscape Studio Deck.
struct StepMatrixView: View {
    let engine: PoketopEngine

    var body: some View {
        let s = engine.snap
        VStack(spacing: 8) {
            // Pattern selector 1..16 + Copy / Clear
            HStack(spacing: 4) {
                Text("PAT")
                    .font(.system(size: 9, weight: .black, design: .monospaced))
                    .foregroundStyle(POTheme.textMuted)
                    .frame(width: 26, alignment: .leading)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 3) {
                        ForEach(0..<16, id: \.self) { p in
                            let isSel = Int(s.active_pattern) == p
                            let has = engine.patternHasNotes(p)
                            Button {
                                engine.selectPattern(Int32(p))
                            } label: {
                                Text("\(p + 1)")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(isSel ? POTheme.backdrop : (has ? POTheme.textPrimary : POTheme.textMuted))
                                    .frame(width: 24, height: 22)
                                    .background(
                                        isSel ? POTheme.signalOrange : (has ? POTheme.deckCardHi : POTheme.deckCard),
                                        in: RoundedRectangle(cornerRadius: 4)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4)
                                            .stroke(has && !isSel ? POTheme.signalOrange.opacity(0.4) : POTheme.deckBorder, lineWidth: 0.7)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Button("CPY") {
                    let dst = (s.active_pattern + 1) % 16
                    engine.copyPattern(from: s.active_pattern, to: dst)
                    engine.selectPattern(dst)
                }
                .buttonStyle(DeckChipStyle())

                Button("CLR") {
                    engine.clearPattern(s.active_pattern)
                }
                .buttonStyle(DeckChipStyle(tint: POTheme.ledRed))
            }

            // Pattern chain strip
            HStack(spacing: 4) {
                Text("CHN")
                    .font(.system(size: 9, weight: .black, design: .monospaced))
                    .foregroundStyle(POTheme.textMuted)
                    .frame(width: 26, alignment: .leading)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 3) {
                        let shown = min(Int(s.chain_len), 16)
                        ForEach(0..<shown, id: \.self) { idx in
                            let p = engine.chainPattern(idx)
                            let cur = idx == Int(s.chain_pos) % max(1, Int(s.chain_len))
                            Text("P\(p + 1)")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(cur ? POTheme.backdrop : POTheme.textPrimary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(cur ? POTheme.ledAmber : POTheme.deckCardHi, in: Capsule())
                        }
                        if s.chain_len > 16 {
                            Text("+\(s.chain_len - 16)")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(POTheme.textMuted)
                        }
                    }
                }

                Button("+P\(s.active_pattern + 1)") {
                    engine.appendChain(s.active_pattern)
                }
                .buttonStyle(DeckChipStyle(tint: POTheme.ledAmber))

                Button("1×") {
                    engine.clearChain()
                }
                .buttonStyle(DeckChipStyle())
            }

            // 16-step matrix across populated slots (always includes active slot)
            let visibleSlots = (0..<16).filter { engine.slotHasAudio($0) || Int32($0) == s.active_slot }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 3) {
                    // Beat header ruler
                    HStack(spacing: 2) {
                        Color.clear.frame(width: 58, height: 12)
                        ForEach(0..<16, id: \.self) { st in
                            let isPlay = s.is_playing != 0 && Int(s.current_step) == st
                            Text(st % 4 == 0 ? "\(st / 4 + 1)" : "·")
                                .font(.system(size: 8.5, weight: .black, design: .monospaced))
                                .foregroundStyle(isPlay ? POTheme.signalOrange : (st % 4 == 0 ? POTheme.textSecondary : POTheme.textMuted))
                                .frame(maxWidth: .infinity)
                        }
                    }

                    ForEach(visibleSlots, id: \.self) { slot in
                        let isActive = Int32(slot) == s.active_slot
                        let isDrum = slot >= 8
                        let accent = isDrum ? POTheme.drumTint : POTheme.melodicTint

                        HStack(spacing: 2) {
                            Button {
                                engine.selectSlot(Int32(slot))
                            } label: {
                                HStack(spacing: 3) {
                                    Circle()
                                        .fill(isActive ? accent : accent.opacity(0.35))
                                        .frame(width: 5, height: 5)
                                    Text(String(format: "%02d %@", slot + 1, engine.slotName(slot)))
                                        .font(.system(size: 8.5, weight: isActive ? .black : .semibold, design: .monospaced))
                                        .foregroundStyle(isActive ? POTheme.textPrimary : POTheme.textSecondary)
                                        .lineLimit(1)
                                }
                                .frame(width: 58, alignment: .leading)
                            }
                            .buttonStyle(.plain)

                            ForEach(0..<16, id: \.self) { st in
                                let stVal = engine.stepState(slot: slot, step: st)
                                let isPlay = s.is_playing != 0 && Int(s.current_step) == st
                                let beatTint = (st / 4) % 2 == 0 ? POTheme.deckCard : Color(red: 0.088, green: 0.094, blue: 0.108)
                                Button {
                                    engine.toggleStep(slot: Int32(slot), step: Int32(st))
                                } label: {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(
                                                stVal > 0
                                                    ? (isPlay ? Color.white : accent.opacity(isActive ? 0.95 : 0.65))
                                                    : (isPlay ? Color.white.opacity(0.14) : beatTint)
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 3)
                                                    .stroke(isActive && stVal == 0 ? accent.opacity(0.18) : .clear, lineWidth: 0.6)
                                            )
                                        if stVal == 2 {
                                            Circle()
                                                .fill(POTheme.ledAmber)
                                                .frame(width: 3.5, height: 3.5)
                                        }
                                    }
                                    .frame(height: 19)
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Recorded Punch-in FX lane
                    HStack(spacing: 2) {
                        Text("FX")
                            .font(.system(size: 8.5, weight: .black, design: .monospaced))
                            .foregroundStyle(POTheme.ledAmber)
                            .frame(width: 58, alignment: .leading)
                        ForEach(0..<16, id: \.self) { st in
                            let fx = Int(engine.patternFX(st))
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(fx > 0 ? POTheme.ledAmber.opacity(0.85) : POTheme.deckCard.opacity(0.7))
                                .overlay(
                                    Text(fx > 0 ? "\(fx)" : "")
                                        .font(.system(size: 7.5, weight: .black, design: .monospaced))
                                        .foregroundStyle(POTheme.backdrop)
                                )
                                .frame(height: 14)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.top, 2)
                }
            }

            // Compact BPM / Swing / Master Volume control strip
            HStack(spacing: 12) {
                compactSlider(
                    title: "BPM",
                    valueText: "\(Int(s.bpm))",
                    value: Binding(get: { Double(s.bpm) }, set: { engine.setBPM(Float($0)) }),
                    range: 60...240
                )
                compactSlider(
                    title: "SWG",
                    valueText: "\(Int(s.swing * 100))%",
                    value: Binding(get: { Double(s.swing) }, set: { engine.setSwing(Float($0)) }),
                    range: 0...1
                )
                compactSlider(
                    title: "VOL",
                    valueText: "\(s.master_volume)",
                    value: Binding(get: { Double(s.master_volume) }, set: { engine.setMasterVolume(Int32($0.rounded())) }),
                    range: 1...16
                )
            }
            .padding(.top, 2)
        }
    }

    private func compactSlider(title: String, valueText: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(POTheme.textMuted)
                Spacer()
                Text(valueText)
                    .font(.system(size: 9, weight: .black, design: .monospaced))
                    .foregroundStyle(POTheme.textPrimary)
            }
            POSlider(value: value, range: range, tint: POTheme.signalOrange)
        }
    }
}

/// Sleek custom horizontal fader matching the raw Odin Android slider and TE hardware aesthetic.
struct POSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = geo.size.height
            let span = max(1e-6, range.upperBound - range.lowerBound)
            let norm = CGFloat(max(0, min(1, (value - range.lowerBound) / span)))
            let thumbR: CGFloat = 5.5
            let usable = max(1, w - thumbR * 2)
            let cx = thumbR + norm * usable

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(POTheme.deckCardHi)
                    .frame(height: 4.5)
                Capsule()
                    .fill(tint)
                    .frame(width: max(4, cx), height: 4.5)
                Circle()
                    .fill(Color.white)
                    .overlay(Circle().fill(tint).frame(width: 5.5, height: 5.5))
                    .frame(width: thumbR * 2, height: thumbR * 2)
                    .shadow(color: .black.opacity(0.55), radius: 2, y: 1)
                    .offset(x: cx - thumbR)
            }
            .frame(width: w, height: h)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let t = Double(max(0, min(1, (drag.location.x - thumbR) / usable)))
                        value = range.lowerBound + t * span
                    }
            )
        }
        .frame(height: 18)
    }
}

struct DeckChipStyle: ButtonStyle {
    var tint: Color = POTheme.textSecondary
    var filled: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 9.5, weight: .black, design: .monospaced))
            .foregroundStyle(filled ? POTheme.backdrop : tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                filled ? tint : POTheme.deckCardHi.opacity(configuration.isPressed ? 1.0 : 0.75),
                in: RoundedRectangle(cornerRadius: 5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(filled ? .clear : tint.opacity(0.42), lineWidth: 0.9)
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
    }
}
