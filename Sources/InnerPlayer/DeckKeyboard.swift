import AppKit

/// Bottom-row keys for the decks, matched by key position (so they work on any keyboard layout):
///
///     Deck A:  Z cue   X play   C sync   V low kill (LOW knob down / back)
///     Deck B:  M low kill   , cue   . play   / sync
///     Space:   play / pause the last-used deck
///
/// Ignored while typing in a text field, in sheets and alerts, in Settings, and when ⌘/⌃/⌥ is held.
@MainActor
final class DeckKeyboard {
    static let shared = DeckKeyboard()
    private var monitor: Any?

    private enum Action { case cue, play, sync, lowKill, playActive }

    // ANSI key codes for the physical bottom-row keys.
    private static let keys: [UInt16: (deck: Int, action: Action)] = [
        6: (0, .cue),        // Z
        7: (0, .play),       // X
        8: (0, .sync),       // C
        9: (0, .lowKill),    // V
        46: (1, .lowKill),   // M
        43: (1, .cue),       // ,
        47: (1, .play),      // .
        44: (1, .sync),      // /
        49: (0, .playActive), // Space: the last-used deck
    ]

    func install(engine: DeckEngine) {
        guard monitor == nil else { return }
        // Local key monitors always run on the main thread.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak engine] event in
            nonisolated(unsafe) let event = event
            let handled = MainActor.assumeIsolated { engine.map { Self.handle(event, $0) } ?? false }
            return handled ? nil : event  // handled: don't also type it / type-select in the list
        }
    }

    private static func handle(_ event: NSEvent, _ engine: DeckEngine) -> Bool {
        guard let (deckIndex, action) = keys[event.keyCode],
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
              let window = event.window,
              !(window is NSPanel),
              window.attachedSheet == nil,
              !(window.identifier?.rawValue.contains("Settings") ?? false),
              !(window.firstResponder is NSText) else { return false }
        if event.isARepeat { return true }  // holding a key shouldn't toggle repeatedly

        let deck = action == .playActive ? engine.activeDeck : engine.decks[deckIndex]
        guard engine.isEnabled(deck) else { return false }
        switch action {
        case .playActive: engine.togglePlay(deck)
        case .cue: engine.cue(deck)
        case .play: engine.togglePlay(deck)
        case .sync: engine.toggleSync(deck)
        case .lowKill:
            engine.activate(deck)
            deck.toggleLowKill()
        }
        return true
    }
}
