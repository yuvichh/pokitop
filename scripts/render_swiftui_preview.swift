import AppKit
import SwiftUI

@MainActor
func saveSnapshot<V: View>(_ view: V, width: CGFloat, height: CGFloat, scale: CGFloat, path: String) {
    let wrapped = view.frame(width: width, height: height)
    let renderer = ImageRenderer(content: wrapped)
    renderer.scale = scale
    guard let cg = renderer.cgImage else {
        fputs("Failed to render \(path)\n", stderr)
        return
    }
    let rep = NSBitmapImageRep(cgImage: cg)
    guard let png = rep.representation(using: .png, properties: [:]) else { return }
    try? png.write(to: URL(fileURLWithPath: path))
    print("Wrote \(path) (\(cg.width)x\(cg.height))")
}

struct AppIconArtwork: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.08, green: 0.085, blue: 0.098), Color(red: 0.035, green: 0.038, blue: 0.045)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            // Hanger tab
            RoundedRectangle(cornerRadius: 42)
                .fill(Color(red: 0.11, green: 0.115, blue: 0.125))
                .overlay(RoundedRectangle(cornerRadius: 42).stroke(Color(red: 0.25, green: 0.24, blue: 0.22), lineWidth: 8))
                .frame(width: 440, height: 110)
                .offset(y: -360)
            Capsule()
                .fill(Color(red: 0.04, green: 0.045, blue: 0.055))
                .overlay(Capsule().stroke(Color(red: 0.78, green: 0.62, blue: 0.34).opacity(0.6), lineWidth: 6))
                .frame(width: 140, height: 42)
                .offset(y: -366)

            // PCB body
            RoundedRectangle(cornerRadius: 56)
                .fill(Color(red: 0.09, green: 0.095, blue: 0.105))
                .overlay(RoundedRectangle(cornerRadius: 56).stroke(Color(red: 0.28, green: 0.26, blue: 0.23), lineWidth: 10))
                .frame(width: 620, height: 730)
                .offset(y: 44)
                .shadow(color: .black.opacity(0.8), radius: 36, y: 20)

            // Olive LCD
            RoundedRectangle(cornerRadius: 24)
                .fill(Color(red: 0.74, green: 0.77, blue: 0.65))
                .frame(width: 520, height: 220)
                .offset(y: -158)
            Text("33")
                .font(.system(size: 132, weight: .black, design: .monospaced))
                .foregroundStyle(Color(red: 0.10, green: 0.125, blue: 0.095))
                .offset(x: 110, y: -158)
            Text("K.O!")
                .font(.system(size: 62, weight: .black, design: .monospaced))
                .foregroundStyle(Color(red: 0.10, green: 0.125, blue: 0.095))
                .offset(x: -118, y: -158)

            // Orange knobs
            Circle().fill(POTheme.signalOrange).frame(width: 82, height: 82).offset(x: 102, y: 18)
            Circle().fill(Color(white: 0.12)).frame(width: 60, height: 60).offset(x: 102, y: 18)
            Circle().fill(POTheme.signalOrange).frame(width: 82, height: 82).offset(x: 208, y: 18)
            Circle().fill(Color(white: 0.12)).frame(width: 60, height: 60).offset(x: 208, y: 18)

            // Pad grid preview
            ForEach(0..<3, id: \.self) { row in
                ForEach(0..<5, id: \.self) { col in
                    let isOrange = col == 4 && row < 2
                    RoundedRectangle(cornerRadius: 14)
                        .fill(isOrange ? (row == 0 ? POTheme.ledRed : POTheme.signalOrange) : Color(white: col == 0 && row == 0 ? 0.85 : 0.22))
                        .frame(width: 74, height: 64)
                        .offset(x: CGFloat(col - 2) * 102, y: CGFloat(row) * 88 + 132)
                }
            }
        }
    }
}

@main
struct PreviewRunner {
    @MainActor
    static func main() {
        _ = NSApplication.shared
        // Smoke-test real AVAudioEngine non-interleaved format connection!
        do {
            let live = PoketopEngine(startAudio: true)
            live.setButton(Int32(PO_BTN_PLAY.rawValue), down: true)
            live.setButton(Int32(PO_BTN_PLAY.rawValue), down: false)
            Thread.sleep(forTimeInterval: 0.15)
            live.refreshSnapshot()
            print("Live AVAudioEngine OK — output_level=\(live.snap.output_level), step=\(live.snap.current_step)")
        }

        let engine = PoketopEngine(startAudio: false)
        engine.factoryReset()
        engine.statusBanner = nil
        engine.setButton(Int32(PO_BTN_PLAY.rawValue), down: true)
        engine.setButton(Int32(PO_BTN_PLAY.rawValue), down: false)
        for _ in 0..<120 { engine.renderOffline(frames: 1024) }
        engine.triggerPad(0, down: true)
        engine.renderOffline(frames: 512)
        engine.statusBanner = nil

        let root = ContentView(engine: engine)
        saveSnapshot(root, width: 393, height: 852, scale: 1.5, path: "build/preview_ios_iphone_portrait.png")
        saveSnapshot(root, width: 1194, height: 834, scale: 1.0, path: "build/preview_ios_ipad_landscape.png")
        saveSnapshot(root, width: 834, height: 1194, scale: 1.0, path: "build/preview_ios_ipad_portrait.png")

        saveSnapshot(AppIconArtwork(), width: 1024, height: 1024, scale: 1.0, path: "ios/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
    }
}
