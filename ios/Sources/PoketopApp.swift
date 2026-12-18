import SwiftUI

@main
struct PoketopApp: App {
    @State private var engine = PoketopEngine(startAudio: true)
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView(engine: engine)
                .focusable()
                .focusEffectDisabled()
                .onKeyPress(phases: [.down, .up]) { press in
                    guard let btn = mapKey(press.characters.lowercased()) else { return .ignored }
                    engine.setButton(btn, down: press.phase == .down)
                    return .handled
                }
                .onKeyPress(.space) {
                    engine.setButton(Int32(PO_BTN_PLAY.rawValue), down: true)
                    engine.setButton(Int32(PO_BTN_PLAY.rawValue), down: false)
                    return .handled
                }
                .onKeyPress(.return) {
                    engine.setButton(Int32(PO_BTN_WRITE.rawValue), down: true)
                    engine.setButton(Int32(PO_BTN_WRITE.rawValue), down: false)
                    return .handled
                }
        }
        #if os(macOS)
        .defaultSize(width: 1120, height: 740)
        #endif
        .onChange(of: scenePhase) { _, phase in
            if phase == .background || phase == .inactive {
                engine.saveAutosave()
            } else if phase == .active {
                engine.ensureAudioRunning()
            }
        }
    }

    private func mapKey(_ ch: String) -> Int32? {
        // 4x4 finger-drum grid on 1-4 / Q-R / A-F / Z-V + function keys on U/I/O/P/[
        switch ch {
        case "1": return 0
        case "2": return 1
        case "3": return 2
        case "4": return 3
        case "q": return 4
        case "w": return 5
        case "e": return 6
        case "r": return 7
        case "a": return 8
        case "s": return 9
        case "d": return 10
        case "f": return 11
        case "z": return 12
        case "x": return 13
        case "c": return 14
        case "v": return 15
        case "u": return Int32(PO_BTN_SOUND.rawValue)
        case "i": return Int32(PO_BTN_PATTERN.rawValue)
        case "o": return Int32(PO_BTN_BPM.rawValue)
        case "p": return Int32(PO_BTN_FX.rawValue)
        case "[": return Int32(PO_BTN_RECORD.rawValue)
        default: return nil
        }
    }
}
