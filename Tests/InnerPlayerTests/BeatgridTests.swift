import Foundation
import Testing
@testable import InnerPlayer

@Suite("Beatgrid")
struct BeatgridTests {
    @Test func steadyGrid() {
        let grid = makeGrid(bpm: 120, start: 0.1)
        #expect(abs(grid.bpm(at: 10) - 120) < 1e-9)
        #expect(abs(grid.beatLength(at: 10) - 0.5) < 1e-9)
        #expect(abs(grid.phase(at: 0.1)) < 1e-9)
        #expect(abs(grid.phase(at: 0.35) - 0.5) < 1e-9)
        #expect(abs(grid.nearestBeat(to: 0.32) - 0.1) < 1e-9)
        #expect(abs(grid.nearestBeat(to: 0.36) - 0.6) < 1e-9)
    }

    @Test func fitRecoversSubMillisecondBeats() {
        // Rekordbox stores whole milliseconds; the fit should get back to the true grid.
        let bpm = 127.3
        let grid = makeGrid(bpm: bpm, start: 0.0234, count: 300, roundToMs: true)
        #expect(abs(grid.bpm(at: 30) - bpm) < 0.001)
        let trueBeat = 0.0234 + 200 * 60 / bpm
        #expect(abs(grid.nearestBeat(to: trueBeat + 0.05) - trueBeat) < 0.0001)  // < 0.1 ms
    }

    @Test func tempoChangeStartsNewSegment() {
        let a = (0..<8).map { 0.5 * Double($0) }            // 120 BPM
        let b = (1...8).map { 3.5 + 0.4 * Double($0) }      // 150 BPM
        let grid = Beatgrid(times: a + b, beatNumbers: (0..<16).map { $0 % 4 + 1 },
                            bpms: Array(repeating: 120, count: 8) + Array(repeating: 150, count: 8))
        #expect(abs(grid.bpm(at: 1) - 120) < 1e-6)
        #expect(abs(grid.bpm(at: 5) - 150) < 1e-6)
        #expect(abs(grid.bpm(at: -1) - 120) < 1e-6)  // before the grid: first segment
    }

    @Test func beatsInRangeMarkDownbeats() {
        let grid = makeGrid(bpm: 120, start: 0)
        let beats = grid.beats(from: 0, to: 2.1)
        #expect(beats.count == 5)
        #expect(beats.map(\.isDownbeat) == [true, false, false, false, true])
    }

    @Test func emptyGridIsSafe() {
        let grid = Beatgrid(times: [], beatNumbers: [], bpms: [])
        #expect(grid.isEmpty)
        #expect(grid.phase(at: 3) == 0)
        #expect(grid.nearestBeat(to: 3) == 3)
    }

    @Test func readsANLZFile() throws {
        let dir = TempDir()
        let file = dir.url.appendingPathComponent("ANLZ0000.DAT")
        let beats = (0..<64).map { k in (number: k % 4 + 1, bpm: 124.0, ms: 50 + Int((Double(k) * 60_000 / 124).rounded())) }
        try makeANLZ(beats: beats).write(to: file)
        let grid = try #require(Beatgrid.load(anlz: file))
        #expect(grid.times.count == 64)
        #expect(grid.beatNumbers.prefix(5) == [1, 2, 3, 4, 1])
        #expect(abs(grid.bpm(at: 10) - 124) < 0.01)
        #expect(grid.times.first == 0.05)
    }

    @Test func rejectsNonANLZFiles() throws {
        let dir = TempDir()
        let file = dir.url.appendingPathComponent("bad.DAT")
        try Data(repeating: 7, count: 100).write(to: file)
        #expect(Beatgrid.load(anlz: file) == nil)
        #expect(Beatgrid.load(anlz: dir.url.appendingPathComponent("missing.DAT")) == nil)
    }
}
