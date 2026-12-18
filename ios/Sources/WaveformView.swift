import SwiftUI

/// High-resolution interactive waveform view with draggable START/END trim handles,
/// live playhead cursor, and clickable 16-slice markers for drum slots.
struct WaveformView: View {
    let engine: PoketopEngine
    @State private var dragHandle: Int = 0 // 0=none, 1=start, 2=end

    var body: some View {
        let s = engine.snap
        let isDrum = s.active_slot >= 8
        let hasAudio = engine.slotHasAudio(Int(s.active_slot))
        let accent = isDrum ? POTheme.drumTint : POTheme.melodicTint

        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let startX = CGFloat(s.trim_start) * w
            let endX = CGFloat(s.trim_end) * w

            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(red: 0.045, green: 0.048, blue: 0.056))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(POTheme.deckBorder, lineWidth: 1)
                    )

                if hasAudio {
                    Canvas { ctx, size in
                        let cw = size.width
                        let ch = size.height
                        let midY = ch * 0.5

                        // Centerline
                        var cl = Path()
                        cl.move(to: CGPoint(x: 0, y: midY))
                        cl.addLine(to: CGPoint(x: cw, y: midY))
                        ctx.stroke(cl, with: .color(Color.white.opacity(0.08)), lineWidth: 0.8)

                        // Dim regions outside active trim / slice
                        let sx = CGFloat(s.trim_start) * cw
                        let ex = CGFloat(s.trim_end) * cw
                        ctx.fill(Path(CGRect(x: sx, y: 0, width: max(2, ex - sx), height: ch)), with: .color(accent.opacity(0.11)))

                        // Drum slice dividers (1..16)
                        if isDrum {
                            for i in 0..<16 {
                                let ss = engine.sliceStart(i)
                                let se = engine.sliceEnd(i)
                                if se <= ss { continue }
                                let x = CGFloat(ss) * cw
                                var ln = Path()
                                ln.move(to: CGPoint(x: x, y: 0))
                                ln.addLine(to: CGPoint(x: x, y: ch))
                                let isSel = Int32(i) == s.active_pad
                                ctx.stroke(ln, with: .color(isSel ? accent : Color.white.opacity(0.18)), lineWidth: isSel ? 1.5 : 0.7)
                                let lbl = Text("\(i + 1)")
                                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(isSel ? accent : POTheme.textMuted)
                                ctx.draw(lbl, at: CGPoint(x: x + 3, y: 6), anchor: .topLeading)
                            }
                        }

                        // Waveform bars
                        let mins = engine.waveformMins
                        let maxs = engine.waveformMaxs
                        let n = mins.count
                        let bw = cw / CGFloat(n)
                        for i in 0..<n {
                            let x = CGFloat(i) * bw + bw * 0.5
                            let y0 = midY - CGFloat(maxs[i]) * (ch * 0.42)
                            let y1 = midY - CGFloat(mins[i]) * (ch * 0.42)
                            let inside = x >= sx && x <= ex
                            var bar = Path()
                            bar.move(to: CGPoint(x: x, y: min(y0, midY - 0.6)))
                            bar.addLine(to: CGPoint(x: x, y: max(y1, midY + 0.6)))
                            ctx.stroke(bar, with: .color(inside ? accent : accent.opacity(0.28)), lineWidth: max(1.1, bw * 0.72))
                        }

                        // Live playhead cursor
                        if s.playhead_norm >= 0 {
                            let px = CGFloat(s.playhead_norm) * cw
                            var pl = Path()
                            pl.move(to: CGPoint(x: px, y: 0))
                            pl.addLine(to: CGPoint(x: px, y: ch))
                            ctx.stroke(pl, with: .color(.white), lineWidth: 1.8)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                    // Trim START vertical handle
                    trimHandle(x: startX, height: h, color: accent, label: "S", alignLeft: true)
                    // Trim END vertical handle
                    trimHandle(x: endX, height: h, color: POTheme.ledAmber, label: "E", alignLeft: false)
                } else {
                    VStack(spacing: 4) {
                        Text(isDrum ? "EMPTY DRUM SLOT \(s.active_slot + 1)" : "EMPTY MELODIC SLOT \(s.active_slot + 1)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(POTheme.textSecondary)
                        Text("HOLD REC + PAD \(s.active_slot + 1) OR IMPORT WAV")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(POTheme.textMuted)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        guard hasAudio else { return }
                        let nx = Float(max(0, min(1, val.location.x / w)))
                        if dragHandle == 0 {
                            let ds = abs(val.location.x - startX)
                            let de = abs(val.location.x - endX)
                            if min(ds, de) < 28 {
                                dragHandle = ds <= de ? 1 : 2
                                Haptics.soft()
                            } else if isDrum {
                                // Tap a drum slice to select & audition it!
                                for i in 0..<16 {
                                    if nx >= engine.sliceStart(i) && nx <= engine.sliceEnd(i) {
                                        engine.triggerPad(Int32(i), down: true)
                                        dragHandle = -1
                                        break
                                    }
                                }
                                return
                            } else {
                                dragHandle = ds <= de ? 1 : 2
                            }
                        }
                        if dragHandle == 1 {
                            let newStart = min(nx, s.trim_end - 0.015)
                            let rem = max(0.01, 1.0 - newStart)
                            let newLen = max(0.015, min(1.0, (s.trim_end - newStart) / rem))
                            engine.setTrim(start: newStart, length: newLen)
                        } else if dragHandle == 2 {
                            let newEnd = max(nx, s.trim_start + 0.015)
                            let rem = max(0.01, 1.0 - s.trim_start)
                            let newLen = max(0.015, min(1.0, (newEnd - s.trim_start) / rem))
                            engine.setTrim(start: s.trim_start, length: newLen)
                        }
                    }
                    .onEnded { _ in
                        dragHandle = 0
                    }
            )
        }
    }

    private func trimHandle(x: CGFloat, height: CGFloat, color: Color, label: String, alignLeft: Bool) -> some View {
        ZStack(alignment: .top) {
            Rectangle()
                .fill(color)
                .frame(width: 2, height: height)
            Text(label)
                .font(.system(size: 8, weight: .black, design: .monospaced))
                .foregroundStyle(POTheme.backdrop)
                .frame(width: 13, height: 13)
                .background(color, in: RoundedRectangle(cornerRadius: 2.5))
                .offset(x: alignLeft ? 6 : -6, y: height - 15)
        }
        .position(x: x, y: height * 0.5)
        .allowsHitTesting(false)
    }
}
