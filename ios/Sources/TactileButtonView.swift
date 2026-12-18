import SwiftUI

/// Authentic PO-33 micro-switch tactile button with recessed LED indicator,
/// ENIG copper solder pads, and silkscreen legend.
struct TactileButtonView: View {
    let primary: String
    let secondary: String?
    let led: UInt8          // 0=off, 1=dim, 2=bright, 3=playhead, 4=selected/accent
    let pressed: Bool
    let isFunction: Bool
    let accentColor: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let s = min(w, h)
            let capSize = s * (isFunction ? 0.54 : 0.56)
            let ledSize = max(4.2, s * 0.115)

            ZStack {
                // Subtle silkscreen pad outline
                RoundedRectangle(cornerRadius: s * 0.14)
                    .fill(isFunction ? Color.white.opacity(0.018) : Color.white.opacity(0.012))
                    .overlay(
                        RoundedRectangle(cornerRadius: s * 0.14)
                            .stroke(
                                pressed
                                    ? accentColor.opacity(0.85)
                                    : (led >= 3 ? accentColor.opacity(0.45) : POTheme.pcbTrace.opacity(0.95)),
                                lineWidth: pressed ? 1.3 : 0.8
                            )
                    )

                // Tiny ENIG corner solder vias (iconic Pocket Operator look)
                let via = max(1.8, s * 0.042)
                ForEach(0..<4, id: \.self) { i in
                    Circle()
                        .fill(POTheme.copperGold.opacity(0.32))
                        .frame(width: via, height: via)
                        .offset(
                            x: (i % 2 == 0 ? -1 : 1) * (w * 0.38),
                            y: (i < 2 ? -1 : 1) * (h * 0.38)
                        )
                }

                VStack(spacing: max(1.5, s * 0.045)) {
                    // Recessed SMD LED diode above switch
                    ledDot(size: ledSize)

                    // Micro-switch metallic housing + black/accent tactile plunger
                    ZStack {
                        RoundedRectangle(cornerRadius: capSize * 0.28)
                            .fill(POTheme.btnWell)
                            .frame(width: capSize * 1.18, height: capSize * 1.18)
                            .overlay(
                                RoundedRectangle(cornerRadius: capSize * 0.28)
                                    .stroke(POTheme.btnRing, lineWidth: 1.0)
                            )

                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: pressed
                                        ? [accentColor.opacity(0.85), POTheme.btnCapPressed]
                                        : [Color(white: isFunction ? 0.24 : 0.20), POTheme.btnCap],
                                    center: UnitPoint(x: 0.35, y: 0.30),
                                    startRadius: 1,
                                    endRadius: capSize * 0.55
                                )
                            )
                            .frame(width: capSize, height: capSize)
                            .overlay(
                                Circle()
                                    .stroke(
                                        pressed ? accentColor : Color.white.opacity(0.14),
                                        lineWidth: pressed ? 1.2 : 0.8
                                    )
                            )
                            .scaleEffect(pressed ? 0.90 : 1.0)
                            .shadow(color: .black.opacity(pressed ? 0.2 : 0.65), radius: pressed ? 1 : 2.5, y: pressed ? 0 : 1.5)

                        // Pad number or short icon inside cap for instant readability
                        if !isFunction {
                            Text(primary)
                                .font(.system(size: max(9, capSize * 0.40), weight: .bold, design: .monospaced))
                                .foregroundStyle(pressed ? .white : POTheme.silkWhite.opacity(0.92))
                                .scaleEffect(pressed ? 0.92 : 1.0)
                        } else {
                            functionGlyph(size: capSize * 0.42)
                        }
                    }

                    // Bottom silkscreen label
                    Text(secondary ?? (isFunction ? primary : ""))
                        .font(.system(size: max(6.8, s * 0.145), weight: .semibold, design: .monospaced))
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .foregroundStyle(
                            secondary != nil && !isFunction
                                ? (accentColor.opacity(0.95))
                                : (isFunction ? POTheme.silkWhite.opacity(0.88) : POTheme.silkDim)
                        )
                        .frame(height: max(8, s * 0.16))
                }
            }
            .animation(.easeOut(duration: 0.055), value: pressed)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func ledDot(size: CGFloat) -> some View {
        let on = led > 0
        let color: Color = switch led {
        case 4: accentColor
        case 3: POTheme.ledRed
        case 2: POTheme.ledRed
        case 1: POTheme.ledRed.opacity(0.40)
        default: Color(white: 0.18)
        }
        ZStack {
            if led >= 2 {
                Circle()
                    .fill(color.opacity(led >= 3 ? 0.55 : 0.30))
                    .frame(width: size * 2.2, height: size * 2.2)
                    .blur(radius: 2.2)
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
                .overlay(
                    Circle()
                        .fill(on && led >= 2 ? Color.white.opacity(0.55) : .clear)
                        .frame(width: size * 0.38, height: size * 0.38)
                        .offset(x: -size * 0.14, y: -size * 0.14)
                )
        }
        .frame(height: size * 1.1)
    }

    @ViewBuilder
    private func functionGlyph(size: CGFloat) -> some View {
        let col = pressed ? Color.white : (primary == "REC" ? POTheme.ledRed : POTheme.silkWhite.opacity(0.88))
        switch primary {
        case "PLAY":
            Image(systemName: "play.fill")
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(col)
                .offset(x: 1)
        case "REC":
            Circle()
                .fill(col)
                .frame(width: size * 0.72, height: size * 0.72)
        case "WRITE":
            Image(systemName: "pencil")
                .font(.system(size: size * 0.9, weight: .bold))
                .foregroundStyle(col)
        case "SOUND":
            Text("SND")
                .font(.system(size: max(7, size * 0.62), weight: .heavy, design: .monospaced))
                .foregroundStyle(col)
        default:
            Text(primary.prefix(3))
                .font(.system(size: max(7, size * 0.62), weight: .heavy, design: .monospaced))
                .foregroundStyle(col)
        }
    }
}
