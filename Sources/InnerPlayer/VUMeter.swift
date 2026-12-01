import SwiftUI
import os

/// Short-slice RMS levels from the audio tap, played back in real time by the VU meter. The tap
/// delivers ~100 ms at once; consuming the slices at the pace they were recorded makes the needle
/// follow each beat (and lags the tap by about one delivery, roughly what the output latency adds).
final class RMSQueue: Sendable {
    /// ~11.6 ms at 44.1 kHz.
    static let sliceFrames = 512

    private struct State {
        var values: [Float] = []
        var sliceSeconds: Double = 512 / 44100
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    func push(_ values: [Float], sliceSeconds: Double) {
        state.withLock {
            $0.values.append(contentsOf: values)
            $0.sliceSeconds = sliceSeconds
            // Never fall more than ~0.4 s behind (e.g. after the UI stalled): drop the oldest.
            let limit = Int(0.4 / sliceSeconds)
            if $0.values.count > limit { $0.values.removeFirst($0.values.count - limit) }
        }
    }

    /// Removes up to `seconds` worth of slices (oldest first); returns them and the slice length.
    func take(seconds: Double) -> (values: [Float], sliceSeconds: Double) {
        state.withLock {
            let n = min($0.values.count, Int(seconds / $0.sliceSeconds))
            let taken = Array($0.values.prefix(n))
            $0.values.removeFirst(n)
            return (taken, $0.sliceSeconds)
        }
    }

    var bufferedSeconds: Double { state.withLock { Double($0.values.count) * $0.sliceSeconds } }
}

/// Analog VU meter for Player mode: average level (RMS) with a needle that moves like a real VU meter.
/// Fed by the channel tap (`LevelMeter.install`), updated by the engine's 30 Hz tick; its own object so
/// only the meter redraws.
@MainActor
final class VUMeter: ObservableObject {
    /// Needle deflection, 0 (rest) … 1 (+3 VU); slightly above 1 when pinned.
    @Published private(set) var needle: Float = 0
    /// Short-slice RMS from the audio tap.
    let queue = RMSQueue()
    private var target: Float = 0
    /// Playback time owed to the queue (seconds not yet covered by whole slices).
    private var owed: Double = 0
    /// Waiting for a delivery before playing slices back (so playback doesn't stutter between deliveries).
    private var buffering = true
    /// Exact needle position; `needle` publishes it only when the change is visible (fewer redraws).
    private var position: Float = 0
    private var sinceData: Double = 0

    /// dBFS RMS that reads 0 VU. Loud modern masters average around −8 … −12 dBFS, so they swing
    /// around 0 VU instead of pinning.
    nonisolated static let referenceDBFS: Float = -10
    /// Needle travel from end to end of the scale, degrees.
    nonisolated static let sweep: Double = 92
    /// Ballistics: time constant of the needle; a VU meter reaches 99 % of a step in 300 ms (≈ 4.6 τ).
    nonisolated static let tau: Double = 0.065

    /// VU reading for an RMS amplitude (0…1 full scale).
    nonisolated static func vu(rms: Float) -> Float {
        rms > 0 ? 20 * log10(rms) - referenceDBFS : -.infinity
    }

    /// Needle deflection for a VU reading: proportional to voltage, as on a real meter. The needle rests
    /// at 0 % (far left); −20 VU sits at 7 %, 0 VU (= 100 %) at 71 %, +3 VU at the end of the scale.
    nonisolated static func deflection(vu: Float) -> Float {
        guard vu.isFinite else { return 0 }
        return min(1.04, powf(10, vu / 20) / powf(10, 3 / 20))
    }

    /// Deflection for a percentage of 0 VU (the meter's lower scale: 0 … 100 %).
    nonisolated static func deflection(percent: Float) -> Float { percent / 100 / powf(10, 3 / 20) }

    /// Set by the view while it's on screen; a hidden meter doesn't update (the tap's slices are capped).
    var isShown = false

    func update(dt: Double) {
        guard isShown else { return }
        if buffering {
            // Start once about one delivery is queued; meanwhile the needle keeps its target.
            if queue.bufferedSeconds >= 0.09 { buffering = false; owed = 0 }
            sinceData += dt
        }
        if !buffering {
            owed += dt
            let (values, slice) = queue.take(seconds: owed)
            if values.isEmpty {
                sinceData += dt
                if queue.bufferedSeconds == 0 { buffering = true }
            } else {
                owed -= Double(values.count) * slice
                // RMS over the slices this frame covers.
                let power = values.reduce(0) { $0 + $1 * $1 } / Float(values.count)
                target = Self.deflection(vu: Self.vu(rms: power.squareRoot()))
                sinceData = 0
            }
        }
        // No audio for a while (stopped): fall back to rest.
        if sinceData > 0.25 { target = 0 }
        let k = Float(1 - exp(-dt / Self.tau))
        position += (target - position) * k
        if position < 0.001 { position = 0 }
        if abs(position - needle) > 0.0008 || (position == 0 && needle != 0) { needle = position }
    }
}

/// Classic VU meter layout in the Player's style (tool/mockups/player_vu_dark_svg.py, "dark-glow"):
/// recessed dark face with a faint glow, light ink, dB scale above a thick arc (red above 0 VU),
/// percentage scale below, big "VU", a light glowing needle pivoting under a raised cap. Light from the
/// top left at 45°.
struct VUMeterView: View {
    @ObservedObject var meter: VUMeter

    static let marks: [Float] = [-20, -10, -7, -5, -3, -2, -1, 0, 1, 2, 3]
    static let labels: [Float: String] = [-20: "-20", -10: "10", -7: "7", -5: "5", -3: "3", -1: "1", 0: "0",
                                          1: "1", 2: "2", 3: "+3"]
    // Dark face, light ink (the face is always dark, like the waveform well).
    static let ink = Color(white: 0.93)
    static let inkDim = Color(white: 0.6)
    static let red = Color(red: 1, green: 0.35, blue: 0.27)

    var body: some View {
        Canvas { context, size in
            // Pivot just below the face, hidden by the cap.
            let pivot = CGPoint(x: size.width / 2, y: size.height + 6)
            // Sized by height; the view is only as wide as the scale needs.
            let radius = size.height * 0.72
            func point(_ r: CGFloat, _ deflection: Float) -> CGPoint {
                let a = (Double(deflection) - 0.5) * VUMeter.sweep * .pi / 180
                return CGPoint(x: pivot.x + r * CGFloat(sin(a)), y: pivot.y - r * CGFloat(cos(a)))
            }
            func arc(_ from: Float, _ to: Float, _ r: CGFloat) -> Path {
                var p = Path()
                for i in 0...48 {
                    let d = from + (to - from) * Float(i) / 48
                    i == 0 ? p.move(to: point(r, d)) : p.addLine(to: point(r, d))
                }
                return p
            }
            func line(_ d: Float, _ r0: CGFloat, _ r1: CGFloat) -> Path {
                var p = Path()
                p.move(to: point(r0, d))
                p.addLine(to: point(r1, d))
                return p
            }
            let zero = VUMeter.deflection(vu: 0)
            let label = { (s: String, size: CGFloat, color: Color) in
                Text(s).font(.system(size: size, weight: .medium)).foregroundStyle(color)
            }

            // Arc: thin line on top, thick band under it (dark to 0 VU, red above).
            context.stroke(arc(0, 1, radius), with: .color(Self.ink), lineWidth: 1)
            context.stroke(arc(0, zero, radius - 4), with: .color(Self.ink), lineWidth: 4)
            context.stroke(arc(zero, 1, radius - 4), with: .color(Self.red), lineWidth: 4)

            // dB scale above the arc.
            for mark in Self.marks {
                let d = VUMeter.deflection(vu: mark)
                let color = mark > 0 ? Self.red : Self.ink
                let major = Self.labels[mark] != nil
                context.stroke(line(d, radius, radius + (major ? 9 : 6)), with: .color(color),
                               style: StrokeStyle(lineWidth: major ? 1.6 : 1.2))
                if let text = Self.labels[mark] {
                    context.draw(label(text, 11, color), at: point(radius + 17, d))
                }
            }
            // Percentage scale below the arc.
            for percent in stride(from: Float(0), through: 100, by: 10) {
                let d = VUMeter.deflection(percent: percent)
                let major = percent == 0 || percent == 50 || percent == 100
                context.stroke(line(d, radius - 6, radius - (major ? 11 : 9)), with: .color(Self.inkDim),
                               style: StrokeStyle(lineWidth: 1))
                if major {
                    context.draw(label(percent == 100 ? "100%" : String(Int(percent)), 8, Self.inkDim),
                                 at: point(radius - 19, d))
                }
            }
            context.draw(Text("VU").font(.system(size: 22, weight: .medium)).foregroundStyle(Self.ink),
                         at: CGPoint(x: pivot.x, y: pivot.y - radius * 0.45))

            // Needle: thin and light with a soft glow (the Player's "active" look), from under the cap to
            // just past the scale.
            var needle = Path()
            needle.move(to: point(10, meter.needle))
            needle.addLine(to: point(radius + 12, meter.needle))
            context.drawLayer { glow in
                glow.addFilter(.blur(radius: 2.5))
                glow.stroke(needle, with: .color(Self.ink.opacity(0.5)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            context.stroke(needle, with: .color(Self.ink), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))

            // The pivot sits under the frame's half-round bulge (VUFaceShape), which clips the needle's root.
        }
        // Faint glow low in the middle, a hint of a backlit meter.
        .background(
            RadialGradient(colors: [.white.opacity(0.13), .white.opacity(0)], center: UnitPoint(x: 0.5, y: 0.95),
                           startRadius: 0, endRadius: 130)
        )
        .clipShape(VUFaceShape())
        // Recessed like the waveform well (dark, shaded top left, 1 pt rim bottom right), with the rim
        // following round the frame's bulge over the pivot.
        .neuInset(VUFaceShape())
        .padding(10)
        .neuRaised(cornerRadius: 8, depth: 0.8)
        .help("Level (VU)")
        .onAppear { meter.isShown = true }
        .onDisappear { meter.isShown = false }
    }
}

/// The meter face: a rounded rectangle with a half-round notch at the bottom centre, where the frame
/// bulges up over the needle's pivot (part of the frame, not a separate cap).
struct VUFaceShape: InsettableShape {
    var cornerRadius: CGFloat = 4
    /// Bulge: a circle of this radius centred `pivotDrop` below the face's bottom edge.
    var notchRadius: CGFloat = 16
    var pivotDrop: CGFloat = 4
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        let radius = notchRadius + inset
        let center = CGPoint(x: rect.midX, y: rect.maxY + pivotDrop)
        // Where the circle meets the face's bottom edge.
        let dy = center.y - r.maxY
        let half = (max(0, radius * radius - dy * dy)).squareRoot()
        var face = Path(roundedRect: r, cornerRadius: max(0, cornerRadius - inset), style: .continuous)
        var notch = Path()
        notch.addArc(center: center, radius: radius, startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false)
        guard half > 0 else { return face }
        face = face.subtracting(notch)
        return face
    }

    func inset(by amount: CGFloat) -> VUFaceShape {
        var shape = self
        shape.inset += amount
        return shape
    }
}
