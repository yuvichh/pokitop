import Foundation
#if os(iOS)
import UIKit
#endif

@MainActor
enum Haptics {
    #if os(iOS)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let selection = UISelectionFeedbackGenerator()
    #endif

    static func prepare() {
        #if os(iOS)
        light.prepare()
        medium.prepare()
        rigid.prepare()
        selection.prepare()
        #endif
    }

    static func tapPad() {
        #if os(iOS)
        rigid.impactOccurred(intensity: 0.72)
        #endif
    }

    static func tapFunction() {
        #if os(iOS)
        medium.impactOccurred(intensity: 0.85)
        #endif
    }

    static func knobDetent() {
        #if os(iOS)
        selection.selectionChanged()
        #endif
    }

    static func soft() {
        #if os(iOS)
        light.impactOccurred(intensity: 0.5)
        #endif
    }
}
