import SwiftUI

enum POTheme {
    // Backdrop & Studio Deck (anodized aluminum / matte obsidian)
    static let backdrop = Color(red: 0.043, green: 0.047, blue: 0.055)       // #0B0C0E
    static let deckBg = Color(red: 0.075, green: 0.080, blue: 0.092)         // #131417
    static let deckCard = Color(red: 0.105, green: 0.112, blue: 0.128)       // #1B1D21
    static let deckCardHi = Color(red: 0.145, green: 0.153, blue: 0.174)     // #25272C
    static let deckBorder = Color(red: 0.20, green: 0.21, blue: 0.24)        // #33363D

    // Authentic PO-33 K.O! exposed matte-black PCB
    static let pcbBody = Color(red: 0.088, green: 0.092, blue: 0.100)        // #16171A
    static let pcbEdge = Color(red: 0.20, green: 0.19, blue: 0.17)           // subtle FR4 edge
    static let pcbTrace = Color(red: 0.14, green: 0.145, blue: 0.155)
    static let copperGold = Color(red: 0.78, green: 0.62, blue: 0.34)        // #C79E57 ENIG gold pad
    static let solderSilver = Color(red: 0.64, green: 0.66, blue: 0.70)
    static let silkWhite = Color(red: 0.89, green: 0.88, blue: 0.84)         // warm off-white silkscreen
    static let silkDim = Color(red: 0.56, green: 0.56, blue: 0.54)

    // Signature Teenage Engineering accents
    static let signalOrange = Color(red: 1.00, green: 0.353, blue: 0.122)    // #FF5A1F
    static let ledRed = Color(red: 1.00, green: 0.18, blue: 0.12)            // #FF2E1F
    static let ledAmber = Color(red: 1.00, green: 0.68, blue: 0.16)          // #FFAD29
    static let melodicTint = Color(red: 0.34, green: 0.76, blue: 0.86)       // crisp slate-cyan for melodic slots
    static let drumTint = signalOrange                                        // signal orange for drum slots

    // Reflective retro monochrome LCD (PO-33 olive-sage)
    static let lcdBgTop = Color(red: 0.765, green: 0.796, blue: 0.678)       // #C3CBAD
    static let lcdBgBot = Color(red: 0.690, green: 0.725, blue: 0.604)       // #B0B99A
    static let lcdInk = Color(red: 0.102, green: 0.125, blue: 0.094)         // #1A2018
    static let lcdGhost = Color(red: 0.102, green: 0.125, blue: 0.094).opacity(0.085)
    static let lcdBezel = Color(red: 0.055, green: 0.058, blue: 0.062)

    // Tactile micro-switch buttons
    static let btnRing = Color(red: 0.25, green: 0.26, blue: 0.28)
    static let btnCap = Color(red: 0.15, green: 0.155, blue: 0.168)
    static let btnCapPressed = Color(red: 0.26, green: 0.27, blue: 0.29)
    static let btnWell = Color(red: 0.045, green: 0.047, blue: 0.052)

    // Text
    static let textPrimary = Color(red: 0.94, green: 0.94, blue: 0.92)
    static let textSecondary = Color(red: 0.62, green: 0.63, blue: 0.66)
    static let textMuted = Color(red: 0.42, green: 0.43, blue: 0.47)

    static let fxShortNames: [String] = [
        "LP16", "LP12", "LP32", "LP64",
        "UNIS", "ULOW", "OCT+", "OCT-",
        "STT4", "STT3", "SCRT", "SCR+",
        "6/8Q", "RETR", "REV",  "CLR"
    ]

    static let fxFullNames: [String] = [
        "LOOP 16",    "LOOP 12",    "LOOP SHORT", "LOOP TINY",
        "UNISON",     "UNISON LOW", "OCTAVE UP",  "OCTAVE DN",
        "STUTTER 4",  "STUTTER 3",  "SCRATCH",    "SCRATCH HI",
        "6/8 QUANT",  "RETRIGGER",  "REVERSE",    "NO EFFECT"
    ]

    static let scaleNames: [String] = [
        "A MIN", "CHROM", "C MAJ", "PENT"
    ]

    static let paramModeNames: [String] = [
        "TON", "FLT", "TRM"
    ]
}
