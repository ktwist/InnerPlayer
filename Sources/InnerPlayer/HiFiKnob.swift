import SwiftUI

/// Large volume knob in the style of a HiFi amplifier, drawn like the app's other knobs (plain
/// control-coloured cap, line pointer) inside a 270° ring of fine ticks that light up (in `color`)
/// to the current value.
/// Same handling as `RotaryKnob`: drag up / down, scroll, double-click for the default.
struct HiFiKnob: View {
    @Binding var value: Float
    var defaultValue: Float = 0.9
    var color: Color = .accentColor
    /// Outer size, ticks included.
    var size: CGFloat = 126
    let help: String
    @State private var dragStart: Float?

    static let tickCount = 41
    /// Points of vertical drag for the full range.
    private let dragRange: CGFloat = 220

    /// Ticks lit for `value` (the first one is always lit, so "off" still shows where the scale starts).
    static func litTicks(_ value: Float, count: Int = tickCount) -> Int {
        max(1, Int((Float(count - 1) * max(0, min(1, value))).rounded()) + 1)
    }

    private var tickLength: CGFloat { size * 0.045 }
    private var capRadius: CGFloat { size / 2 - tickLength * Self.majorTickScale - size * 0.07 }
    /// Every 5th tick is a longer, bolder major tick.
    static let majorTickScale: CGFloat = 1.7

    var body: some View {
        ZStack {
            ticks
            cap
            pointer
            scaleLabels
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let start = dragStart ?? value
                    dragStart = start
                    value = max(0, min(1, start + Float(-drag.translation.height / dragRange)))
                }
                .onEnded { _ in dragStart = nil }
        )
        .simultaneousGesture(TapGesture(count: 2).onEnded { value = defaultValue })
        .onScrollWheel { _, dy in value = max(0, min(1, value + Float(dy / 250))) }
        .help("\(help): \(Int((value * 100).rounded()))% (drag or scroll up/down, double-click to reset)")
    }

    /// 7:30 → 4:30, clockwise, every 5th tick longer; lit ticks in the knob's colour.
    private var ticks: some View {
        Canvas { context, canvas in
            let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
            let outer = canvas.width / 2
            let lit = Self.litTicks(value)
            var on = Path(), off = Path(), onMajor = Path(), offMajor = Path()
            for i in 0..<Self.tickCount {
                let angle = Angle.degrees(135 + 270 * Double(i) / Double(Self.tickCount - 1)).radians
                let isMajor = i % 5 == 0
                let length = tickLength * (isMajor ? Self.majorTickScale : 1)
                let r0 = outer - length, r1 = outer
                let p0 = CGPoint(x: center.x + r0 * cos(angle), y: center.y + r0 * sin(angle))
                let p1 = CGPoint(x: center.x + r1 * cos(angle), y: center.y + r1 * sin(angle))
                var path = Path()
                path.move(to: p0); path.addLine(to: p1)
                switch (i < lit, isMajor) {
                case (true, true): onMajor.addPath(path)
                case (true, false): on.addPath(path)
                case (false, true): offMajor.addPath(path)
                case (false, false): off.addPath(path)
                }
            }
            let minor = StrokeStyle(lineWidth: 1, lineCap: .round), major = StrokeStyle(lineWidth: 1.8, lineCap: .round)
            context.stroke(off, with: .color(.secondary.opacity(0.25)), style: minor)
            context.stroke(offMajor, with: .color(.secondary.opacity(0.5)), style: major)
            // Soft glow under the lit ticks.
            context.drawLayer { glow in
                glow.addFilter(.blur(radius: 2.5))
                glow.stroke(on, with: .color(color.opacity(0.5)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                glow.stroke(onMajor, with: .color(color.opacity(0.6)), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            }
            context.stroke(on, with: .color(color), style: minor)
            context.stroke(onMajor, with: .color(color), style: major)
        }
    }

    /// Soft, neumorphic cap in the app's control colour: a raised bezel lit from the top left
    /// (light edge up-left, soft shadow down-right), a dark groove with a thin rim in the knob's
    /// colour, and a top disc with a subtle conical sheen (fixed, like a reflection, so it
    /// doesn't turn with the knob).
    private var cap: some View {
        let bezel = capRadius * 2, top = capRadius * 2 * Self.topScale
        let control = Color(nsColor: .controlColor)
        // The theme's window colour (black for Graphite) for the disc's shading.
        let shade = Theme.current.window ?? .black
        return ZStack {
            // Bezel.
            Circle()
                .fill(control)
                .overlay(Circle().fill(LinearGradient(colors: [.white.opacity(0.16), .black.opacity(0.35)],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing)))
                .overlay(Circle().strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.3), .white.opacity(0), .black.opacity(0.4)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1))
                .frame(width: bezel, height: bezel)
                // Light from the top left at 45°, like the Player deck.
                .shadow(color: .black.opacity(0.55), radius: 7, x: 4, y: 4)
                .shadow(color: .white.opacity(0.06), radius: 4, x: -3, y: -3)
            // Groove.
            Circle()
                .fill(.black.opacity(0.55))
                .frame(width: top + 5, height: top + 5)
                .blur(radius: 0.8)
            // Top disc.
            Circle()
                .fill(control)
                .overlay(Circle().fill(shade.opacity(0.35)))
                // Sheen in the theme's colours: faint deck-colour highlights, window-colour shadows.
                .overlay(Circle().fill(AngularGradient(
                    colors: [color.opacity(0.07), shade.opacity(0.22), color.opacity(0.07),
                             shade.opacity(0.22), color.opacity(0.07)],
                    center: .center, angle: .degrees(-45))))
                .overlay(Circle().fill(RadialGradient(colors: [.clear, shade.opacity(0.25)],
                                                      center: .center, startRadius: 0, endRadius: top / 2)))
                .overlay(Circle().strokeBorder(color.opacity(0.7), lineWidth: 0.75))
                .frame(width: top, height: top)
        }
    }

    /// Top disc radius as a fraction of the bezel's.
    static let topScale: CGFloat = 0.8

    /// A small glowing dot near the edge of the top disc.
    private var pointer: some View {
        let top = capRadius * Self.topScale
        let dot = max(4, size * 0.04)
        return Circle()
            .fill(color)
            .overlay(Circle().strokeBorder(.black.opacity(0.4), lineWidth: 0.5))
            .frame(width: dot, height: dot)
            .shadow(color: color.opacity(0.9), radius: 3)
            .offset(y: -(top - dot * 1.6))
            .rotationEffect(.degrees(-135 + 270 * Double(value)))
    }

    /// MIN / MAX under the ends of the scale.
    /// "VOL" in the gap at the bottom of the scale.
    private var scaleLabels: some View {
        Text("VOL")
            .font(.system(size: max(8, size * 0.065), weight: .bold, design: .rounded))
            .tracking(1)
            .foregroundStyle(.secondary)
            .offset(y: size * 0.45)
    }
}
