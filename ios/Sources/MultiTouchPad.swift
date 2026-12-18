import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Named hit region used by the UIKit multi-touch overlay so players can press
/// simultaneous combos (e.g. SOUND+9, FX+3, WRITE+PATTERN+2, multi-finger chords)
/// with zero SwiftUI gesture lag or finger cancellation.
struct TouchRegion: Equatable {
    let id: Int32
    let rect: CGRect
}

#if os(iOS)
struct MultiTouchOverlay: UIViewRepresentable {
    let regions: [TouchRegion]
    let onChange: (Int32, Bool) -> Void

    func makeUIView(context: Context) -> MultiTouchUIView {
        let view = MultiTouchUIView()
        view.isMultipleTouchEnabled = true
        view.isExclusiveTouch = false
        view.backgroundColor = .clear
        view.regions = regions
        view.onChange = onChange
        return view
    }

    func updateUIView(_ uiView: MultiTouchUIView, context: Context) {
        uiView.regions = regions
        uiView.onChange = onChange
    }
}

final class MultiTouchUIView: UIView {
    var regions: [TouchRegion] = []
    var onChange: ((Int32, Bool) -> Void)?

    // Maps active UITouch identity -> region id
    private var touchMap: [ObjectIdentifier: Int32] = [:]
    // Reference count per region id in case two touches press the same button
    private var pressCounts: [Int32: Int] = [:]

    private func hitTestRegion(at point: CGPoint) -> Int32? {
        for r in regions {
            if r.rect.contains(point) { return r.id }
        }
        return nil
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        // Only intercept touches landing on registered button regions (leaves knobs free!).
        return hitTestRegion(at: point) != nil
    }

    private func press(_ id: Int32) {
        let c = pressCounts[id, default: 0]
        pressCounts[id] = c + 1
        if c == 0 { onChange?(id, true) }
    }

    private func release(_ id: Int32) {
        let c = pressCounts[id, default: 0]
        if c <= 1 {
            pressCounts.removeValue(forKey: id)
            if c == 1 { onChange?(id, false) }
        } else {
            pressCounts[id] = c - 1
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let pt = t.location(in: self)
            if let id = hitTestRegion(at: pt) {
                touchMap[ObjectIdentifier(t)] = id
                press(id)
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let key = ObjectIdentifier(t)
            let pt = t.location(in: self)
            let newId = hitTestRegion(at: pt)
            let oldId = touchMap[key]
            if newId != oldId {
                // Keep modifier buttons sticky only while finger stays near them; slide-trigger pads smoothly.
                if let o = oldId {
                    if let rect = regions.first(where: { $0.id == o })?.rect.insetBy(dx: -10, dy: -10),
                       rect.contains(pt), newId == nil {
                        continue
                    }
                    touchMap.removeValue(forKey: key)
                    release(o)
                }
                if let n = newId {
                    touchMap[key] = n
                    press(n)
                }
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let key = ObjectIdentifier(t)
            if let o = touchMap.removeValue(forKey: key) {
                release(o)
            }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchesEnded(touches, with: event)
    }
}
#else
struct MultiTouchOverlay: View {
    let regions: [TouchRegion]
    let onChange: (Int32, Bool) -> Void
    @State private var activeId: Int32?

    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        let hit = regions.first { $0.rect.contains(val.location) }?.id
                        if hit != activeId {
                            if let old = activeId { onChange(old, false) }
                            activeId = hit
                            if let n = hit { onChange(n, true) }
                        }
                    }
                    .onEnded { _ in
                        if let old = activeId { onChange(old, false) }
                        activeId = nil
                    }
            )
    }
}
#endif
