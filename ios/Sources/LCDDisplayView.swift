import SwiftUI

/// Authentic PO-33 K.O! reflective monochrome olive-sage segmented LCD.
struct LCDDisplayView: View {
    let engine: PoketopEngine

    var body: some View {
        let s = engine.snap
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack {
                // Recessed metallic/black LCD bezel
                RoundedRectangle(cornerRadius: 6)
                    .fill(POTheme.lcdBezel)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    )

                // Reflective olive-sage LCD glass
                RoundedRectangle(cornerRadius: 4)
                    .fill(
                        LinearGradient(
                            colors: [POTheme.lcdBgTop, POTheme.lcdBgBot],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .padding(3.5)
                    .overlay(
                        // Subtle inner shadow from top bezel
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Color.black.opacity(0.32), lineWidth: 2.5)
                            .blur(radius: 1.5)
                            .padding(3.5)
                            .clipShape(RoundedRectangle(cornerRadius: 4).inset(by: 3.5))
                    )

                // Crisp segmented LCD Canvas
                Canvas { ctx, size in
                    drawLCD(ctx: &ctx, size: size, snap: s)
                }
                .padding(7)

                // Very subtle diagonal glass sheen
                LinearGradient(
                    colors: [Color.white.opacity(0.09), .clear, Color.white.opacity(0.03)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .padding(3.5)
                .allowsHitTesting(false)
            }
            .frame(width: w, height: h)
        }
    }

    private func drawLCD(ctx: inout GraphicsContext, size: CGSize, snap: PO_Snapshot) {
        let w = size.width
        let h = size.height
        let ink = POTheme.lcdInk
        let ghost = POTheme.lcdGhost

        // --- TOP STATUS ROW ---
        let badgeY: CGFloat = 2
        let badges: [(String, Bool)] = [
            ("TON", snap.param_mode == 0),
            ("FLT", snap.param_mode == 1),
            ("TRM", snap.param_mode == 2),
            ("12B", snap.lofi_12bit != 0),
            ("FX", snap.active_fx != 0),
            ("WRT", snap.is_writing != 0),
            ("REC", snap.is_recording != 0),
            ("PLY", snap.is_playing != 0)
        ]
        let fontSz = max(7.0, min(10.5, h * 0.088))
        let pillW = w / CGFloat(badges.count)
        for (i, item) in badges.enumerated() {
            let rx = CGFloat(i) * pillW + 1
            let rect = CGRect(x: rx, y: badgeY, width: pillW - 2, height: fontSz + 4)
            if item.1 {
                ctx.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(ink))
                let txt = Text(item.0).font(.system(size: fontSz * 0.86, weight: .black, design: .monospaced)).foregroundStyle(POTheme.lcdBgTop)
                ctx.draw(txt, at: CGPoint(x: rect.midX, y: rect.midY))
            } else {
                ctx.stroke(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(ghost), lineWidth: 0.6)
                let txt = Text(item.0).font(.system(size: fontSz * 0.86, weight: .bold, design: .monospaced)).foregroundStyle(ghost.opacity(2.0))
                ctx.draw(txt, at: CGPoint(x: rect.midX, y: rect.midY))
            }
        }

        // Hairline rule under top status row
        let midTop = badgeY + fontSz + 9
        let midBot = h - max(18, h * 0.19)
        let midH = max(20, midBot - midTop)

        var rule = Path()
        rule.move(to: CGPoint(x: 0, y: midTop - 3))
        rule.addLine(to: CGPoint(x: w, y: midTop - 3))
        ctx.stroke(rule, with: .color(ink.opacity(0.22)), lineWidth: 0.8)

        // --- LEFT ARENA: Iconic PO-33 K.O! Boxer Graphic + Boxing Ring ---
        let arenaW = w * 0.50
        let arena = CGRect(x: 0, y: midTop, width: arenaW, height: midH)
        drawKOBoxer(ctx: &ctx, rect: arena, snap: snap)

        // --- RIGHT PANEL: 4-Digit 7-Segment Display + Mini Oscilloscope ---
        let rightX = arenaW + 6
        let rightW = w - rightX
        let segH = midH * 0.58
        let segRect = CGRect(x: rightX, y: midTop + 2, width: rightW, height: segH)
        drawSevenSegString(ctx: &ctx, text: engine.lcdText, rect: segRect)

        // Mini live oscilloscope / mic VU strip under 7-seg
        let scopeRect = CGRect(x: rightX, y: midTop + segH + 5, width: rightW, height: max(10, midH - segH - 7))
        ctx.stroke(Path(roundedRect: scopeRect, cornerRadius: 2), with: .color(ink.opacity(0.25)), lineWidth: 0.8)
        let count = Int(PO_SCOPE_LEN)
        var wave = Path()
        let cy = scopeRect.midY
        let amp = scopeRect.height * 0.44
        for i in 0..<count {
            let x = scopeRect.minX + 2 + (scopeRect.width - 4) * CGFloat(i) / CGFloat(count - 1)
            let v = CGFloat(max(-1, min(1, engine.scopeSample(i))))
            let y = cy - v * amp * 1.4
            if i == 0 { wave.move(to: CGPoint(x: x, y: y)) }
            else { wave.addLine(to: CGPoint(x: x, y: y)) }
        }
        ctx.stroke(wave, with: .color(ink.opacity(snap.output_level > 0.01 ? 0.92 : 0.35)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))

        // --- BOTTOM STRIP: Subtitle + 4-Voice Dots + 16-Seg VU / Memory Bar ---
        let botY = midBot + 2
        let subSz = max(7.5, min(11, h * 0.095))
        let subTxt = Text(engine.lcdSub)
            .font(.system(size: subSz, weight: .black, design: .monospaced))
            .foregroundStyle(ink)
        ctx.draw(subTxt, at: CGPoint(x: 2, y: botY + subSz * 0.52), anchor: .leading)

        // 4-voice polyphony diamond/pip indicators (authentic 4-voice PO-33!)
        let pipSz = max(4.0, subSz * 0.46)
        let voicesStartX = w - CGFloat(4) * (pipSz + 3) - 2
        for i in 0..<4 {
            let pr = CGRect(x: voicesStartX + CGFloat(i) * (pipSz + 3), y: botY + (subSz - pipSz) * 0.5, width: pipSz, height: pipSz)
            ctx.fill(Path(pr), with: .color(i < Int(snap.active_voices) ? ink : ghost))
        }

        // Segmented 16-step / output level bar at very bottom
        let barY = botY + subSz + 4
        let barH = max(3.5, h - barY - 1)
        let segs = 16
        let gap: CGFloat = 1.8
        let sw = (w - gap * CGFloat(segs - 1)) / CGFloat(segs)
        let levelSegs = Int((snap.is_recording != 0 ? snap.mic_level : snap.output_level) * 18.0)
        for i in 0..<segs {
            let r = CGRect(x: CGFloat(i) * (sw + gap), y: barY, width: sw, height: barH)
            let isStep = snap.is_playing != 0 && Int(snap.current_step) == i
            let isLvl = i < levelSegs
            if isStep || isLvl {
                ctx.fill(Path(r), with: .color(ink))
            } else if i % 4 == 0 {
                ctx.fill(Path(r), with: .color(ink.opacity(0.24)))
            } else {
                ctx.fill(Path(r), with: .color(ghost))
            }
        }
    }

    private func drawKOBoxer(ctx: inout GraphicsContext, rect: CGRect, snap: PO_Snapshot) {
        let ink = POTheme.lcdInk
        let ghost = POTheme.lcdGhost
        let cx = rect.midX - rect.width * 0.12
        let cy = rect.midY + rect.height * 0.08
        let u = min(rect.width, rect.height) * 0.039

        // Ring ropes behind boxer
        for rIdx in 0..<3 {
            let ry = rect.minY + rect.height * (0.38 + CGFloat(rIdx) * 0.22)
            var rope = Path()
            rope.move(to: CGPoint(x: rect.minX + 2, y: ry))
            rope.addLine(to: CGPoint(x: rect.maxX - 2, y: ry))
            ctx.stroke(rope, with: .color(ink.opacity(0.14)), lineWidth: 0.8)
        }
        // Corner post
        ctx.fill(Path(CGRect(x: rect.minX + 2, y: rect.minY + rect.height * 0.24, width: u * 1.1, height: rect.height * 0.68)), with: .color(ink.opacity(0.32)))

        // Reactive punch pose driven by kick energy & beat phase!
        let punching = snap.kick_energy > 0.36 || snap.beat_pulse > 0.68
        let alt = Int(snap.anim_phase * 2.0) % 2 == 0
        let bob = snap.is_playing != 0 ? CGFloat(sin(Double(snap.anim_phase) * .pi * 2.0)) * u * 1.1 : CGFloat(0)
        let lean: CGFloat = punching ? u * 2.2 : 0
        let bx = cx + lean
        let by = cy + bob

        // Head
        let headR = u * 2.3
        let headRect = CGRect(x: bx - headR, y: by - u * 7.8, width: headR * 2, height: headR * 2)
        ctx.fill(Path(ellipseIn: headRect), with: .color(ink))
        // Headband highlight
        ctx.fill(Path(CGRect(x: bx - headR, y: by - u * 6.5, width: headR * 2, height: u * 0.7)), with: .color(POTheme.lcdBgTop))

        // Torso (trapezoid)
        var torso = Path()
        torso.move(to: CGPoint(x: bx - u * 2.8, y: by - u * 2.8))
        torso.addLine(to: CGPoint(x: bx + u * 2.8, y: by - u * 2.8))
        torso.addLine(to: CGPoint(x: bx + u * 1.9, y: by + u * 2.4))
        torso.addLine(to: CGPoint(x: bx - u * 1.9, y: by + u * 2.4))
        torso.closeSubpath()
        ctx.fill(torso, with: .color(ink))

        // Shorts
        let shorts = CGRect(x: bx - u * 2.4, y: by + u * 2.2, width: u * 4.8, height: u * 2.1)
        ctx.fill(Path(shorts), with: .color(ink))
        ctx.fill(Path(CGRect(x: bx - u * 2.4, y: by + u * 2.2, width: u * 4.8, height: u * 0.55)), with: .color(POTheme.lcdBgTop))

        // Legs (boxing stance)
        var legs = Path()
        legs.move(to: CGPoint(x: bx - u * 1.4, y: by + u * 4.2))
        legs.addLine(to: CGPoint(x: bx - u * 3.4, y: by + u * 8.2))
        legs.move(to: CGPoint(x: bx + u * 1.4, y: by + u * 4.2))
        legs.addLine(to: CGPoint(x: bx + u * 3.8 + (punching ? u : 0), y: by + u * 8.2))
        ctx.stroke(legs, with: .color(ink), style: StrokeStyle(lineWidth: u * 1.35, lineCap: .round))

        // Back guard arm + glove
        var guardArm = Path()
        guardArm.move(to: CGPoint(x: bx - u * 2.4, y: by - u * 2.0))
        guardArm.addLine(to: CGPoint(x: bx - u * 4.6, y: by - u * 0.2))
        guardArm.addLine(to: CGPoint(x: bx - u * 2.0, y: by - u * 3.6))
        ctx.stroke(guardArm, with: .color(ink), style: StrokeStyle(lineWidth: u * 1.15, lineCap: .round, lineJoin: .round))

        // Front punching arm + oversized boxing glove (extended vs tucked)
        let extX = punching ? bx + u * (alt ? 9.8 : 8.6) : bx + u * 4.8
        let extY = punching ? by - u * (alt ? 3.8 : 1.4) : by - u * 2.8
        var punchArm = Path()
        punchArm.move(to: CGPoint(x: bx + u * 2.2, y: by - u * 2.0))
        punchArm.addLine(to: CGPoint(x: extX, y: extY))
        ctx.stroke(punchArm, with: .color(ink), style: StrokeStyle(lineWidth: u * 1.25, lineCap: .round))

        let gloveR = u * 1.95
        ctx.fill(Path(ellipseIn: CGRect(x: extX - gloveR, y: extY - gloveR, width: gloveR * 2.2, height: gloveR * 1.85)), with: .color(ink))
        ctx.fill(Path(ellipseIn: CGRect(x: bx - u * 2.8 - gloveR * 0.6, y: by - u * 4.2 - gloveR * 0.6, width: gloveR * 1.5, height: gloveR * 1.4)), with: .color(ink))

        // Ghost/active K.O! starburst impact & "K.O!" badge when hitting hard or FX active
        let fxHit = snap.active_fx != 0
        let burstColor = (punching || fxHit) ? ink : ghost
        let burstX = bx + u * 12.2
        let burstY = by - u * 3.6
        for k in 0..<6 {
            let ang = Double(k) * .pi / 3.0 + (fxHit ? 0.3 : 0)
            var ray = Path()
            ray.move(to: CGPoint(x: burstX + CGFloat(cos(ang)) * u * 1.2, y: burstY + CGFloat(sin(ang)) * u * 1.2))
            ray.addLine(to: CGPoint(x: burstX + CGFloat(cos(ang)) * u * (fxHit ? 3.2 : 2.5), y: burstY + CGFloat(sin(ang)) * u * (fxHit ? 3.2 : 2.5)))
            ctx.stroke(ray, with: .color(burstColor), style: StrokeStyle(lineWidth: u * 0.65, lineCap: .round))
        }

        // Tiny segmented "K.O!" stamp in upper-right of arena
        let koTxt = Text(snap.is_recording != 0 ? "MIC" : (fxHit ? "FX!" : "K.O!"))
            .font(.system(size: max(8, u * 3.3), weight: .black, design: .monospaced))
            .foregroundStyle((punching || fxHit || snap.is_recording != 0) ? ink : ghost.opacity(2.2))
        ctx.draw(koTxt, at: CGPoint(x: rect.maxX - 4, y: rect.minY + u * 2.4), anchor: .trailing)

        // Slot type & pattern corner indicator
        let modeLabel = snap.active_slot < 8 ? "MEL" : "DRM"
        let mlTxt = Text(modeLabel)
            .font(.system(size: max(7, u * 2.5), weight: .bold, design: .monospaced))
            .foregroundStyle(ink.opacity(0.68))
        ctx.draw(mlTxt, at: CGPoint(x: rect.minX + u * 2.2, y: rect.minY + u * 1.8), anchor: .leading)
    }

    // 7-segment bitmask: bit0=a(top), 1=b(tr), 2=c(br), 3=d(bot), 4=e(bl), 5=f(tl), 6=g(mid)
    private func segMask(for ch: Character) -> UInt8 {
        switch ch {
        case "0", "O": return 0b0111111
        case "1", "I": return 0b0000110
        case "2":      return 0b1011011
        case "3":      return 0b1001111
        case "4":      return 0b1100110
        case "5", "S": return 0b1101101
        case "6":      return 0b1111101
        case "7":      return 0b0000111
        case "8":      return 0b1111111
        case "9":      return 0b1101111
        case "-":      return 0b1000000
        case "A":      return 0b1110111
        case "B":      return 0b1111100
        case "C":      return 0b0111001
        case "D":      return 0b1011110
        case "E":      return 0b1111001
        case "F":      return 0b1110001
        case "H":      return 0b1110110
        case "L":      return 0b0111000
        case "M", "N": return 0b0110111
        case "P":      return 0b1110011
        case "R":      return 0b1010000
        case "T":      return 0b1111000
        case "U":      return 0b0111110
        case "V", "W": return 0b0111110
        case "Y":      return 0b1101110
        default:       return 0
        }
    }

    private func drawSevenSegString(ctx: inout GraphicsContext, text: String, rect: CGRect) {
        // Parse up to 4 characters with optional decimal point attached to preceding digit
        var chars: [Character] = []
        var dots: [Bool] = []
        for ch in text.uppercased() {
            if ch == "." && !dots.isEmpty {
                dots[dots.count - 1] = true
            } else if chars.count < 4 {
                chars.append(ch)
                dots.append(false)
            }
        }
        while chars.count < 4 {
            chars.insert(" ", at: 0)
            dots.insert(false, at: 0)
        }

        let gap = rect.width * 0.055
        let dw = (rect.width - gap * 3) / 4.0
        let dh = rect.height
        let t = max(2.2, min(dw * 0.21, dh * 0.13))

        for i in 0..<4 {
            let x = rect.minX + CGFloat(i) * (dw + gap)
            let y = rect.minY
            let mask = segMask(for: chars[i])
            let segs: [(CGRect, UInt8)] = [
                (CGRect(x: x + t * 0.6, y: y, width: dw - t * 1.2, height: t), 1 << 0),                      // a
                (CGRect(x: x + dw - t, y: y + t * 0.6, width: t, height: dh * 0.5 - t * 0.9), 1 << 1),       // b
                (CGRect(x: x + dw - t, y: y + dh * 0.5 + t * 0.3, width: t, height: dh * 0.5 - t * 0.9), 1 << 2), // c
                (CGRect(x: x + t * 0.6, y: y + dh - t, width: dw - t * 1.2, height: t), 1 << 3),             // d
                (CGRect(x: x, y: y + dh * 0.5 + t * 0.3, width: t, height: dh * 0.5 - t * 0.9), 1 << 4),     // e
                (CGRect(x: x, y: y + t * 0.6, width: t, height: dh * 0.5 - t * 0.9), 1 << 5),                // f
                (CGRect(x: x + t * 0.6, y: y + dh * 0.5 - t * 0.5, width: dw - t * 1.2, height: t), 1 << 6)  // g
            ]
            for (sr, bit) in segs {
                let on = (mask & bit) != 0
                ctx.fill(Path(roundedRect: sr, cornerRadius: t * 0.38), with: .color(on ? POTheme.lcdInk : POTheme.lcdGhost))
            }
            if i < 3 {
                let dr = CGRect(x: x + dw + gap * 0.22, y: y + dh - t * 1.15, width: t * 0.9, height: t * 0.9)
                ctx.fill(Path(ellipseIn: dr), with: .color(dots[i] ? POTheme.lcdInk : POTheme.lcdGhost))
            }
        }
    }
}
