import AppKit
import AVFoundation
import CryptoKit
import SwiftUI

/// One deck: a file player → time-stretch (tempo with key lock) → channel volume.
@MainActor
final class Deck: ObservableObject, Identifiable {
    let id: Int
    var name: String { id == 0 ? "A" : "B" }

    @Published private(set) var track: Track?
    /// The folder or playlist the track was loaded from.
    @Published private(set) var source: Source?
    @Published private(set) var artwork: NSImage? {
        didSet { artColor = artwork.flatMap(ArtColor.accent).map { Color(nsColor: $0) } }
    }
    /// The cover's main colour, used to tint the deck (nil: no art or a colourless cover).
    @Published private(set) var artColor: Color?
    @Published private(set) var isPlaying = false
    @Published private(set) var duration: Double = 0
    /// Playback position in seconds of the file (not affected by tempo). Deliberately not
    /// @Published: it changes 30× a second, so only views that need it observe `playhead`.
    private(set) var position: Double = 0 {
        didSet { if playhead.position != position { playhead.position = position } }
    }
    let playhead = Playhead()
    @Published private(set) var cuePoint: Double = 0
    /// Tempo change as a fraction: 0.02 = +2 %.
    @Published private(set) var tempo: Double = 0
    @Published var tempoRange: Double = 0.08
    @Published var keyLock = true { didSet { applyRate() } }
    @Published var isSynced = false
    /// Channel fader and EQ live in `strip` (their own object) so moving them only redraws the mixer.
    let strip = ChannelStrip()
    /// Channel level after EQ, before the fader (updated by the engine's tick).
    let meter = LevelMeter()
    /// Average level for the Player-mode VU meter (same tap as `meter`).
    let vu = VUMeter()
    /// Beat in the bar, for the deck badge.
    let pulse = BeatPulse()
    var volume: Float {
        get { strip.volume }
        set { strip.volume = newValue }
    }
    /// 3-band EQ knob positions, 0…1 with 0.5 = flat (see `eqGain`).
    var eqLow: Float {
        get { strip.eqLow }
        set { strip.eqLow = newValue }
    }
    /// LOW knob position before a kill (V / M), restored by the next press.
    private var lowBeforeKill: Float?

    @Published private(set) var analysis = TrackAnalysis()
    @Published private(set) var waveform: WaveformData?
    /// Pre-rendered pieces of the waveform for the scrolling strip.
    private(set) var tiles: WaveformTiles?
    @Published private(set) var overview: WaveformData?
    /// Changes whenever `overview` does, so the overview drawing can skip unchanged redraws.
    @Published private(set) var overviewID = UUID()
    @Published private(set) var loadError: String?

    let player = AVAudioPlayerNode()
    let timePitch = AVAudioUnitTimePitch()
    /// Low shelf 150 Hz, mid bell 1 kHz, high shelf 3 kHz for the EQ knobs.
    let eq = AVAudioUnitEQ(numberOfBands: 3)
    let channel = AVAudioMixerNode()

    var onMixChange: (() -> Void)?
    /// Called when playback reaches the end of the track.
    var onFinished: (() -> Void)?
    var onTempoChange: (() -> Void)?

    private weak var engine: AVAudioEngine?
    private var file: AVAudioFile?
    private var sampleRate: Double = 44_100
    private var segmentStart: AVAudioFramePosition = 0
    private var generation = 0
    private var bend: Double = 0
    /// Skip phase-lock measurements until the time-stretcher has settled after a start or seek.
    private var settleHost: UInt64 = 0
    var isNudging = false
    /// Seconds of track still to be added (+) or held back (−) by jogging the waveform while
    /// playing; worked off smoothly by the engine as a short speed change.
    var jogOffset: Double = 0
    var bendAmount: Double { bend }
    var isSettled: Bool { mach_absolute_time() >= settleHost }
    private var loadTask: Task<Void, Never>?

    init(id: Int, engine: AVAudioEngine) {
        self.id = id
        self.engine = engine
        engine.attach(player)
        engine.attach(timePitch)
        engine.attach(eq)
        engine.attach(channel)
        eq.bands[0].filterType = .lowShelf
        eq.bands[0].frequency = 150
        eq.bands[1].filterType = .parametric
        eq.bands[1].frequency = 1000
        eq.bands[1].bandwidth = 2
        eq.bands[2].filterType = .highShelf
        eq.bands[2].frequency = 3000
        for band in eq.bands { band.bypass = false }
        applyEQ()
        strip.onVolumeChange = { [weak self] in self?.onMixChange?() }
        strip.onEQChange = { [weak self] in self?.applyEQ() }
        engine.connect(timePitch, to: eq, format: nil)
        engine.connect(eq, to: channel, format: nil)
        engine.connect(channel, to: engine.mainMixerNode, format: nil)
        LevelMeter.install(on: eq, box: meter.box, rms: vu.queue)
    }

    /// Knob position → gain: center 0 dB, right up to +6 dB, left down to −40 dB (almost silent).
    nonisolated static func eqGain(_ knob: Float) -> Float {
        knob >= 0.5 ? (knob - 0.5) / 0.5 * 6 : -(0.5 - knob) / 0.5 * 40
    }

    private func applyEQ() {
        eq.bands[0].gain = Self.eqGain(strip.eqLow)
        eq.bands[1].gain = Self.eqGain(strip.eqMid)
        eq.bands[2].gain = Self.eqGain(strip.eqHigh)
    }

    /// V / M keys: turn the LOW knob fully down; the next press puts it back where it was.
    func toggleLowKill() {
        if let previous = lowBeforeKill, eqLow == 0 {
            eqLow = previous
            lowBeforeKill = nil
        } else {
            lowBeforeKill = eqLow
            eqLow = 0
        }
    }

    // MARK: Derived values

    var rate: Double { 1 + tempo }
    /// Actual playback speed right now, including nudges and phase-lock corrections.
    var speed: Double { rate * (1 + bend) }
    var originalBPM: Double? {
        if let grid = analysis.beatgrid { return grid.bpm(at: position) }
        return analysis.bpm
    }
    var currentBPM: Double? { originalBPM.map { $0 * rate } }
    var hasBeatgrid: Bool { analysis.beatgrid != nil }
    var isLoaded: Bool { file != nil }

    // MARK: Loading

    func load(_ track: Track, from source: Source?) {
        guard let engine else { return }
        stopPlayer()
        loadTask?.cancel()
        loadError = nil
        do {
            let file = try AVAudioFile(forReading: track.url)
            self.file = file
            sampleRate = file.processingFormat.sampleRate
            engine.disconnectNodeOutput(player)
            // Always stereo: the time-stretcher rejects mono (and the app crashed on mono files);
            // the player up- or down-mixes the file to this format.
            let stereo = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
            engine.connect(player, to: timePitch, format: stereo)
            duration = Double(file.length) / sampleRate
        } catch {
            file = nil
            duration = 0
            loadError = "Can't play this file."
        }
        self.track = track
        self.source = source
        artwork = nil
        waveform = nil
        tiles = nil
        overview = nil
        overviewID = UUID()
        analysis = TrackAnalysis()
        position = 0
        cuePoint = 0
        segmentStart = 0
        schedule(from: 0)

        let url = track.url
        loadTask = Task { [weak self] in
            async let info = Metadata.info(for: url)
            async let art = Metadata.artwork(for: url)
            async let rb = Task.detached { RekordboxLibrary.analysis(forPath: url.path) }.value
            async let tags = Metadata.tempoAndKey(for: url)
            async let wave = Task.detached { Waveform.cachedOrAnalyze(url) }.value

            let (i, image, rekordbox, tagged) = await (info, art, rb, tags)
            guard let self, !Task.isCancelled, self.track?.url == url else { return }
            var updated = track
            if let t = i.title, !t.isEmpty { updated.title = t }
            if let a = i.artist { updated.artist = a }
            if let a = i.album { updated.album = a }
            self.track = updated
            self.artwork = image
            self.analysis = TrackAnalysis(
                bpm: rekordbox?.bpm ?? tagged.bpm,
                key: rekordbox?.key ?? tagged.key,
                beatgrid: rekordbox?.beatgrid)
            self.onTempoChange?()

            let w = await wave
            guard !Task.isCancelled, self.track?.url == url else { return }
            self.tiles = w.map { WaveformTiles(data: $0) }
            self.waveform = w
            self.overview = w?.overview(bins: 700)
            self.overviewID = UUID()
        }
    }

    /// Waits until tags, artwork, BPM and waveform for the loaded track are in (for tests).
    func waitUntilLoaded() async {
        await loadTask?.value
    }

    /// Sets BPM, key and beatgrid directly (tests; tracks without Rekordbox data).
    func setAnalysis(_ analysis: TrackAnalysis) {
        self.analysis = analysis
        onTempoChange?()
    }

    /// The loaded file was renamed or moved. The open file keeps playing; only the path changes.
    func fileMoved(to url: URL) {
        track = track?.moved(to: url)
    }

    /// Re-reads tags and artwork (e.g. after writing tags to the file).
    func refreshMetadata() {
        guard let track else { return }
        Task {
            async let info = Metadata.info(for: track.url)
            async let art = Metadata.artwork(for: track.url)
            let (i, image) = await (info, art)
            guard self.track?.url == track.url else { return }
            if let t = i.title, !t.isEmpty { self.track?.title = t }
            if let a = i.artist { self.track?.artist = a }
            if let a = i.album { self.track?.album = a }
            self.artwork = image
        }
    }

    // MARK: Transport

    func play(at time: AVAudioTime? = nil) {
        guard isLoaded, position < duration else { return }
        player.play(at: time)
        isPlaying = true
        let start = (time?.isHostTimeValid == true) ? time!.hostTime : mach_absolute_time()
        settleHost = start + AVAudioTime.hostTime(forSeconds: 0.3)
    }

    func pause() {
        guard isPlaying else { return }
        let now = currentPosition()
        stopPlayer()
        position = now
        segmentStart = frame(for: now)
        schedule(from: segmentStart)
    }

    func togglePlay() { isPlaying ? pause() : play() }

    /// CDJ-style cue: while playing, jump back to the cue point and stop;
    /// while stopped, set the cue point here (snapped to the nearest beat when `snap` is on).
    func cue(snap: Bool = false) {
        if isPlaying {
            pause()
            seek(to: cuePoint)
        } else {
            var target = position
            if snap, let grid = analysis.beatgrid {
                target = max(0, grid.nearestBeat(to: position))
                if abs(target - position) > 0.0001 { seek(to: target) }
            }
            cuePoint = target
        }
    }

    /// Moves the playhead. Keeps playing if it was playing.
    func seek(to seconds: Double, startAt time: AVAudioTime? = nil) {
        guard isLoaded else { return }
        let wasPlaying = isPlaying
        stopPlayer()
        let target = max(0, min(seconds, duration))
        segmentStart = frame(for: target)
        position = target
        schedule(from: segmentStart)
        if wasPlaying || time != nil { play(at: time) }
    }

    // MARK: Tempo

    func setTempo(_ value: Double) {
        tempo = value
        if abs(tempo) > tempoRange {
            tempoRange = [0.08, 0.16, 0.5].first { $0 >= abs(tempo) } ?? 0.5
        }
        applyRate()
        onTempoChange?()
    }

    /// Temporary speed change on top of the tempo (nudging and phase correction).
    func setBend(_ value: Double) {
        bend = value
        applyRate()
    }

    private func applyRate() {
        let r = max(0.25, rate * (1 + bend))
        timePitch.rate = Float(r)
        timePitch.pitch = keyLock ? 0 : Float(1200 * log2(r))
    }

    // MARK: Position

    /// Exact position now, extrapolated from the audio clock.
    func currentPosition(atHost host: UInt64 = mach_absolute_time()) -> Double {
        guard isPlaying,
              let renderTime = player.lastRenderTime, renderTime.isSampleTimeValid,
              let playerTime = player.playerTime(forNodeTime: renderTime) else { return position }
        var seconds = Double(segmentStart + playerTime.sampleTime) / sampleRate
        if renderTime.isHostTimeValid, host > renderTime.hostTime {
            let elapsed = AVAudioTime.seconds(forHostTime: host - renderTime.hostTime)
            seconds += elapsed * Double(timePitch.rate)
        }
        // Before a scheduled (quantized) start, stay at the start point.
        return min(max(Double(segmentStart) / sampleRate, seconds), duration)
    }

    func updatePosition() {
        guard isPlaying else { return }
        position = currentPosition()
    }

    // MARK: Private

    private func frame(for seconds: Double) -> AVAudioFramePosition {
        AVAudioFramePosition(seconds * sampleRate)
    }

    private func stopPlayer() {
        generation += 1
        player.stop()
        isPlaying = false
    }

    private func schedule(from start: AVAudioFramePosition) {
        guard let file, start < file.length else { return }
        let gen = generation
        player.scheduleSegment(
            file, startingFrame: start, frameCount: AVAudioFrameCount(file.length - start), at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == gen else { return }
                self.isPlaying = false
                self.position = self.duration
                self.onFinished?()
            }
        }
    }
}

/// A deck's channel fader and EQ knobs. Separate from `Deck` so dragging them (60+ updates a
/// second) only redraws the mixer, not the decks and scrolling waveforms.
@MainActor
final class ChannelStrip: ObservableObject {
    @Published var volume: Float = 1 { didSet { onVolumeChange?() } }
    /// EQ knob positions, 0…1 with 0.5 = flat (see `Deck.eqGain`).
    @Published var eqLow: Float = 0.5 { didSet { onEQChange?() } }
    @Published var eqMid: Float = 0.5 { didSet { onEQChange?() } }
    @Published var eqHigh: Float = 0.5 { didSet { onEQChange?() } }
    var onVolumeChange: (() -> Void)?
    var onEQChange: (() -> Void)?
}

/// The playhead position on its own, so frequent updates only redraw the views that show it.
@MainActor
final class Playhead: ObservableObject {
    @Published var position: Double = 0
}

/// The scrolling waveform, rendered once into image tiles (~14 s each) on first use, so each
/// animation frame only has to position a couple of images instead of redrawing thousands of bars.
@MainActor
final class WaveformTiles {
    static let pointsPerTile = 2048
    static let pixelsPerPoint = 2
    static let pixelHeight = 228  // sharp up to the 114 pt Player-mode strip on Retina

    let data: WaveformData
    private var cache: [Int: CGImage] = [:]

    init(data: WaveformData) { self.data = data }

    /// Seconds of audio in one tile.
    var tileDuration: Double { Double(Self.pointsPerTile) / data.resolution }

    func tile(_ index: Int) -> CGImage? {
        guard index >= 0, index * Self.pointsPerTile < data.count else { return nil }
        if let image = cache[index] { return image }
        guard let image = render(index) else { return nil }
        cache[index] = image
        // Keep only tiles near the one just used.
        for key in cache.keys where abs(key - index) > 2 { cache[key] = nil }
        return image
    }

    private func render(_ index: Int) -> CGImage? {
        let width = Self.pointsPerTile * Self.pixelsPerPoint, height = Self.pixelHeight
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let mid = CGFloat(height) / 2
        let first = index * Self.pointsPerTile
        let last = min(data.count, first + Self.pointsPerTile)
        let column = CGFloat(Self.pixelsPerPoint)
        let bands: [([Float], CGColor, CGFloat)] = [
            (data.low, CGColor(srgbRed: 0.18, green: 0.45, blue: 1.0, alpha: 1), 1.0),
            (data.mid, CGColor(srgbRed: 1.0, green: 0.62, blue: 0.18, alpha: 0.9), 0.7),
            (data.high, CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.85), 0.4),
        ]
        for (values, color, scale) in bands {
            context.setFillColor(color)
            for i in first..<last {
                let half = max(0.5, CGFloat(values[i]) * (mid - 1) * scale)
                context.fill(CGRect(x: CGFloat(i - first) * column, y: mid - half, width: column, height: half * 2))
            }
        }
        return context.makeImage()
    }
}

// MARK: - Waveform analysis

/// Bass / mid / high levels across a track, for the colored waveforms.
struct WaveformData: Sendable {
    /// Points per second of audio.
    let resolution: Double
    let low: [Float]
    let mid: [Float]
    let high: [Float]

    var count: Int { low.count }

    /// Downsamples to `bins` points (peak of each range) for the overview.
    func overview(bins: Int) -> WaveformData {
        guard count > 0, bins > 0 else { return self }
        var l = [Float](repeating: 0, count: bins), m = l, h = l
        for i in 0..<count {
            let b = min(bins - 1, i * bins / count)
            l[b] = max(l[b], low[i]); m[b] = max(m[b], mid[i]); h[b] = max(h[b], high[i])
        }
        return WaveformData(resolution: resolution * Double(bins) / Double(count), low: l, mid: m, high: h)
    }
}

enum Waveform {
    static let resolution = 150.0

    // MARK: Disk cache
    // Decoding the audio is ~85 % of the analysis time, so results are cached in
    // ~/Library/Caches/InnerPlayer/waveforms, one small file per track (levels stored as bytes,
    // ~200 KB for 7 minutes). The cache key includes the file's size and modification date, so an
    // edited or retagged file is analyzed again.

    /// Tests point this at a temporary folder.
    nonisolated(unsafe) static var cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("InnerPlayer/waveforms", isDirectory: true)
    private static let magic: [UInt8] = Array("IPW1".utf8)

    static func cachedOrAnalyze(_ url: URL) -> WaveformData? {
        let cacheFile = cacheURL(for: url)
        if let cacheFile, let cached = load(cacheFile) { return cached }
        guard let data = analyze(url) else { return nil }
        if let cacheFile { save(data, to: cacheFile) }
        return data
    }

    static func cacheURL(for url: URL) -> URL? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
              let size = values.fileSize, let modified = values.contentModificationDate else { return nil }
        let key = "\(url.path)|\(size)|\(modified.timeIntervalSince1970)"
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return cacheDir.appendingPathComponent(digest + ".wave")
    }

    static func save(_ w: WaveformData, to file: URL) {
        var bytes = magic
        withUnsafeBytes(of: w.resolution.bitPattern.littleEndian) { bytes += $0 }
        withUnsafeBytes(of: UInt32(w.count).littleEndian) { bytes += $0 }
        for band in [w.low, w.mid, w.high] {
            bytes += band.map { UInt8(max(0, min(255, ($0 * 255).rounded()))) }
        }
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try? Data(bytes).write(to: file, options: .atomic)
    }

    static func load(_ file: URL) -> WaveformData? {
        guard let data = try? Data(contentsOf: file), data.count >= 16 else { return nil }
        let bytes = [UInt8](data)
        guard Array(bytes[0..<4]) == magic else { return nil }
        var bits: UInt64 = 0
        for i in 0..<8 { bits |= UInt64(bytes[4 + i]) << (8 * UInt64(i)) }
        var count = 0
        for i in 0..<4 { count |= Int(bytes[12 + i]) << (8 * i) }
        guard count > 0, bytes.count == 16 + 3 * count else { return nil }
        func band(_ n: Int) -> [Float] {
            bytes[(16 + n * count)..<(16 + (n + 1) * count)].map { Float($0) / 255 }
        }
        return WaveformData(resolution: Double(bitPattern: bits), low: band(0), mid: band(1), high: band(2))
    }

    /// Splits the audio into bass (< 200 Hz), mids and highs (> 2.5 kHz) with simple filters
    /// and records each band's peak level 150 times a second.
    static func analyze(_ url: URL) -> WaveformData? {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return nil }
        let format = file.processingFormat
        let sampleRate = Float(format.sampleRate)
        let channelCount = Int(format.channelCount)
        let chunk: AVAudioFrameCount = 65_536
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { return nil }

        var lowPass = Biquad.lowPass(200, sampleRate)
        var midHigh = Biquad.highPass(200, sampleRate)
        var midLow = Biquad.lowPass(2500, sampleRate)
        var highPass = Biquad.highPass(2500, sampleRate)

        let window = max(1, Int(format.sampleRate / resolution))
        let points = Int(file.length) / window + 1
        var low = [Float](repeating: 0, count: points), mid = low, high = low
        var frameIndex = 0

        while file.framePosition < file.length {
            do { try file.read(into: buffer, frameCount: chunk) } catch { break }
            guard let channels = buffer.floatChannelData else { break }
            let count = Int(buffer.frameLength)
            if count == 0 { break }
            for i in 0..<count {
                var x: Float = 0
                for c in 0..<channelCount { x += channels[c][i] }
                x /= Float(channelCount)
                let p = (frameIndex + i) / window
                let l = abs(lowPass.process(x))
                let m = abs(midLow.process(midHigh.process(x)))
                let h = abs(highPass.process(x))
                if l > low[p] { low[p] = l }
                if m > mid[p] { mid[p] = m }
                if h > high[p] { high[p] = h }
            }
            frameIndex += count
        }
        // Each band scaled to its own loudest point, so quiet highs still show.
        func normalize(_ a: [Float]) -> [Float] {
            let top = a.max() ?? 0
            return top > 0 ? a.map { $0 / top } : a
        }
        return WaveformData(resolution: resolution, low: normalize(low), mid: normalize(mid), high: normalize(high))
    }
}

/// Standard second-order filter (RBJ audio EQ cookbook).
struct Biquad {
    var b0: Float, b1: Float, b2: Float, a1: Float, a2: Float
    var z1: Float = 0, z2: Float = 0

    static func lowPass(_ frequency: Float, _ sampleRate: Float, q: Float = 0.707) -> Biquad {
        let w = 2 * Float.pi * frequency / sampleRate, c = cos(w), alpha = sin(w) / (2 * q), a0 = 1 + alpha
        return Biquad(b0: (1 - c) / 2 / a0, b1: (1 - c) / a0, b2: (1 - c) / 2 / a0,
                      a1: -2 * c / a0, a2: (1 - alpha) / a0)
    }

    static func highPass(_ frequency: Float, _ sampleRate: Float, q: Float = 0.707) -> Biquad {
        let w = 2 * Float.pi * frequency / sampleRate, c = cos(w), alpha = sin(w) / (2 * q), a0 = 1 + alpha
        return Biquad(b0: (1 + c) / 2 / a0, b1: -(1 + c) / a0, b2: (1 + c) / 2 / a0,
                      a1: -2 * c / a0, a2: (1 - alpha) / a0)
    }

    mutating func process(_ x: Float) -> Float {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
}
