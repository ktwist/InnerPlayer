import AVFoundation
import Foundation
import Testing
@testable import InnerPlayer

/// Runs the real audio engine at zero volume with silent WAVs and synthetic beatgrids.
/// Serialized: the decks share the audio hardware and the waveform cache setting.
@MainActor
@Suite("Deck engine", .serialized)
final class EngineTests {
    let dir = TempDir()
    let engine = DeckEngine()

    init() {
        Waveform.cacheDir = dir.url.appendingPathComponent("waveforms")
        engine.masterVolume = 0
        engine.djMode = true
        engine.quantize = true
        engine.crossfader = 0
    }

    private var a: Deck { engine.decks[0] }
    private var b: Deck { engine.decks[1] }

    /// Loads a silent track onto a deck with a steady grid at `bpm` (or just a BPM, no grid).
    private func load(_ deck: Deck, bpm: Double?, grid: Bool = true, seconds: Double = 60) async {
        let url = dir.wav("deck\(deck.name)-\(UUID().uuidString).wav", seconds: seconds)
        engine.load(Track(url: url), from: nil, into: deck)
        await deck.waitUntilLoaded()
        if let bpm {
            deck.setAnalysis(TrackAnalysis(bpm: bpm, key: nil, beatgrid: grid ? makeGrid(bpm: bpm, count: 200) : nil))
        }
        #expect(deck.isLoaded)
    }

    // MARK: Level meter

    @Test func meterShowsChannelLevelBeforeFader() async throws {
        let url = dir.tone("tone.wav", seconds: 5, amplitude: 0.5)
        engine.load(Track(url: url), from: nil, into: a)
        await a.waitUntilLoaded()
        a.volume = 0  // the meter reads before the fader
        engine.togglePlay(a)
        try await Task.sleep(for: .milliseconds(400))
        a.meter.update(dt: 1.0 / 30)
        engine.togglePlay(a)
        // 0.5 ≈ −6 dB → 0.875 on the meter.
        #expect(a.meter.level > 0.8 && a.meter.level < 0.95, "level \(a.meter.level)")
    }

    // MARK: Sync

    @Test func syncMatchesTempo() async {
        await load(a, bpm: 124)
        await load(b, bpm: 128)
        engine.toggleSync(b)
        #expect(b.isSynced)
        #expect(abs(b.currentBPM! - 124) < 1e-9)
        #expect(abs(b.tempo - (124.0 / 128 - 1)) < 1e-9)

        // The synced deck follows the other deck's tempo changes.
        a.setTempo(0.02)
        #expect(abs(b.currentBPM! - 124 * 1.02) < 1e-9)

        engine.toggleSync(b)
        #expect(!b.isSynced)
        a.setTempo(0)
        #expect(abs(b.currentBPM! - 124 * 1.02) < 1e-9)  // no longer follows
    }

    @Test func syncTakesOverFromOtherDeck() async {
        await load(a, bpm: 124)
        await load(b, bpm: 128)
        engine.toggleSync(b)
        engine.toggleSync(a)
        #expect(a.isSynced)
        #expect(!b.isSynced)
    }

    @Test func syncNeedsBPMOnBothDecks() async {
        await load(a, bpm: nil)
        await load(b, bpm: 128)
        engine.toggleSync(b)
        #expect(!b.isSynced)
    }

    @Test func syncWorksFromTagBPMWithoutGrid() async {
        await load(a, bpm: 120, grid: false)
        await load(b, bpm: 125, grid: false)
        engine.toggleSync(b)
        #expect(abs(b.currentBPM! - 120) < 1e-9)
    }

    @Test func largeTempoWidensRange() async {
        await load(a, bpm: 90)
        await load(b, bpm: 128)
        engine.toggleSync(b)  // −29.7 %
        #expect(b.tempoRange == 0.5)
    }

    /// The real thing: both decks playing, B synced, phase lock running at 30 Hz.
    /// README promises ~0.2 ms; allow 1 ms for measurement noise. Needs real-time scheduling, so it's
    /// skipped on CI machines (shared virtual Macs miss the 1 ms budget); run it locally.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CI"] == nil, "Real-time timing; skipped on CI"))
    func phaseLockHoldsBeatsTogether() async throws {
        await load(a, bpm: 124)
        await load(b, bpm: 128)
        a.seek(to: 10)
        engine.togglePlay(a)
        try await Task.sleep(for: .seconds(0.3))
        engine.toggleSync(b)
        b.seek(to: 20.123)  // deliberately off the beat
        engine.togglePlay(b)  // quantized: waits for A's beat
        try await Task.sleep(for: .seconds(1.5))  // start + settle

        let gridA = try #require(a.analysis.beatgrid), gridB = try #require(b.analysis.beatgrid)
        var worst = 0.0
        for _ in 0..<40 {
            try await Task.sleep(for: .seconds(0.05))
            let now = mach_absolute_time()
            let pa = a.currentPosition(atHost: now), pb = b.currentPosition(atHost: now)
            var diff = gridA.phase(at: pa) - gridB.phase(at: pb)
            diff -= diff.rounded()
            worst = max(worst, abs(diff * gridB.beatLength(at: pb)))
        }
        a.pause()
        b.pause()
        #expect(a.isPlaying == false)
        #expect(worst < 0.001, "worst beat offset \(worst * 1000) ms")
    }

    // MARK: Transport

    @Test func quantizedCueSnapsToBeat() async {
        await load(a, bpm: 120)  // beats at 0.1 + k × 0.5
        a.seek(to: 10.33)
        engine.cue(a)
        #expect(abs(a.cuePoint - 10.1) < 1e-9)
        #expect(abs(a.position - 10.1) < 1e-9)

        engine.quantize = false
        a.seek(to: 10.33)
        engine.cue(a)
        #expect(abs(a.cuePoint - 10.33) < 1e-9)
    }

    @Test func quantizedJumpWhileStoppedLandsOnBeat() async {
        await load(a, bpm: 120)
        engine.jump(a, to: 5.27)
        #expect(abs(a.position - 5.1) < 1e-9)
    }

    @Test func playAndCueReturn() async throws {
        await load(a, bpm: 120)
        engine.quantize = false
        a.seek(to: 4)
        engine.cue(a)  // stopped: sets cue at 4
        engine.togglePlay(a)
        #expect(a.isPlaying)
        try await Task.sleep(for: .seconds(0.3))
        #expect(a.currentPosition() > 4.05)
        engine.cue(a)  // playing: back to cue and stop
        #expect(!a.isPlaying)
        #expect(abs(a.position - 4) < 1e-9)
    }

    @Test func seekClampsToTrack() async {
        await load(a, bpm: nil, seconds: 10)
        a.seek(to: -5)
        #expect(a.position == 0)
        a.seek(to: 99)
        #expect(abs(a.position - 10) < 0.001)
    }

    @Test func jogWhileStoppedMovesPlayhead() async {
        await load(a, bpm: nil)
        a.seek(to: 5)
        engine.jog(a, by: 0.25)
        #expect(abs(a.position - 5.25) < 1e-9)
        engine.jog(a, by: -1)
        #expect(abs(a.position - 4.25) < 1e-9)
    }

    @Test func jogWhilePlayingIsCappedAndWorkedOff() async throws {
        await load(a, bpm: nil)
        engine.togglePlay(a)
        engine.jog(a, by: 0.5)
        #expect(a.jogOffset == 0.018)  // at most 18 ms per jog
        try await Task.sleep(for: .seconds(0.8))
        #expect(a.jogOffset == 0)
        #expect(a.bendAmount == 0)
        a.pause()
    }

    @Test func nudgeBendsWhileHeld() async {
        await load(a, bpm: nil)
        engine.nudge(a, 1)
        #expect(a.bendAmount == 0.04)
        #expect(abs(a.speed - 1.04) < 1e-9)
        engine.endNudge(a)
        #expect(a.bendAmount == 0)
    }

    // MARK: Mixer

    @Test func crossfaderCurve() {
        a.volume = 1
        b.volume = 0.5
        engine.crossfader = 0
        #expect(a.channel.outputVolume == 1)
        #expect(b.channel.outputVolume == 0.5)
        engine.crossfader = -1
        #expect(a.channel.outputVolume == 1)
        #expect(b.channel.outputVolume < 1e-6)
        engine.crossfader = 1
        #expect(a.channel.outputVolume < 1e-6)
        engine.crossfader = 0.5
        #expect(abs(a.channel.outputVolume - Float(cos(Double.pi / 4))) < 1e-6)
        b.volume = 1
    }

    @Test func eqKnobsDriveFilters() {
        a.strip.eqHigh = 1
        a.strip.eqMid = 0.25
        #expect(a.eq.bands[2].gain == 6)
        #expect(a.eq.bands[1].gain == -20)
        a.strip.eqHigh = 0.5
        a.strip.eqMid = 0.5
    }

    @Test func lowKillTogglesAndRestores() {
        a.eqLow = 0.7
        a.toggleLowKill()
        #expect(a.eqLow == 0)
        #expect(a.eq.bands[0].gain == -40)
        a.toggleLowKill()
        #expect(a.eqLow == 0.7)
        // Turning the knob after a kill: the next press kills again instead of restoring.
        a.toggleLowKill()
        a.eqLow = 0.3
        a.toggleLowKill()
        #expect(a.eqLow == 0)
        a.toggleLowKill()
        #expect(a.eqLow == 0.3)
        a.eqLow = 0.5
    }

    // MARK: Modes

    @Test func playerModeUsesDeckAOnly() async {
        await load(b, bpm: 128)
        engine.togglePlay(b)
        #expect(b.isPlaying)
        engine.djMode = false
        #expect(!b.isPlaying)
        #expect(!engine.isEnabled(b))
        #expect(b.channel.outputVolume == 0)
        engine.togglePlay(b)
        #expect(!b.isPlaying)
        engine.toggleSync(b)
        #expect(!b.isSynced)
        engine.djMode = true
    }

    @Test func playerModeResetsTempo() async {
        await load(a, bpm: 124)
        a.setTempo(0.04)
        engine.djMode = false
        #expect(a.tempo == 0)  // no pitch fader in Player mode to undo it
        #expect(abs(a.currentBPM! - 124) < 1e-9)
        engine.djMode = true
    }

    @Test func playerModeTakesOverLoweredFader() {
        engine.masterVolume = 0.8
        a.volume = 0.5
        engine.djMode = false
        #expect(a.volume == 1)
        #expect(abs(engine.masterVolume - 0.4) < 1e-6)  // as loud as before: 0.8 × 0.5
        // Back to DJ mode: left as they are.
        engine.djMode = true
        #expect(a.volume == 1)
        #expect(abs(engine.masterVolume - 0.4) < 1e-6)
        engine.masterVolume = 0
    }

    @Test func playerModeKeepsMainWhenFaderAtMax() {
        engine.masterVolume = 0.7
        a.volume = 1
        engine.djMode = false
        #expect(engine.masterVolume == 0.7)
        #expect(a.volume == 1)
        engine.djMode = true
        engine.masterVolume = 0
    }

    @Test func playerModeQueueSkips() async throws {
        let urls = (1...3).map { dir.wav("q\($0).wav", seconds: 5) }
        let queue = urls.map { Track(url: $0) }
        engine.djMode = false
        engine.load(queue[0], from: nil, queue: queue)
        #expect(a.track?.url == urls[0])
        #expect(a.isPlaying)
        engine.next()
        #expect(a.track?.url == urls[1])
        engine.next()
        engine.next()  // at the end: stays on the last track
        #expect(a.track?.url == urls[2])
        a.pause()
        engine.djMode = true
    }

    // MARK: Files

    @Test func decksFollowMovedFiles() async {
        await load(a, bpm: nil)
        let old = a.track!.url
        let new = dir.url.appendingPathComponent("renamed.wav")
        engine.filesMoved([old: new])
        #expect(a.track?.url == new)
        // Folder moves too.
        let moved = URL(fileURLWithPath: "/Elsewhere")
        engine.filesMoved([dir.url: moved])
        #expect(a.track?.url.path == "/Elsewhere/renamed.wav")
    }

    @Test func onAirOnlyWhilePlaying() async {
        await load(a, bpm: nil)
        let url = a.track!.url
        #expect(!engine.isOnAir(url))
        engine.togglePlay(a)
        #expect(engine.isOnAir(url))
        #expect(engine.isOnAir(dir.url))  // its folder
        #expect(!engine.isOnAir(dir.url.appendingPathComponent("other.wav")))
        a.pause()
    }
}
