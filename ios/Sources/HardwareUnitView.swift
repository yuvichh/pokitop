import SwiftUI

/// Iconic Teenage Engineering PO-33 K.O! hardware unit rendered as a faithful
/// exposed matte-black PCB with perforated break-off hanger tab, segmented LCD,
/// rotary knobs A & B, and a full multi-touch 5x5 tactile micro-switch matrix.
struct HardwareUnitView: View {
    let engine: PoketopEngine
    let showHangerTab: Bool

    var body: some View {
        let s = engine.snap
        GeometryReader { outer in
            let w = outer.size.width
            let h = outer.size.height
            let tabH: CGFloat = showHangerTab ? max(24, min(40, h * 0.068)) : 0
            let bodyH = h - tabH
            let padX = max(10, w * 0.042)

            ZStack(alignment: .top) {
                // Main matte-black exposed PCB silhouette
                VStack(spacing: 0) {
                    if showHangerTab {
                        hangerTab(width: w, height: tabH)
                    }

                    ZStack {
                        // PCB board base
                        RoundedRectangle(cornerRadius: showHangerTab ? 10 : 14)
                            .fill(
                                LinearGradient(
                                    colors: [POTheme.pcbBody, Color(red: 0.068, green: 0.071, blue: 0.078)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: showHangerTab ? 10 : 14)
                                    .stroke(POTheme.pcbEdge.opacity(0.65), lineWidth: 1.2)
                            )
                            .shadow(color: .black.opacity(0.75), radius: 18, y: 10)

                        // Subtle copper PCB trace graphics & corner solder holes
                        pcbDecorCanvas
                            .clipShape(RoundedRectangle(cornerRadius: showHangerTab ? 10 : 14))
                            .allowsHitTesting(false)

                        // Inner hardware layout
                        VStack(spacing: max(6, bodyH * 0.018)) {
                            // Top silkscreen strip: MIC capsule, brand, IN/OUT jack badges, speaker grille
                            topHardwareStrip(snap: s, width: w - padX * 2)

                            // Iconic olive-sage monochrome LCD screen
                            LCDDisplayView(engine: engine)
                                .frame(height: max(84, min(bodyH * 0.275, 196)))

                            // Mode legend strip directly below LCD
                            knobLegendStrip(snap: s)

                            // Exact PO-33 K.O! 5x5 matrix (Row 0: sound, pattern, bpm, Knob A, Knob B; Rows 1-4: 1..16 + rec/fx/play/write)
                            matrix5x5(snap: s)
                                .frame(maxHeight: .infinity)
                        }
                        .padding(.horizontal, padX)
                        .padding(.top, max(8, bodyH * 0.018))
                        .padding(.bottom, max(10, bodyH * 0.022))
                    }
                    .frame(height: bodyH)
                }
            }
            .frame(width: w, height: h)
        }
    }

    private func hangerTab(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(POTheme.pcbBody)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(POTheme.pcbEdge.opacity(0.6), lineWidth: 1)
                )
                .frame(width: width * 0.72, height: height + 6)
                .offset(y: 3)

            // Lanyard cutout slot
            Capsule()
                .fill(POTheme.backdrop)
                .overlay(Capsule().stroke(POTheme.copperGold.opacity(0.45), lineWidth: 1))
                .frame(width: width * 0.16, height: height * 0.34)
                .offset(y: -1)

            // Left/right tiny silkscreen stamps
            HStack {
                Text("PO-33")
                    .font(.system(size: 8, weight: .black, design: .monospaced))
                    .foregroundStyle(POTheme.silkDim)
                Spacer()
                Text("K.O!")
                    .font(.system(size: 8, weight: .black, design: .monospaced))
                    .foregroundStyle(POTheme.signalOrange)
            }
            .frame(width: width * 0.60)
            .offset(y: -1)

            // Perforated snap-off score dots along bottom edge
            HStack(spacing: 4) {
                ForEach(0..<18, id: \.self) { _ in
                    Circle()
                        .fill(POTheme.backdrop)
                        .frame(width: 2.2, height: 2.2)
                }
            }
            .offset(y: height * 0.45)
        }
        .frame(height: height)
        .clipped()
    }

    private var pcbDecorCanvas: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height

            // Subtle geometric copper traces
            var p = Path()
            let xs: [CGFloat] = [0.06, 0.12, 0.88, 0.94]
            for xf in xs {
                p.move(to: CGPoint(x: w * xf, y: h * 0.08))
                p.addLine(to: CGPoint(x: w * xf, y: h * 0.92))
            }
            let ys: [CGFloat] = [0.35, 0.66, 0.83]
            for yf in ys {
                p.move(to: CGPoint(x: w * 0.03, y: h * yf))
                p.addLine(to: CGPoint(x: w * 0.97, y: h * yf))
            }
            ctx.stroke(p, with: .color(POTheme.pcbTrace.opacity(0.42)), lineWidth: 0.9)

            // 4 corner gold mounting pad rings
            let inset: CGFloat = 9
            let corners = [
                CGPoint(x: inset, y: inset),
                CGPoint(x: w - inset, y: inset),
                CGPoint(x: inset, y: h - inset),
                CGPoint(x: w - inset, y: h - inset)
            ]
            for c in corners {
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(POTheme.copperGold.opacity(0.48)))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 2, y: c.y - 2, width: 4, height: 4)), with: .color(POTheme.backdrop))
            }

            // Tiny decorative SMD resistors along top-left & top-right edge
            for i in 0..<5 {
                let rx = w * 0.18 + CGFloat(i) * 14
                ctx.fill(Path(CGRect(x: rx, y: h - 7, width: 6, height: 2.5)), with: .color(POTheme.solderSilver.opacity(0.32)))
                ctx.fill(Path(CGRect(x: rx + 1.5, y: h - 7, width: 3, height: 2.5)), with: .color(Color.black.opacity(0.8)))
            }

            // Left-side 3.5mm IN jack & right-side OUT jack edge notches
            ctx.fill(Path(CGRect(x: 0, y: h * 0.16, width: 3, height: 18)), with: .color(POTheme.solderSilver.opacity(0.45)))
            ctx.fill(Path(CGRect(x: w - 3, y: h * 0.16, width: 3, height: 18)), with: .color(POTheme.solderSilver.opacity(0.45)))
        }
    }

    private func topHardwareStrip(snap: PO_Snapshot, width: CGFloat) -> some View {
        HStack(spacing: 8) {
            // Onboard condenser MIC indicator (top-left, glows red when recording!)
            HStack(spacing: 4) {
                Circle()
                    .fill(snap.is_recording != 0 ? POTheme.ledRed : Color(white: 0.22))
                    .overlay(Circle().stroke(POTheme.solderSilver.opacity(0.55), lineWidth: 1))
                    .frame(width: 10, height: 10)
                    .shadow(color: snap.is_recording != 0 ? POTheme.ledRed.opacity(0.8) : .clear, radius: 4)
                Text("MIC")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(snap.is_recording != 0 ? POTheme.ledRed : POTheme.silkDim)
            }

            Spacer()

            // Crisp silkscreen model mark
            HStack(spacing: 5) {
                Text("PO-33")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .foregroundStyle(POTheme.silkWhite)
                Text("K.O!")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .foregroundStyle(POTheme.signalOrange)
                Text("MICRO SAMPLER")
                    .font(.system(size: 7.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(POTheme.silkDim)
                    .lineLimit(1)
            }

            Spacer()

            // Tiny perforated speaker grille + OUT mark
            VStack(spacing: 1.8) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 2) {
                        ForEach(0..<4, id: \.self) { _ in
                            Circle()
                                .fill(POTheme.silkDim.opacity(0.45))
                                .frame(width: 2, height: 2)
                        }
                    }
                }
            }
        }
        .frame(height: 16)
    }

    private func knobLegendStrip(snap: PO_Snapshot) -> some View {
        let bpmHeld = engine.isHeld(Int32(PO_BTN_BPM.rawValue)) || snap.latch_mode == Int32(PO_LATCH_BPM.rawValue)
        let modeNames = ["TON", "FLT", "TRM"]
        return HStack(spacing: 6) {
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { i in
                    Text(modeNames[i])
                        .font(.system(size: 8, weight: .black, design: .monospaced))
                        .foregroundStyle(snap.param_mode == Int32(i) ? POTheme.signalOrange : POTheme.silkDim.opacity(0.6))
                }
            }
            Spacer()
            if snap.latch_mode != 0 {
                let lName: String = switch snap.latch_mode {
                case Int32(PO_LATCH_SOUND.rawValue): "SOUND LATCHED"
                case Int32(PO_LATCH_PATTERN.rawValue): "PATTERN LATCHED"
                case Int32(PO_LATCH_BPM.rawValue): "BPM LATCHED"
                case Int32(PO_LATCH_RECORD.rawValue): "REC ARMED"
                case Int32(PO_LATCH_FX.rawValue): "FX LATCHED"
                default: ""
                }
                Text(lName)
                    .font(.system(size: 7.5, weight: .black, design: .monospaced))
                    .foregroundStyle(POTheme.backdrop)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(POTheme.signalOrange, in: Capsule())
            } else {
                Text(bpmHeld ? "A:SWING  B:BPM  1-16:VOL" : "HOLD FX+1-16  •  HOLD SND/PAT")
                    .font(.system(size: 7.2, weight: .semibold, design: .monospaced))
                    .foregroundStyle(POTheme.silkDim.opacity(0.75))
                    .lineLimit(1)
            }
            Spacer()
            Text(String(format: "%.1fs", max(0, snap.total_seconds - snap.used_seconds)))
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(POTheme.silkDim)
        }
        .frame(height: 13)
    }

    private func knobLabels(snap: PO_Snapshot) -> (String, String, Bool) {
        if engine.isHeld(Int32(PO_BTN_BPM.rawValue)) || snap.latch_mode == Int32(PO_LATCH_BPM.rawValue) {
            return ("SWING", "BPM", false)
        }
        switch snap.param_mode {
        case 0: return ("PITCH", "VOL", true)
        case 1: return ("CUT", "RES", true)
        default: return ("START", "LEN", false)
        }
    }

    private func padSecondaryLabel(pad: Int, snap: PO_Snapshot) -> (String?, Color) {
        if engine.isHeld(Int32(PO_BTN_FX.rawValue)) || snap.latch_mode == Int32(PO_LATCH_FX.rawValue) {
            return (POTheme.fxShortNames[pad], POTheme.ledAmber)
        }
        if engine.isHeld(Int32(PO_BTN_SOUND.rawValue)) || snap.latch_mode == Int32(PO_LATCH_SOUND.rawValue) {
            let nm = engine.slotName(pad)
            let col = pad < 8 ? POTheme.melodicTint : POTheme.drumTint
            return (nm == "---" ? (pad < 8 ? "MEL" : "DRM") : nm, col)
        }
        if engine.isHeld(Int32(PO_BTN_PATTERN.rawValue)) || snap.latch_mode == Int32(PO_LATCH_PATTERN.rawValue) {
            return (engine.patternHasNotes(pad) ? "P\(pad + 1)*" : "P\(pad + 1)", POTheme.signalOrange)
        }
        if engine.isHeld(Int32(PO_BTN_BPM.rawValue)) || snap.latch_mode == Int32(PO_LATCH_BPM.rawValue) {
            return ("V\(pad + 1)", POTheme.melodicTint)
        }
        if engine.isHeld(Int32(PO_BTN_RECORD.rawValue)) || snap.latch_mode == Int32(PO_LATCH_RECORD.rawValue) {
            return (engine.slotHasAudio(pad) ? "OVR" : "FREE", POTheme.ledRed)
        }
        if snap.active_slot < 8 && pad == 4 {
            return ("ROOT", POTheme.melodicTint)
        }
        if snap.active_slot < 8 {
            return (nil, POTheme.melodicTint)
        }
        return (nil, POTheme.signalOrange)
    }

    private func matrix5x5(snap: PO_Snapshot) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let gap = max(5, min(11, min(w, h) * 0.024))
            let cellW = (w - gap * 4) / 5.0
            let cellH = (h - gap * 4) / 5.0

            let cellRect: (Int, Int) -> CGRect = { col, row in
                CGRect(
                    x: CGFloat(col) * (cellW + gap),
                    y: CGFloat(row) * (cellH + gap),
                    width: cellW,
                    height: cellH
                )
            }

            // Build exact multi-touch regions for all 23 tactile buttons (knobs at (3,0) and (4,0) are excluded).
            let regions: [TouchRegion] = {
                var r: [TouchRegion] = []
                r.reserveCapacity(23)
                r.append(TouchRegion(id: Int32(PO_BTN_SOUND.rawValue), rect: cellRect(0, 0)))
                r.append(TouchRegion(id: Int32(PO_BTN_PATTERN.rawValue), rect: cellRect(1, 0)))
                r.append(TouchRegion(id: Int32(PO_BTN_BPM.rawValue), rect: cellRect(2, 0)))
                r.append(TouchRegion(id: Int32(PO_BTN_RECORD.rawValue), rect: cellRect(4, 1)))
                r.append(TouchRegion(id: Int32(PO_BTN_FX.rawValue), rect: cellRect(4, 2)))
                r.append(TouchRegion(id: Int32(PO_BTN_PLAY.rawValue), rect: cellRect(4, 3)))
                r.append(TouchRegion(id: Int32(PO_BTN_WRITE.rawValue), rect: cellRect(4, 4)))
                for pad in 0..<16 {
                    let col = pad % 4
                    let row = 1 + pad / 4
                    r.append(TouchRegion(id: Int32(pad), rect: cellRect(col, row)))
                }
                return r
            }()

            let (labelA, labelB, bipolarA) = knobLabels(snap: snap)

            ZStack(alignment: .topLeading) {
                // Row 0: SOUND, PATTERN, BPM
                placeButton(id: Int32(PO_BTN_SOUND.rawValue), title: "SOUND", led: engine.btnLED(0), accent: POTheme.signalOrange, rect: cellRect(0, 0), isFunc: true)
                placeButton(id: Int32(PO_BTN_PATTERN.rawValue), title: "PAT", led: engine.btnLED(1), accent: POTheme.signalOrange, rect: cellRect(1, 0), isFunc: true)
                placeButton(id: Int32(PO_BTN_BPM.rawValue), title: "BPM", led: engine.btnLED(2), accent: POTheme.melodicTint, rect: cellRect(2, 0), isFunc: true)

                // Row 0: Knob A & Knob B (placed above the matrix visually and outside MultiTouchOverlay hit regions)
                RotaryKnobView(
                    label: "A·\(labelA)",
                    value: snap.knob_a,
                    bipolar: bipolarA,
                    active: snap.is_writing != 0,
                    onDelta: { engine.knobDelta(0, delta: $0) },
                    onReset: { engine.knobReset(0) }
                )
                .frame(width: cellW, height: cellH)
                .offset(x: cellRect(3, 0).minX, y: cellRect(3, 0).minY)

                RotaryKnobView(
                    label: "B·\(labelB)",
                    value: snap.knob_b,
                    bipolar: false,
                    active: snap.is_writing != 0,
                    onDelta: { engine.knobDelta(1, delta: $0) },
                    onReset: { engine.knobReset(1) }
                )
                .frame(width: cellW, height: cellH)
                .offset(x: cellRect(4, 0).minX, y: cellRect(4, 0).minY)

                // Subtle silkscreen divider between Melodic (1-8) and Drum (9-16) rows
                if engine.isHeld(Int32(PO_BTN_SOUND.rawValue)) || snap.latch_mode == Int32(PO_LATCH_SOUND.rawValue) {
                    Rectangle()
                        .fill(POTheme.copperGold.opacity(0.45))
                        .frame(width: cellW * 4 + gap * 3, height: 1)
                        .offset(x: 0, y: cellRect(0, 3).minY - gap * 0.5)
                }

                // Pads 1..16 (4x4 grid, cols 0..3, rows 1..4)
                ForEach(0..<16, id: \.self) { pad in
                    let col = pad % 4
                    let row = 1 + pad / 4
                    let (sub, accent) = padSecondaryLabel(pad: pad, snap: snap)
                    placeButton(
                        id: Int32(pad),
                        title: "\(pad + 1)",
                        secondary: sub,
                        led: engine.padLED(pad),
                        accent: accent,
                        rect: cellRect(col, row),
                        isFunc: false
                    )
                }

                // Column 4: RECORD, FX, PLAY, WRITE
                placeButton(id: Int32(PO_BTN_RECORD.rawValue), title: "REC", led: engine.btnLED(3), accent: POTheme.ledRed, rect: cellRect(4, 1), isFunc: true)
                placeButton(id: Int32(PO_BTN_FX.rawValue), title: "FX", led: engine.btnLED(4), accent: POTheme.ledAmber, rect: cellRect(4, 2), isFunc: true)
                placeButton(id: Int32(PO_BTN_PLAY.rawValue), title: "PLAY", led: engine.btnLED(5), accent: POTheme.signalOrange, rect: cellRect(4, 3), isFunc: true)
                placeButton(id: Int32(PO_BTN_WRITE.rawValue), title: "WRITE", led: engine.btnLED(6), accent: POTheme.ledRed, rect: cellRect(4, 4), isFunc: true)

                // Simultaneous multi-touch overlay covering only the 23 button rects (not knobs!)
                MultiTouchOverlay(regions: regions) { id, down in
                    engine.setButton(id, down: down)
                }
                .frame(width: w, height: h)
            }
        }
    }

    private func placeButton(
        id: Int32,
        title: String,
        secondary: String? = nil,
        led: UInt8,
        accent: Color,
        rect: CGRect,
        isFunc: Bool
    ) -> some View {
        TactileButtonView(
            primary: title,
            secondary: secondary,
            led: led,
            pressed: engine.isHeld(id),
            isFunction: isFunc,
            accentColor: accent
        )
        .frame(width: rect.width, height: rect.height)
        .offset(x: rect.minX, y: rect.minY)
    }
}
