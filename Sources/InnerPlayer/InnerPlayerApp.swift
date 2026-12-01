import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare binary (e.g. `swift run`) rather than an .app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct InnerPlayerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var library = LibraryModel()
    @StateObject private var engine = DeckEngine()
    @AppStorage(Theme.defaultsKey) private var theme: Theme = .graphite

    init() {
        // Before any @AppStorage or model reads its settings.
        Self.migrateSettings()
        #if PRIVATE_EXTRAS
        PrivateExtras.register()
        #endif
    }

    /// Builds before 0.7 used the bundle ID "local.innerplayer.app": carry their settings over once.
    static func migrateSettings(to defaults: UserDefaults = .standard, from oldDomain: String = "local.innerplayer.app") {
        let doneKey = "migratedFromLocalBundleID"
        guard !defaults.bool(forKey: doneKey) else { return }
        defaults.set(true, forKey: doneKey)
        guard let old = defaults.persistentDomain(forName: oldDomain) else { return }
        for (key, value) in old where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
    }

    var body: some Scene {
        Window("InnerPlayer", id: "main") {
            ContentView()
                // A new theme rebuilds the views, so everything picks up the new colours.
                .id(theme)
                .preferredColorScheme(theme.colorScheme)
                .environmentObject(library)
                .environmentObject(engine)
                .environment(\.deckEngine, engine)
                .frame(minWidth: 1000, minHeight: 560)
                .task { engine.startProfilingRunIfRequested() }
                .onAppear {
                    DeckKeyboard.shared.install(engine: engine)
                    library.onFilesMoved = { [weak engine] in engine?.filesMoved($0) }
                    library.isOnAir = { [weak engine] in engine?.isOnAir($0) ?? false }
                }
        }
        .defaultSize(width: 1480, height: 820)
        .commands {
            PlaybackCommands(engine: engine)
            FileCommands()
        }

        Settings {
            SettingsView()
        }
    }
}

enum SettingsKeys {
    static let waveformFPS = "waveformFPS"
    /// Player mode: VU meter beside the volume knob.
    static let showVUMeter = "showVUMeter"
}

/// InnerPlayer → Settings… (⌘,)
struct SettingsView: View {
    @AppStorage(SettingsKeys.waveformFPS) private var waveformFPS = 60
    @AppStorage(Theme.defaultsKey) private var theme: Theme = .graphite

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $theme) {
                    ForEach(Theme.allCases) { t in
                        HStack {
                            Text(t.name)
                        }
                        .tag(t)
                    }
                }
                HStack(spacing: 6) {
                    ForEach([theme.window ?? Color(nsColor: .windowBackgroundColor), theme.bar ?? Color(nsColor: .controlBackgroundColor),
                             theme.deckA, theme.deckB], id: \.self) { c in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(c)
                            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.primary.opacity(0.15)))
                            .frame(width: 22, height: 22)
                    }
                    Spacer()
                    Text(theme == .graphite ? "System colours, follows light / dark mode" : "Always dark")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                Picker("Scrolling waveforms", selection: $waveformFPS) {
                    Text("60 fps").tag(60)
                    Text("30 fps").tag(30)
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Performance")
            } footer: {
                Text("30 fps uses roughly half the drawing work and saves battery; 60 fps scrolls more smoothly.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct PlaybackCommands: Commands {
    @ObservedObject var engine: DeckEngine

    var body: some Commands {
        CommandMenu("Decks") {
            // Space is handled by DeckKeyboard (a menu shortcut would also catch spaces typed
            // into the search field).
            Button("Play / Pause Active Deck (Space)") { engine.togglePlay(engine.activeDeck) }
            Divider()
            Button("Sync Deck A") { engine.toggleSync(engine.decks[0]) }
            Button("Sync Deck B") { engine.toggleSync(engine.decks[1]) }
            Divider()
            Button("Center Crossfader") { engine.crossfader = 0 }
            Divider()
            Button(engine.djMode ? "Switch to Player Mode" : "Switch to DJ Mode") { engine.djMode.toggle() }
        }
    }
}


/// Edit → Move to Trash (⌘⌫) for the tracks selected in the list. Disabled unless the list has
/// focus, so ⌘⌫ still edits text everywhere else.
struct FileCommands: Commands {
    @FocusedValue(\.trashTracks) private var trash

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Move to Trash") { trash?.perform() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(trash == nil)
        }
    }
}

struct TrashAction {
    let perform: () -> Void
}

private struct TrashTracksKey: FocusedValueKey {
    typealias Value = TrashAction
}

extension FocusedValues {
    var trashTracks: TrashAction? {
        get { self[TrashTracksKey.self] }
        set { self[TrashTracksKey.self] = newValue }
    }
}
