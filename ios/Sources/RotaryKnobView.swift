import SwiftUI

/// Tactile PO-33 potentiometer knob (A or B).
/// Drag vertically or horizontally to adjust; double-tap to reset to default.
struct RotaryKnobView: View {
    let label: String
    let value: Float       // 0..1
    let bipolar: Bool      // true for pitch & filter cutoff
    let active: Bool
    let onDelta: (Float) -> Void
    let onReset: () -> Void

    @State private var lastDragY: CGFloat?
    @State private var lastDragX: CGFloat?
    @State private var isDragging = false

    private var angleDegrees: Double {
        -135.0 + Double(max(0, min(1, value))) * 270.0
    }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let dial = size * 0.78
            let lineW = max(2.0, size * 0.045)

            ZStack {
                // Background arc (-135 to +135 deg -> SwiftUI trim starts at 3 o'clock = 0 deg)
                Circle()
                    .trim(from: 0.0, to: 0.75)
                    .stroke(POTheme.btnRing.opacity(0.65), style: StrokeStyle(lineWidth: lineW, lineCap: .round))
                    .frame(width: size * 0.94, height: size * 0.94)
                    .rotationEffect(.degrees(135))

                // Active value arc
                if bipolar {
                    let v = CGFloat(max(0, min(1, value)))
                    let lo = min(0.5, v) * 0.75
                    let hi = max(0.5, v) * 0.75
                    Circle()
                        .trim(from: lo, to: max(lo + 0.006, hi))
                        .stroke(POTheme.signalOrange, style: StrokeStyle(lineWidth: lineW + 0.6, lineCap: .round))
                        .frame(width: size * 0.94, height: size * 0.94)
                        .rotationEffect(.degrees(135))
                } else {
                    Circle()
                        .trim(from: 0.0, to: max(0.008, CGFloat(max(0, min(1, value))) * 0.75))
                        .stroke(POTheme.signalOrange, style: StrokeStyle(lineWidth: lineW + 0.6, lineCap: .round))
                        .frame(width: size * 0.94, height: size * 0.94)
                        .rotationEffect(.degrees(135))
                }

                // Brushed aluminum mounting nut ring
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.44), Color(white: 0.18), Color(white: 0.34)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: dial * 1.04, height: dial * 1.04)

                // Dark knurled potentiometer shaft cap
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                isDragging ? Color(white: 0.28) : Color(white: 0.22),
                                Color(white: 0.09)
                            ],
                            center: UnitPoint(x: 0.35, y: 0.3),
                            startRadius: 1,
                            endRadius: dial * 0.55
                        )
                    )
                    .overlay(
                        Circle()
                            .stroke(isDragging ? POTheme.signalOrange : Color(white: 0.32), lineWidth: 1.2)
                    )
                    .frame(width: dial * 0.88, height: dial * 0.88)
                    .shadow(color: .black.opacity(0.65), radius: 3, y: 2)

                // Position pointer notch
                Capsule()
                    .fill(POTheme.signalOrange)
                    .frame(width: max(2.4, dial * 0.085), height: dial * 0.28)
                    .offset(y: -dial * 0.22)
                    .rotationEffect(.degrees(angleDegrees))

                // Crisp sub-label below knob
                Text(label)
                    .font(.system(size: max(8, size * 0.155), weight: .bold, design: .monospaced))
                    .foregroundStyle(isDragging || active ? POTheme.signalOrange : POTheme.silkDim)
                    .offset(y: size * 0.47)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { val in
                        if !isDragging {
                            isDragging = true
                            Haptics.soft()
                            lastDragY = val.location.y
                            lastDragX = val.location.x
                            return
                        }
                        let dy = (lastDragY ?? val.location.y) - val.location.y
                        let dx = val.location.x - (lastDragX ?? val.location.x)
                        lastDragY = val.location.y
                        lastDragX = val.location.x
                        let delta = Float((dy + dx * 0.35) / 145.0)
                        if abs(delta) > 0.0005 {
                            onDelta(delta)
                        }
                    }
                    .onEnded { _ in
                        isDragging = false
                        lastDragY = nil
                        lastDragX = nil
                    }
            )
            .simultaneousGesture(
                TapGesture(count: 2).onEnded {
                    onReset()
                }
            )
        }
    }
}
