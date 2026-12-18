import SwiftUI
import UniformTypeIdentifiers

struct WAVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.wav] }
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct ContentView: View {
    @Bindable var engine: PoketopEngine
    @State private var deckTab: DeckTab = .sample
    @State private var showPhoneDeck = false
    @State private var showImporter = false
    @State private var importTargetSlot: Int32 = 12
    @State private var showExporter = false
    @State private var exportDoc: WAVDocument?
    @State private var showGuide = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let isLandscape = w > h * 1.12
            let isTablet = min(w, h) >= 600
            let showSideDeck = isLandscape && w >= 660
            let showBottomDeck = isTablet && !isLandscape

            ZStack {
                // Dark anodized studio surface
                LinearGradient(
                    colors: [Color(red: 0.055, green: 0.060, blue: 0.070), POTheme.backdrop],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                if showSideDeck {
                    // iPad landscape / iPhone landscape / macOS wide workstation
                    let hwWidth = max(290, min(w * 0.41, (h - 24) * 0.62))
                    HStack(spacing: 14) {
                        HardwareUnitView(engine: engine, showHangerTab: h >= 540)
                            .frame(width: hwWidth)
                        StudioDeckView(
                            engine: engine,
                            selectedTab: $deckTab,
                            onImportWAV: startImport,
                            onExportWAV: startExport,
                            onShowGuide: { showGuide = true }
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .padding(isTablet ? 16 : 10)
                } else if showBottomDeck {
                    // iPad portrait: iconic PO-33 on top, Studio Deck docked below
                    let deckH = max(260, min(h * 0.38, 390))
                    let hwH = h - deckH - 42
                    let hwW = min(w - 36, hwH * 0.66)
                    VStack(spacing: 14) {
                        HardwareUnitView(engine: engine, showHangerTab: true)
                            .frame(width: hwW, height: hwH)
                        StudioDeckView(
                            engine: engine,
                            selectedTab: $deckTab,
                            onImportWAV: startImport,
                            onExportWAV: startExport,
                            onShowGuide: { showGuide = true }
                        )
                        .frame(height: deckH)
                    }
                    .padding(14)
                } else {
                    // iPhone portrait: compact top bar + full tactile PO-33 K.O! hardware unit
                    VStack(spacing: 8) {
                        phoneTopBar
                        let hwW = min(w - 18, (h - 56) * 0.60)
                        HardwareUnitView(engine: engine, showHangerTab: h >= 680)
                            .frame(width: hwW)
                            .frame(maxHeight: .infinity)
                    }
                    .padding(.horizontal, 8)
                    .padding(.top, 4)
                    .padding(.bottom, 8)
                }

                // Transient floating status banner
                if let banner = engine.statusBanner {
                    VStack {
                        Text(banner)
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(POTheme.textPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(POTheme.deckCardHi.opacity(0.96), in: Capsule())
                            .overlay(Capsule().stroke(POTheme.signalOrange, lineWidth: 1))
                            .shadow(color: .black.opacity(0.6), radius: 10)
                        Spacer()
                    }
                    .padding(.top, 14)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
                }
            }
            .animation(.easeOut(duration: 0.2), value: engine.statusBanner)
        }
        .sheet(isPresented: $showPhoneDeck) {
            NavigationStack {
                StudioDeckView(
                    engine: engine,
                    selectedTab: $deckTab,
                    onImportWAV: { slot in
                        showPhoneDeck = false
                        startImport(slot)
                    },
                    onExportWAV: {
                        showPhoneDeck = false
                        startExport()
                    },
                    onShowGuide: {
                        showPhoneDeck = false
                        showGuide = true
                    }
                )
                .padding(10)
                .background(POTheme.backdrop)
                .navigationTitle("STUDIO DECK")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showPhoneDeck = false }
                            .tint(POTheme.signalOrange)
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showGuide) {
            ComboGuideView()
                .preferredColorScheme(.dark)
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.wav],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                engine.importWAV(from: url, into: importTargetSlot)
            }
        }
        .fileExporter(
            isPresented: $showExporter,
            document: exportDoc,
            contentType: .wav,
            defaultFilename: "poketop_slot_\(engine.snap.active_slot + 1)"
        ) { result in
            if case .success = result {
                engine.showBanner("Exported WAV")
            }
        }
        .preferredColorScheme(.dark)
    }

    private var phoneTopBar: some View {
        let s = engine.snap
        return HStack(spacing: 8) {
            HStack(spacing: 5) {
                Circle()
                    .fill(s.is_recording != 0 ? POTheme.ledRed : POTheme.signalOrange)
                    .frame(width: 7, height: 7)
                Text("POKETOP")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .foregroundStyle(POTheme.textPrimary)
            }

            Spacer()

            Button("DECK") {
                Haptics.soft()
                showPhoneDeck = true
            }
            .buttonStyle(DeckChipStyle(tint: POTheme.signalOrange))

            Button("WAV") {
                startImport(s.active_slot)
            }
            .buttonStyle(DeckChipStyle(tint: POTheme.textPrimary))

            Button {
                showGuide = true
            } label: {
                Text("?")
            }
            .buttonStyle(DeckChipStyle(tint: POTheme.textSecondary))
        }
        .padding(.horizontal, 6)
        .frame(height: 30)
    }

    private func startImport(_ slot: Int32) {
        importTargetSlot = slot
        showImporter = true
    }

    private func startExport() {
        guard let data = engine.exportActiveSlotWAV() else {
            engine.showBanner("Active slot is empty")
            return
        }
        exportDoc = WAVDocument(data: data)
        showExporter = true
    }
}

private struct ComboGuideView: View {
    @Environment(\.dismiss) private var dismiss

    private let rows: [(String, String)] = [
        ("SOUND + 1–8", "Select melodic slot (scaled keyboard)"),
        ("SOUND + 9–16", "Select drum slot (16 auto-slices)"),
        ("SOUND + REC", "Clear active sound slot & free memory"),
        ("PAT + 1–16", "Select pattern (hold & tap multiple to chain)"),
        ("PAT + REC", "Clear active pattern"),
        ("WRITE + PAT + 1–16", "Copy active pattern to destination"),
        ("WRITE + SND + 1–16", "Copy active sound to destination"),
        ("REC + 1–16", "Hold to record mic into slot (auto-slices 9–16)"),
        ("FX (tap)", "Cycle TON (pitch/vol) → FLT (cut/res) → TRM"),
        ("FX + 1–15", "Perform punch-in effect live (record when WRITE on)"),
        ("FX + 16", "No effect / clear recorded FX when WRITE on"),
        ("BPM (tap)", "Cycle 80 (HIP) → 120 (DIS) → 140 (TEC)"),
        ("BPM + 1–16", "Set master volume (1–16)"),
        ("BPM + KNOB A / B", "Adjust Swing / exact BPM (60–240)"),
        ("WRITE + PLAY", "Live quantized record & knob parameter locks"),
        ("TAP MODIFIER", "Tap SND/PAT/REC once to latch one-handed")
    ]

    var body: some View {
        NavigationStack {
            List {
                ForEach(rows, id: \.0) { combo, desc in
                    HStack(alignment: .top, spacing: 12) {
                        Text(combo)
                            .font(.system(size: 11, weight: .black, design: .monospaced))
                            .foregroundStyle(POTheme.signalOrange)
                            .frame(width: 148, alignment: .leading)
                        Text(desc)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(POTheme.textPrimary)
                    }
                    .listRowBackground(POTheme.deckCard)
                }
            }
            .scrollContentBackground(.hidden)
            .background(POTheme.backdrop)
            .navigationTitle("PO-33 K.O! GUIDE")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .tint(POTheme.signalOrange)
                }
            }
        }
    }
}
