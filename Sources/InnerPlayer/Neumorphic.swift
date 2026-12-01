import SwiftUI

// Soft "neumorphic" controls for Player mode: surfaces shaped only by light (top left) and shadow
// (bottom right), recessed wells, and a glow only on what's active. Monochrome: the accent is the
// primary label colour (white in dark mode, black in light mode). Mockup: tool/mockups/player_deck_svg.py.

/// Shading strengths for the current colour scheme (light mode needs a stronger highlight, a softer shadow).
struct NeuShades {
    let highlight: Double, shadow: Double, edgeLight: Double, edgeDark: Double, well: Double

    init(_ scheme: ColorScheme) {
        if scheme == .dark {
            (highlight, shadow, edgeLight, edgeDark, well) = (0.06, 0.55, 0.14, 0.35, 0.4)
        } else {
            (highlight, shadow, edgeLight, edgeDark, well) = (0.7, 0.18, 0.9, 0.12, 0.08)
        }
    }
}

/// The colour neumorphic surfaces are made of: the theme's deck-row colour (system bar colour for Graphite).
var neuSurface: Color { Theme.current.bar ?? Color(nsColor: .windowBackgroundColor) }

/// Gradient end points for a light falling at 45° from the top left on a `size` rectangle (corner to
/// corner along the 45° axis, whatever the aspect ratio; plain topLeading → bottomTrailing would be flatter
/// on wide shapes).
func diagonal45(_ size: CGSize) -> (start: UnitPoint, end: UnitPoint) {
    guard size.width > 0, size.height > 0 else { return (.topLeading, .bottomTrailing) }
    let reach = (size.width + size.height) / 4
    return (UnitPoint(x: 0.5 - reach / size.width, y: 0.5 - reach / size.height),
            UnitPoint(x: 0.5 + reach / size.width, y: 0.5 + reach / size.height))
}

/// A gradient along the 45° light axis of the shape it fills.
struct Diagonal45<S: InsettableShape>: View {
    let shape: S
    let colors: [Color]
    var lineWidth: CGFloat? = nil

    var body: some View {
        GeometryReader { geo in
            let (start, end) = diagonal45(geo.size)
            let gradient = LinearGradient(colors: colors, startPoint: start, endPoint: end)
            if let lineWidth {
                shape.strokeBorder(gradient, lineWidth: lineWidth)
            } else {
                shape.fill(gradient)
            }
        }
    }
}

/// Raised: lit edge up-left, soft shadow down-right, light at 45°.
struct NeuRaised: ViewModifier {
    var cornerRadius: CGFloat
    /// 0…1: how far it stands out.
    var depth: Double = 1
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let s = NeuShades(scheme)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let d = 4 * depth
        return content.background(
            shape
                .fill(neuSurface)
                .overlay(Diagonal45(shape: shape, colors: [.white.opacity(s.highlight), .black.opacity(s.highlight)]))
                .overlay(Diagonal45(shape: shape, colors: [.white.opacity(s.edgeLight), .white.opacity(0), .black.opacity(s.edgeDark)],
                                    lineWidth: 1))
                .shadow(color: .black.opacity(s.shadow * depth), radius: 1.6 * d, x: d, y: d)
                .shadow(color: .white.opacity(s.highlight * depth), radius: 1.2 * d, x: -0.75 * d, y: -0.75 * d)
        )
    }
}

/// Recessed: shaded on the top-left edges, lit on the bottom-right ones (light at 45°).
struct NeuInset<S: InsettableShape>: ViewModifier {
    var shape: S
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let s = NeuShades(scheme)
        return content.background(
            Diagonal45(shape: shape, colors: [.black.opacity(s.well), .black.opacity(s.well * 0.55)])
                .overlay(Diagonal45(shape: shape, colors: [.black.opacity(s.edgeDark + 0.15), .black.opacity(0.05),
                                                           .white.opacity(s.edgeLight * 0.6)],
                                    lineWidth: 1))
        )
    }
}

extension View {
    func neuRaised(cornerRadius: CGFloat, depth: Double = 1) -> some View {
        modifier(NeuRaised(cornerRadius: cornerRadius, depth: depth))
    }

    func neuInset(cornerRadius: CGFloat) -> some View {
        modifier(NeuInset(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)))
    }

    func neuInset<S: InsettableShape>(_ shape: S) -> some View { modifier(NeuInset(shape: shape)) }
}

/// Transport bar: one raised bar of buttons; a lit button looks pressed in, with a glowing icon.
struct NeuTransport: View {
    struct Item: Identifiable {
        let id: String
        let systemImage: String
        var width: CGFloat = 60
        var isLit = false
        var isEnabled = true
        var help: String
        var shortcut: KeyboardShortcut? = nil
        let action: () -> Void
    }

    let items: [Item]
    var height: CGFloat = 36
    var cornerRadius: CGFloat = 7

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Rectangle().fill(Color.primary.opacity(0.08)).frame(width: 1, height: height * 0.5)
                }
                Button(action: item.action) {
                    Image(systemName: item.systemImage)
                        .font(.system(size: height * 0.4, weight: .bold))
                        .foregroundStyle(item.isLit ? Color.primary : Color.secondary)
                        .shadow(color: item.isLit ? .primary.opacity(0.8) : .clear, radius: 4)
                        .frame(width: item.width, height: height - 6)
                        .background {
                            if item.isLit { Color.clear.neuInset(cornerRadius: cornerRadius - 2) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(NeuPressStyle())
                .disabled(!item.isEnabled)
                .opacity(item.isEnabled ? 1 : 0.4)
                .help(item.help)
                .keyboardShortcut(item.shortcut)
            }
        }
        .padding(3)
        .neuRaised(cornerRadius: cornerRadius, depth: 0.7)
    }
}

/// Pressed buttons sink in slightly.
struct NeuPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .brightness(configuration.isPressed ? -0.05 : 0)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// Current position / total length, monospaced (observes the playhead, so it redraws on its own).
struct TimeReadout: View {
    @ObservedObject var deck: Deck
    @ObservedObject var playhead: Playhead

    var body: some View {
        let position = playhead.position
        HStack(spacing: 6) {
            Text(formatTime(position)).foregroundStyle(.primary)
            Text("/").foregroundStyle(.tertiary)
            Text(formatTime(deck.duration)).foregroundStyle(.secondary)
        }
        .font(.system(size: 15, weight: .medium, design: .monospaced))
        .help("Current / total")
    }
}
