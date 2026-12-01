import Foundation
import Testing
@testable import InnerPlayer

@Suite("Small helpers")
struct ModelsTests {
    @Test func formatsTimes() {
        #expect(formatTime(nil) == "--:--")
        #expect(formatTime(-1) == "--:--")
        #expect(formatTime(.infinity) == "--:--")
        #expect(formatTime(0) == "0:00")
        #expect(formatTime(59.9) == "0:59")
        #expect(formatTime(61) == "1:01")
        #expect(formatTime(3725) == "1:02:05")
    }

    @Test func remapsFilesAndFolderContents() {
        let old = URL(fileURLWithPath: "/Music/House")
        let new = URL(fileURLWithPath: "/Music/Deep House")
        #expect(remap(old, from: old, to: new) == new)
        #expect(remap(URL(fileURLWithPath: "/Music/House/a.mp3"), from: old, to: new)?.path == "/Music/Deep House/a.mp3")
        #expect(remap(URL(fileURLWithPath: "/Music/House/sub/b.mp3"), from: old, to: new)?.path
                == "/Music/Deep House/sub/b.mp3")
        // A sibling whose name only starts the same isn't inside the folder.
        #expect(remap(URL(fileURLWithPath: "/Music/House Classics/c.mp3"), from: old, to: new) == nil)
        #expect(remap(URL(fileURLWithPath: "/Other/a.mp3"), [old: new]) == nil)
    }

    @Test func remapKeepsPrivatePrefix() {
        // standardizedFileURL would turn an existing /private/tmp path into /tmp.
        let dir = TempDir()
        let resolved = URL(fileURLWithPath: dir.url.resolvingSymlinksInPath().path)
        let file = resolved.appendingPathComponent("a.mp3")
        let moved = remap(file, from: resolved, to: resolved.appendingPathComponent("x"))
        #expect(moved?.path == resolved.path + "/x/a.mp3")
    }

    @Test func movedTrackKeepsIdentityAndTags() {
        let dir = TempDir()
        let a = dir.file("a.mp3")
        var track = Track(url: a)
        track.artist = "Artist"
        let b = dir.url.appendingPathComponent("b.mp3")
        let moved = track.moved(to: b)
        #expect(moved.id == track.id)
        #expect(moved.artist == "Artist")
        #expect(moved.url == b)
        #expect(moved.isMissing)  // b doesn't exist
    }

    @Test func eqKnobToGain() {
        #expect(Deck.eqGain(0.5) == 0)
        #expect(Deck.eqGain(1) == 6)
        #expect(Deck.eqGain(0) == -40)
        #expect(Deck.eqGain(0.75) == 3)
        #expect(Deck.eqGain(0.25) == -20)
    }

    @Test func overviewKeepsPeaks() {
        let w = WaveformData(resolution: 100, low: [0.1, 0.9, 0.2, 0.3], mid: [0, 0, 0.5, 0], high: [1, 0, 0, 0])
        let o = w.overview(bins: 2)
        #expect(o.low == [0.9, 0.3])
        #expect(o.mid == [0, 0.5])
        #expect(o.high == [1, 0])
        #expect(o.resolution == 50)
    }

    @Test func waveformCacheRoundTrip() {
        let dir = TempDir()
        let file = dir.url.appendingPathComponent("w.wave")
        let w = WaveformData(resolution: 150, low: [0, 0.5, 1], mid: [1, 1, 0], high: [0.2, 0.4, 0.6])
        Waveform.save(w, to: file)
        let loaded = try! #require(Waveform.load(file))
        #expect(loaded.resolution == 150)
        #expect(loaded.count == 3)
        // Stored as bytes: within 1/255.
        for (a, b) in zip(loaded.low + loaded.mid + loaded.high, w.low + w.mid + w.high) {
            #expect(abs(a - b) <= 1.0 / 255)
        }
    }

    @Test func waveformCacheRejectsGarbage() {
        let dir = TempDir()
        let file = dir.file("bad.wave")
        #expect(Waveform.load(file) == nil)
    }

    @Test func waveformAnalysisOfSilence() {
        let dir = TempDir()
        let wav = dir.wav("silence.wav", seconds: 1)
        let w = try! #require(Waveform.analyze(wav))
        #expect(w.resolution == Waveform.resolution)
        #expect(abs(w.count - 151) <= 1)
        #expect(w.low.allSatisfy { $0 == 0 })
    }

    @Test func folderTreeListsSubfoldersOnly() {
        let dir = TempDir()
        dir.folder("b")
        dir.folder("a")
        dir.file("track.mp3")
        let node = FolderNode(url: dir.url)
        #expect(node.children?.map(\.name) == ["a", "b"])
        dir.folder("c")
        #expect(node.children?.count == 2)  // cached
        node.invalidate()
        #expect(node.children?.map(\.name) == ["a", "b", "c"])
        #expect(FolderNode(url: dir.url.appendingPathComponent("a")).children == nil)
    }
}

@Suite("Settings migration")
struct SettingsMigrationTests {
    @Test func copiesOldBundleSettingsOnce() {
        let newName = "InnerPlayerTests-\(UUID().uuidString)", oldName = "InnerPlayerTests-old-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: newName)!
        defaults.setPersistentDomain(["theme": "midnight", "djMode": true], forName: oldName)
        defaults.set("aubergine", forKey: "keep")
        defer { defaults.removePersistentDomain(forName: oldName); defaults.removePersistentDomain(forName: newName) }

        InnerPlayerApp.migrateSettings(to: defaults, from: oldName)
        #expect(defaults.string(forKey: "theme") == "midnight")
        #expect(defaults.bool(forKey: "djMode"))
        #expect(defaults.string(forKey: "keep") == "aubergine")

        // Runs only once: later changes to the old domain are ignored.
        defaults.setPersistentDomain(["theme": "graphite"], forName: oldName)
        defaults.removeObject(forKey: "theme")
        InnerPlayerApp.migrateSettings(to: defaults, from: oldName)
        #expect(defaults.string(forKey: "theme") == nil)
    }
}
