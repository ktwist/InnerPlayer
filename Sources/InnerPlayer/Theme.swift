import SwiftUI

/// Colour theme (Settings). Graphite uses the system's colours; the others paint the window
/// themselves and always use dark mode. Changing it rebuilds the window's views (see
/// `InnerPlayerApp`), so views can read `Theme.current` directly.
enum Theme: String, CaseIterable, Identifiable {
    case graphite, midnight, aubergine

    static let defaultsKey = "theme"
    static var current: Theme {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(Theme.init) ?? .graphite
    }

    var id: String { rawValue }

    var name: String {
        switch self {
        case .graphite: "Graphite"
        case .midnight: "Midnight"
        case .aubergine: "Aubergine"
        }
    }

    var deckA: Color {
        switch self {
        case .graphite: .blue
        case .midnight: Color(hex: 0x22D3EE)
        case .aubergine: Color(hex: 0xA78BFA)
        }
    }

    var deckB: Color {
        switch self {
        case .graphite: .orange
        case .midnight: Color(hex: 0xF472B6)
        case .aubergine: Color(hex: 0xFBBF24)
        }
    }

    /// Window background; nil = system.
    var window: Color? {
        switch self {
        case .graphite: nil
        case .midnight: Color(hex: 0x0F1424)
        case .aubergine: Color(hex: 0x1A1220)
        }
    }

    /// Deck row and icon bar; nil = system bar material.
    var bar: Color? {
        switch self {
        case .graphite: nil
        case .midnight: Color(hex: 0x161D33)
        case .aubergine: Color(hex: 0x24182D)
        }
    }

    /// Folder / playlist panes; nil = system sidebar.
    var sidebar: Color? {
        switch self {
        case .graphite: nil
        case .midnight: Color(hex: 0x121A2E)
        case .aubergine: Color(hex: 0x1E1526)
        }
    }

    var colorScheme: ColorScheme? { self == .graphite ? nil : .dark }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

extension View {
    /// The theme's bar colour, or the system bar material.
    @ViewBuilder func themeBar() -> some View {
        if let bar = Theme.current.bar { background(bar) } else { background(.bar) }
    }

    /// A list or table on the theme's colour (no change for Graphite).
    @ViewBuilder func themeListBackground(_ color: Color?) -> some View {
        if let color { scrollContentBackground(.hidden).background(color) } else { self }
    }

    @ViewBuilder func themeWindowBackground() -> some View {
        if let window = Theme.current.window { background(window) } else { self }
    }
}

// MARK: - Beat pulse

/// Which beat of the bar a deck is on, for the beat dots and the flash on each beat. Its own
/// object: it changes twice a second, and only the deck's letter badge observes it.
@MainActor
final class BeatPulse: ObservableObject {
    /// 1…4 (position in the bar), 0 when the track has no beatgrid.
    @Published private(set) var beatInBar = 0
    /// Goes up by one at every new beat while playing (the badge flashes on each change).
    @Published private(set) var flashes = 0
    private var lastIndex: Int?

    func update(beat: (index: Int, number: Int)?, isPlaying: Bool) {
        guard let beat else {
            if beatInBar != 0 { beatInBar = 0 }
            lastIndex = nil
            return
        }
        let number = (beat.number - 1) % 4 + 1
        if beatInBar != number { beatInBar = number }
        if beat.index != lastIndex {
            // Only count beats reached by playing, not by seeking while stopped.
            if isPlaying, let last = lastIndex, beat.index == last + 1 { flashes += 1 }
            lastIndex = beat.index
        }
    }
}

/// Deck letter with the beat dots under it; flashes a ring on each beat (stronger on the downbeat).
struct DeckLetterBadge: View {
    let name: String
    let color: Color
    @ObservedObject var pulse: BeatPulse
    @State private var flash: Double = 0

    var body: some View {
        VStack(spacing: 4) {
            Text(name)
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(color, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(color, lineWidth: 2)
                        .padding(-4)
                        .opacity(flash)
                )
            HStack(spacing: 2.5) {
                ForEach(1...4, id: \.self) { i in
                    Circle()
                        .fill(i == pulse.beatInBar ? color : Color.secondary.opacity(0.35))
                        .frame(width: 3.5, height: 3.5)
                }
            }
            .opacity(pulse.beatInBar == 0 ? 0 : 1)
        }
        .onChange(of: pulse.flashes) {
            flash = pulse.beatInBar == 1 ? 0.9 : 0.35
            withAnimation(.easeOut(duration: 0.3)) { flash = 0 }
        }
    }
}
