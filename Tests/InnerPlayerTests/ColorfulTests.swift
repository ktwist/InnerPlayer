import AppKit
import SwiftUI
import Testing
@testable import InnerPlayer

@Suite("Key colours")
struct KeyColourTests {
    @Test(arguments: [
        ("Am", "8A"), ("A minor", "8A"), ("C", "8B"), ("C major", "8B"), ("Em", "9A"), ("Abm", "1A"),
        ("G#m", "1A"), ("F#", "2B"), ("Gb", "2B"), ("B", "1B"), ("E", "12B"), ("Dbm", "12A"),
        ("C#m", "12A"), ("Ebmin", "2A"), ("Bbm", "3A"), ("8A", "8A"), ("08B", "8B"), ("12a", "12A"),
        ("1m", "8A"), ("1d", "8B"), ("6m", "1A"),
    ])
    func parsesToCamelot(raw: String, code: String) {
        #expect(CamelotKey.parse(raw)?.code == code)
    }

    @Test(arguments: ["", "13A", "0B", "H", "Am7", "unknown"])
    func rejectsNonKeys(raw: String) {
        #expect(CamelotKey.parse(raw) == nil)
    }

    @Test func everyKeyHasItsOwnColour() {
        var colours = Set<String>()
        for n in 1...12 {
            for minor in [true, false] {
                let c = NSColor(CamelotKey(number: n, minor: minor).color).usingColorSpace(.sRGB)!
                colours.insert(String(format: "%.3f %.3f %.3f", c.redComponent, c.greenComponent, c.blueComponent))
            }
        }
        #expect(colours.count == 24)
    }
}

@Suite("Album-art colour")
struct ArtColourTests {
    private func pixels(_ count: Int, _ rgb: (UInt8, UInt8, UInt8)) -> [UInt8] {
        Array((0..<count).flatMap { _ in [rgb.0, rgb.1, rgb.2, 255] })
    }

    @Test func picksTheDominantHue() throws {
        // Mostly red with some blue: red wins.
        let art = pixels(400, (220, 30, 30)) + pixels(176, (30, 30, 220))
        let c = try #require(ArtColor.accent(rgba: art)?.usingColorSpace(.sRGB))
        #expect(c.redComponent > 0.7 && c.blueComponent < 0.4)
    }

    @Test func greyCoverHasNoTint() {
        #expect(ArtColor.accent(rgba: pixels(576, (128, 128, 128))) == nil)
        #expect(ArtColor.accent(rgba: pixels(576, (5, 5, 5))) == nil)
    }

    @Test func tintIsBrightEnough() throws {
        let c = try #require(ArtColor.accent(rgba: pixels(576, (60, 20, 90)))?.usingColorSpace(.sRGB))
        #expect(c.brightnessComponent >= 0.75)
    }
}

@MainActor
@Suite("Level meter")
struct LevelMeterTests {
    @Test func scaleCoversMinus48To0dB() {
        #expect(LevelMeter.scale(1) == 1)
        #expect(LevelMeter.scale(0) == 0)
        #expect(abs(LevelMeter.scale(pow(10, -24.0 / 20)) - 0.5) < 1e-4)
        #expect(LevelMeter.scale(pow(10, -60.0 / 20)) == 0)
    }

    @Test func risesAtOnceFallsSlowlyAndHoldsPeak() {
        let meter = LevelMeter()
        meter.box.record(1)
        meter.update(dt: 1.0 / 30)
        #expect(meter.level == 1 && meter.peak == 1)

        meter.update(dt: 0.4)  // silence: falls about halfway in 0.4 s
        #expect(meter.level > 0.4 && meter.level < 0.6)
        #expect(meter.peak == 1)  // still holding

        for _ in 0..<60 { meter.update(dt: 1.0 / 30) }
        #expect(meter.level == 0)
        #expect(meter.peak < 1)
    }

    @Test func holdsLevelBetweenAudioDeliveries() {
        let meter = LevelMeter()
        meter.box.record(0.5)
        meter.update(dt: 1.0 / 30)
        let level = meter.level
        meter.update(dt: 1.0 / 30)  // no new audio yet (the tap delivers ~every 100 ms)
        meter.update(dt: 1.0 / 30)
        #expect(meter.level == level)
        meter.update(dt: 0.2)  // gap too long: the audio stopped, fall back
        #expect(meter.level < level)
    }
}

@Suite("List info, BPM colour, Rekordbox colours")
struct ListInfoTests {
    @Test func rekordboxValuesWinTagsFillGaps() {
        let tags = TrackAnalysis(bpm: 120, key: "Am", beatgrid: nil)
        #expect(ListInfo(key: "8B", bpm: 124, colorID: 3).filled(from: tags) == ListInfo(key: "8B", bpm: 124, colorID: 3))
        #expect(ListInfo(key: nil, bpm: 124, colorID: nil).filled(from: tags) == ListInfo(key: "Am", bpm: 124, colorID: nil))
        #expect(ListInfo().filled(from: tags) == ListInfo(key: "Am", bpm: 120, colorID: nil))
    }

    @Test func bpmColourRunsBlueToRed() {
        func hue(_ bpm: Double) -> CGFloat { NSColor(bpmColor(bpm)).usingColorSpace(.sRGB)!.hueComponent }
        #expect(hue(100) == hue(110))  // clamped below
        #expect(hue(140) == hue(150))  // clamped above
        #expect(hue(110) > hue(125) && hue(125) > hue(139))
        #expect(hue(140) < 0.02 || hue(140) > 0.98)  // red
    }

    @Test func rekordboxColourIDs() {
        #expect(RekordboxColor.name(1) == "Pink")
        #expect(RekordboxColor.name(8) == "Purple")
        #expect(RekordboxColor.color(0) == nil && RekordboxColor.color(9) == nil && RekordboxColor.color(nil) == nil)
    }
}

@Suite("Themes")
struct ThemeTests {
    @Test func everyThemeHasDistinctDeckColours() {
        for theme in Theme.allCases { #expect(theme.deckA != theme.deckB) }
    }

    @Test func graphiteUsesSystemColours() {
        #expect(Theme.graphite.window == nil && Theme.graphite.bar == nil && Theme.graphite.sidebar == nil)
        #expect(Theme.graphite.colorScheme == nil)
        for theme in Theme.allCases where theme != .graphite {
            #expect(theme.window != nil && theme.bar != nil && theme.sidebar != nil)
            #expect(theme.colorScheme == .dark)
        }
    }

    @Test func hexColour() {
        let c = NSColor(Color(hex: 0x22D3EE)).usingColorSpace(.sRGB)!
        #expect(abs(c.redComponent - 0x22 / 255.0) < 0.002 && abs(c.blueComponent - 0xEE / 255.0) < 0.002)
    }
}

@MainActor
@Suite("Beat pulse")
struct BeatPulseTests {
    @Test func beatAtTimeFindsPositionInBar() throws {
        let grid = makeGrid(bpm: 120, start: 0.1, count: 16)  // beats every 0.5 s from 0.1
        #expect(grid.beat(at: 0.05) == nil)  // before the first beat
        let first = try #require(grid.beat(at: 0.1))
        #expect(first.index == 0)
        let later = try #require(grid.beat(at: 1.35))  // 0.1 + 2.5 → beat index 2
        #expect(later.index == 2)
        #expect(later.number == 3)
    }

    @Test func flashesOnlyOnPlayedBeats() {
        let pulse = BeatPulse()
        pulse.update(beat: (0, 1), isPlaying: true)
        #expect(pulse.beatInBar == 1 && pulse.flashes == 0)  // first reading isn't a new beat
        pulse.update(beat: (0, 1), isPlaying: true)
        #expect(pulse.flashes == 0)
        pulse.update(beat: (1, 2), isPlaying: true)
        #expect(pulse.beatInBar == 2 && pulse.flashes == 1)
        pulse.update(beat: (9, 2), isPlaying: false)  // seek while stopped: no flash
        #expect(pulse.flashes == 1)
        pulse.update(beat: (20, 1), isPlaying: true)  // jump while playing: no flash
        #expect(pulse.flashes == 1)
        pulse.update(beat: nil, isPlaying: true)
        #expect(pulse.beatInBar == 0)
    }
}

@Suite("HiFi volume knob")
struct HiFiKnobTests {
    @Test func ticksLightUpWithTheValue() {
        let n = HiFiKnob.tickCount
        #expect(HiFiKnob.litTicks(0) == 1)        // the scale's start always shows
        #expect(HiFiKnob.litTicks(1) == n)
        #expect(HiFiKnob.litTicks(0.5) == (n - 1) / 2 + 1)
        #expect(HiFiKnob.litTicks(2) == n && HiFiKnob.litTicks(-1) == 1)  // clamped
    }
}
