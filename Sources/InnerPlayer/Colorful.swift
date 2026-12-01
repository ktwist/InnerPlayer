import Accelerate
import AppKit
import AVFoundation
import SwiftUI
import os

// MARK: - Musical key → Camelot wheel colour

/// A key on the Camelot wheel: 1…12, A = minor, B = major. Neighbouring numbers (and the same
/// number A ↔ B) mix well, so the colours run round the wheel: similar colours, compatible keys.
struct CamelotKey: Hashable {
    let number: Int
    let minor: Bool

    var code: String { "\(number)\(minor ? "A" : "B")" }

    /// Reads Camelot ("8A", "08A"), Open Key ("1m", "1d") and musical names ("Am", "F#m",
    /// "Db", "C major", "Ebmin", "A minor").
    static func parse(_ raw: String) -> CamelotKey? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        guard let first = s.first else { return nil }

        if first.isNumber {
            let digits = s.prefix(while: \.isNumber)
            let rest = s.dropFirst(digits.count).trimmingCharacters(in: .whitespaces).lowercased()
            guard let n = Int(digits), (1...12).contains(n) else { return nil }
            switch rest {
            case "a": return CamelotKey(number: n, minor: true)
            case "b": return CamelotKey(number: n, minor: false)
            // Open Key: 1m = Am = 8A, 1d = C = 8B.
            case "m": return CamelotKey(number: (n + 6) % 12 + 1, minor: true)
            case "d": return CamelotKey(number: (n + 6) % 12 + 1, minor: false)
            default: return nil
            }
        }

        let notes: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        guard let base = notes[Character(first.uppercased())] else { return nil }
        var pc = base
        var rest = Substring(s.dropFirst())
        if let accidental = rest.first {
            if accidental == "#" || accidental == "♯" { pc += 1; rest = rest.dropFirst() }
            else if accidental == "b" || accidental == "♭" { pc -= 1; rest = rest.dropFirst() }
        }
        let mode = rest.trimmingCharacters(in: .whitespaces).lowercased()
        let minor: Bool
        switch mode {
        case "", "maj", "major": minor = false
        case "m", "min", "minor", "mi": minor = true
        default: return nil
        }
        pc = (pc % 12 + 12) % 12
        // One step round the wheel = a fifth (7 semitones). C major = 8B, A minor = 8A.
        let offset = minor ? 9 : 0
        let steps = ((pc - offset) * 7 % 12 + 12) % 12
        return CamelotKey(number: (steps + 7) % 12 + 1, minor: minor)
    }

    /// Hue walks round the colour wheel with the key; minor keys a bit deeper, major lighter.
    var color: Color {
        let hue = (Double(number - 1) / 12 + 0.42).truncatingRemainder(dividingBy: 1)
        return Color(hue: hue, saturation: minor ? 0.72 : 0.5, brightness: minor ? 0.92 : 1)
    }
}

/// A key as a small coloured pill ("8A"), or the plain text when it can't be read as a key.
struct KeyPill: View {
    let key: String
    var font: Font = .caption2.weight(.bold)

    var body: some View {
        if let camelot = CamelotKey.parse(key) {
            Text(camelot.code)
                .font(font.monospacedDigit())
                .foregroundStyle(.black.opacity(0.8))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(camelot.color, in: Capsule())
                .help(key == camelot.code ? key : "\(key) (\(camelot.code))")
        } else {
            Text(key)
                .font(font)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(.quaternary, in: Capsule())
        }
    }
}

/// Key, BPM and Rekordbox colour tag of a file, for the track list.
struct ListInfo: Equatable, Sendable {
    var key: String?
    var bpm: Double?
    /// Rekordbox colour tag 1…8 (pink, red, orange, yellow, green, aqua, blue, purple).
    var colorID: Int?

    /// Rekordbox's values first; the file's tags fill what Rekordbox doesn't have.
    func filled(from tags: TrackAnalysis) -> ListInfo {
        ListInfo(key: key ?? tags.key, bpm: bpm ?? tags.bpm, colorID: colorID)
    }
}

/// Rekordbox's track colours, by ColorID (djmdColor).
enum RekordboxColor {
    static let names = ["Pink", "Red", "Orange", "Yellow", "Green", "Aqua", "Blue", "Purple"]
    static let colors: [Color] = [
        Color(red: 1, green: 0.36, blue: 0.78), Color(red: 1, green: 0.23, blue: 0.19),
        Color(red: 1, green: 0.58, blue: 0), Color(red: 1, green: 0.84, blue: 0.04),
        Color(red: 0.2, green: 0.78, blue: 0.35), Color(red: 0.19, green: 0.84, blue: 0.88),
        Color(red: 0.04, green: 0.52, blue: 1), Color(red: 0.69, green: 0.32, blue: 0.87),
    ]
    static func color(_ id: Int?) -> Color? {
        guard let id, (1...8).contains(id) else { return nil }
        return colors[id - 1]
    }
    static func name(_ id: Int?) -> String? {
        guard let id, (1...8).contains(id) else { return nil }
        return names[id - 1]
    }
}

/// Tempo as a colour: cool blue at 110 BPM and below, through green and yellow, to red at 140+.
func bpmColor(_ bpm: Double) -> Color {
    let t = max(0, min(1, (bpm - 110) / 30))
    return Color(hue: 0.58 * (1 - t), saturation: 0.6, brightness: 1)
}

/// Key / BPM / colour tag for track-list rows: Rekordbox's analysis first (read for the whole
/// collection at once), then the file's tags. Kept off LibraryModel like `Thumbnails`.
@MainActor
final class TrackInfoStore: ObservableObject {
    static let shared = TrackInfoStore()

    @Published private(set) var version = 0

    private var cache: [URL: ListInfo] = [:]
    private var inFlight: [URL: Task<ListInfo, Never>] = [:]
    private var rekordbox: Task<[String: ListInfo], Never>?

    func cached(_ url: URL) -> ListInfo? { cache[url] }

    func info(for url: URL) async -> ListInfo {
        if let known = cache[url] { return known }
        if let task = inFlight[url] { return await task.value }
        let library = rekordboxInfo()
        let task = Task<ListInfo, Never> {
            let fromRekordbox = await library.value[url.path.precomposedStringWithCanonicalMapping] ?? ListInfo()
            guard fromRekordbox.key == nil || fromRekordbox.bpm == nil else { return fromRekordbox }
            let tags = await Task.detached(priority: .utility) { await Metadata.tempoAndKey(for: url) }.value
            return fromRekordbox.filled(from: tags)
        }
        inFlight[url] = task
        let info = await task.value
        inFlight[url] = nil
        cache[url] = info
        return info
    }

    /// Goes up as `preload` fills the cache, so sorting and matching by BPM / key update.
    @Published private(set) var preloaded = 0
    private var preloadTask: Task<Void, Never>?

    /// Reads key / BPM for a whole list (needed to sort or match by them, not just the rows on
    /// screen). Rekordbox tracks are instant; tag reads run 8 at a time.
    func preload(_ urls: [URL]) {
        let missing = Array(Set(urls.filter { cache[$0] == nil }))
        guard !missing.isEmpty else { return }
        preloadTask?.cancel()
        preloadTask = Task { [weak self] in
            await withTaskGroup(of: Void.self) { group in
                var next = 0
                func addNext() {
                    guard next < missing.count else { return }
                    let url = missing[next]
                    next += 1
                    group.addTask { _ = await self?.info(for: url) }
                }
                for _ in 0..<8 { addNext() }
                var done = 0
                while await group.next() != nil {
                    if Task.isCancelled { group.cancelAll(); return }
                    done += 1
                    if done % 100 == 0 { self?.preloaded += 1 }
                    addNext()
                }
            }
            guard !Task.isCancelled else { return }
            self?.preloaded += 1
        }
    }

    /// The file's tags were rewritten.
    func invalidate(_ url: URL) {
        cache[url] = nil
        version += 1
    }

    /// A new Rekordbox snapshot was read.
    func rekordboxChanged() {
        rekordbox = nil
        cache.removeAll()
        version += 1
    }

    private func rekordboxInfo() -> Task<[String: ListInfo], Never> {
        if let rekordbox { return rekordbox }
        let task = Task.detached(priority: .utility) { RekordboxLibrary.listInfoByPath() }
        rekordbox = task
        return task
    }
}

/// Loads a row's `ListInfo` (shared by the key, BPM and colour-tag cells).
private struct ListInfoLoader: ViewModifier {
    let track: Track
    @Binding var info: ListInfo?
    @ObservedObject private var store = TrackInfoStore.shared

    func body(content: Content) -> some View {
        content.task(id: "\(track.url.path)#\(store.version)") {
            if let entry = store.cached(track.url) {
                info = entry
                return
            }
            info = nil
            guard !track.isMissing else { return }
            try? await Task.sleep(for: .milliseconds(60))  // skip rows that only flash past
            guard !Task.isCancelled else { return }
            let loaded = await store.info(for: track.url)
            guard !Task.isCancelled else { return }
            info = loaded
        }
    }
}

/// Key column cell.
struct TrackKeyCell: View {
    let track: Track
    @State private var info: ListInfo?

    var body: some View {
        Group {
            if let key = info?.key { KeyPill(key: key) } else { Color.clear }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(ListInfoLoader(track: track, info: $info))
    }
}

/// BPM column cell, tinted by tempo.
struct TrackBPMCell: View {
    let track: Track
    @State private var info: ListInfo?

    var body: some View {
        Group {
            if let bpm = info?.bpm {
                Text(String(format: "%.2f", bpm))
                    .monospacedDigit()
                    .fontWeight(.medium)
                    .foregroundStyle(bpmColor(bpm))
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(ListInfoLoader(track: track, info: $info))
    }
}

/// Key pill and tinted BPM together (grid tiles).
struct TrackKeyBPMBadge: View {
    let track: Track
    @State private var info: ListInfo?

    var body: some View {
        HStack(spacing: 4) {
            if let key = info?.key { KeyPill(key: key) }
            if let bpm = info?.bpm {
                Text(String(format: "%.1f", bpm))
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundStyle(bpmColor(bpm))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.black.opacity(0.55), in: Capsule())
            }
        }
        .modifier(ListInfoLoader(track: track, info: $info))
    }
}

/// Rekordbox colour tag as a thin stripe at the row's left edge.
struct TrackColorStripe: View {
    let track: Track
    @State private var info: ListInfo?

    var body: some View {
        Capsule()
            .fill(RekordboxColor.color(info?.colorID) ?? .clear)
            .frame(width: 3, height: 18)
            .help(RekordboxColor.name(info?.colorID).map { "Rekordbox colour: \($0)" } ?? "")
            .modifier(ListInfoLoader(track: track, info: $info))
    }
}

extension RekordboxLibrary {
    /// Key, BPM and colour tag of every track in the collection, by file path (precomposed Unicode).
    nonisolated static func listInfoByPath() -> [String: ListInfo] {
        guard let db = try? database() else { return [:] }
        var result: [String: ListInfo] = [:]
        try? db.query(
            """
            SELECT c.FolderPath, k.ScaleName, c.BPM, c.ColorID
            FROM djmdContent c LEFT JOIN djmdKey k ON k.ID = c.KeyID
            WHERE c.rb_local_deleted = 0
            """
        ) { r in
            let key = r.string(1), bpm = Double(r.int(2)) / 100, color = Int(r.int(3))
            result[r.string(0).precomposedStringWithCanonicalMapping] = ListInfo(
                key: key.isEmpty ? nil : key, bpm: bpm > 0 ? bpm : nil, colorID: color > 0 ? color : nil)
        }
        return result
    }
}

// MARK: - Album-art colour

enum ArtColor {
    /// The cover's most prominent colourful hue, brightened to work as a tint, or nil for
    /// black-and-white / very dull covers.
    nonisolated static func accent(of image: NSImage) -> NSColor? {
        let side = 24
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        return accent(rgba: pixels)
    }

    /// Hue histogram (12 buckets) weighted by saturation × brightness; the winning bucket's
    /// weighted average colour.
    nonisolated static func accent(rgba pixels: [UInt8]) -> NSColor? {
        var weight = [Double](repeating: 0, count: 12)
        var sums = [(r: Double, g: Double, b: Double)](repeating: (0, 0, 0), count: 12)
        var total = 0.0
        for i in stride(from: 0, to: pixels.count - 3, by: 4) {
            let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
            let maxC = max(r, g, b), minC = min(r, g, b)
            guard maxC > 0.12 else { continue }
            let sat = (maxC - minC) / maxC
            let w = sat * sat * maxC
            guard w > 0.02 else { continue }
            let hue = NSColor(srgbRed: r, green: g, blue: b, alpha: 1).hueComponent
            let bucket = min(11, Int(hue * 12))
            weight[bucket] += w
            sums[bucket].r += r * w; sums[bucket].g += g * w; sums[bucket].b += b * w
            total += w
        }
        // Enough colourful pixels to call it a colour (else a grey cover gets a random tint).
        guard total > 8, let best = weight.indices.max(by: { weight[$0] < weight[$1] }) else { return nil }
        let w = weight[best]
        let avg = NSColor(srgbRed: sums[best].r / w, green: sums[best].g / w, blue: sums[best].b / w, alpha: 1)
        return NSColor(hue: avg.hueComponent,
                       saturation: max(0.55, min(0.9, avg.saturationComponent)),
                       brightness: max(0.75, min(0.95, avg.brightnessComponent)),
                       alpha: 1)
    }
}

// MARK: - Channel level meter

/// Loudest sample since the last read, written from the audio tap, read on the main thread.
final class PeakBox: Sendable {
    private let lock = OSAllocatedUnfairLock<Float?>(initialState: nil)
    func record(_ peak: Float) { lock.withLock { $0 = max($0 ?? 0, peak) } }
    /// nil when no audio arrived since the last call.
    func take() -> Float? { lock.withLock { let v = $0; $0 = nil; return v } }
}

/// One channel's level (after EQ, before the fader, like a club mixer). Its own object so the
/// 30 Hz updates only redraw the meter.
@MainActor
final class LevelMeter: ObservableObject {
    /// 0…1 on the meter's scale (−48 dB … 0 dB).
    @Published private(set) var level: Float = 0
    /// Peak-hold marker, same scale.
    @Published private(set) var peak: Float = 0
    let box = PeakBox()
    private var holdTime: Double = 0
    /// Seconds since audio last arrived. The tap delivers ~every 100 ms (macOS ignores the
    /// requested buffer size) while the meter updates every 33 ms, so the level is held between
    /// deliveries instead of sagging and flickering.
    private var sinceData: Double = 0
    static let dataGap = 0.15

    nonisolated static let floorDB: Float = -48
    nonisolated static func scale(_ amplitude: Float) -> Float {
        guard amplitude > 0 else { return 0 }
        return max(0, min(1, (20 * log10(amplitude) - floorDB) / -floorDB))
    }

    /// Rises at once, falls back over ~0.8 s; the peak marker holds for 1 s, then falls.
    func update(dt: Double) {
        let next: Float
        if let peak = box.take() {
            next = max(Self.scale(peak), level - Float((sinceData + dt) / 0.8))
            sinceData = 0
        } else {
            sinceData += dt
            next = sinceData < Self.dataGap ? level : max(0, level - Float(dt / 0.8))
        }
        var nextPeak = peak
        if next >= peak {
            nextPeak = next
            holdTime = 0
        } else {
            holdTime += dt
            if holdTime > 1 { nextPeak = max(next, peak - Float(dt / 1.5)) }
        }
        let rounded = max(0, next), roundedPeak = max(0, nextPeak)
        if abs(rounded - level) > 0.002 || (rounded == 0 && level != 0) { level = rounded }
        if abs(roundedPeak - peak) > 0.002 || (roundedPeak == 0 && peak != 0) { peak = roundedPeak }
    }

    /// Measures `node`'s output: peak into `box`, and for the VU meter the RMS of short slices
    /// (loudest channel) into `rms` (a node takes only one tap). Not on the main actor: the tap runs on
    /// an audio thread.
    nonisolated static func install(on node: AVAudioNode, box: PeakBox, rms: RMSQueue? = nil) {
        node.installTap(onBus: 0, bufferSize: 512, format: nil) { @Sendable buffer, _ in
            guard let data = buffer.floatChannelData else { return }
            let frames = Int(buffer.frameLength), channels = Int(buffer.format.channelCount)
            var loudest: Float = 0
            for ch in 0..<channels {
                var m: Float = 0
                vDSP_maxmgv(data[ch], 1, &m, vDSP_Length(frames))
                loudest = max(loudest, m)
            }
            box.record(loudest)
            // macOS delivers ~100 ms per call whatever the requested size: slice it so the needle sees
            // each kick, not one average per delivery.
            guard let rms, frames > 0 else { return }
            let slice = RMSQueue.sliceFrames
            var values: [Float] = []
            values.reserveCapacity(frames / slice + 1)
            for start in stride(from: 0, to: frames, by: slice) {
                let count = vDSP_Length(min(slice, frames - start))
                var level: Float = 0
                for ch in 0..<channels {
                    var r: Float = 0
                    vDSP_rmsqv(data[ch] + start, 1, &r, count)
                    level = max(level, r)
                }
                values.append(level)
            }
            rms.push(values, sliceSeconds: Double(slice) / buffer.format.sampleRate)
        }
    }
}

/// Segmented LED-style meter: green up to −12 dB, yellow to −3 dB, red above.
struct LevelMeterView: View {
    @ObservedObject var meter: LevelMeter
    var height: CGFloat = 80

    static let segments = 16

    static func segmentColor(_ index: Int) -> Color {
        let db = LevelMeter.floorDB * (1 - (Float(index) + 1) / Float(segments))
        if db > -3 { return Color(red: 1, green: 0.27, blue: 0.23) }
        if db > -12 { return Color(red: 1, green: 0.82, blue: 0.2) }
        return Color(red: 0.2, green: 0.85, blue: 0.4)
    }

    var body: some View {
        Canvas { context, size in
            let n = Self.segments
            let gap: CGFloat = 1
            let h = (size.height - gap * CGFloat(n - 1)) / CGFloat(n)
            let lit = Int((meter.level * Float(n)).rounded())
            let peakIndex = Int((meter.peak * Float(n)).rounded()) - 1
            for i in 0..<n {
                let y = size.height - CGFloat(i + 1) * h - CGFloat(i) * gap
                let rect = CGRect(x: 0, y: y, width: size.width, height: h)
                let on = i < lit || (i == peakIndex && i >= 0)
                context.fill(Path(roundedRect: rect, cornerRadius: 1),
                             with: .color(Self.segmentColor(i).opacity(on ? 1 : 0.13)))
            }
        }
        .frame(width: 4, height: height)
        .help("Channel level (after EQ, before the fader)")
    }
}
