import Foundation
import Testing
@testable import InnerPlayer

@Suite("Track search, match and sort")
struct TrackFilterTests {
    private static func track(_ title: String, _ artist: String = "", _ album: String = "", seconds: Double? = nil) -> Track {
        Track(url: URL(fileURLWithPath: "/tmp/\(title).mp3"), title: title, artist: artist, album: album, duration: seconds)
    }

    private let tracks: [Track]
    private let info: [String: ListInfo]

    init() {
        tracks = [
            Self.track("Night Drive", "Lumen Park", "Roads", seconds: 400),
            Self.track("Glass Hours", "Óra Vale", seconds: 380),
            Self.track("Low Tide", "Mareen", seconds: 420),
            Self.track("Moss", "Fenwick", seconds: 300),
            Self.track("Halcyon", "Nadia Brook"),
        ]
        info = [
            "Night Drive": ListInfo(key: "Am", bpm: 124, colorID: nil),     // 8A
            "Glass Hours": ListInfo(key: "9A", bpm: 126, colorID: nil),     // 9A
            "Low Tide": ListInfo(key: "C", bpm: 62, colorID: nil),          // 8B, half time
            "Moss": ListInfo(key: "3A", bpm: 118, colorID: nil),
            // Halcyon: nothing known
        ]
    }

    private func lookup(_ url: URL) -> ListInfo? { info[url.deletingPathExtension().lastPathComponent] }
    private func titles(search: String = "", match: MatchTarget? = nil, sort: TrackSort? = nil) -> [String] {
        TrackFilter.apply(tracks, search: search, match: match, sort: sort, info: lookup).map(\.title)
    }

    @Test func nothingToDoKeepsListOrder() {
        #expect(titles() == ["Night Drive", "Glass Hours", "Low Tide", "Moss", "Halcyon"])
    }

    @Test func searchMatchesAllWordsAcrossFields() {
        #expect(titles(search: "night") == ["Night Drive"])
        #expect(titles(search: "drive lumen") == ["Night Drive"])   // title + artist
        #expect(titles(search: "roads") == ["Night Drive"])         // album
        #expect(titles(search: "ora") == ["Glass Hours"])           // Ó ignores accents
        #expect(titles(search: "NIGHT  park") == ["Night Drive"])
        #expect(titles(search: "night moss").isEmpty)
    }

    @Test func searchFindsKeysInEitherNotation() {
        #expect(titles(search: "8a") == ["Night Drive"])  // Am as Camelot
        #expect(titles(search: "am") == ["Night Drive"])
        #expect(titles(search: "9A") == ["Glass Hours"])
    }

    @Test func harmonicMixingRules() {
        let k8A = CamelotKey(number: 8, minor: true)
        #expect(k8A.mixes(with: CamelotKey(number: 8, minor: true)))
        #expect(k8A.mixes(with: CamelotKey(number: 9, minor: true)))
        #expect(k8A.mixes(with: CamelotKey(number: 7, minor: true)))
        #expect(k8A.mixes(with: CamelotKey(number: 8, minor: false)))   // relative major
        #expect(!k8A.mixes(with: CamelotKey(number: 9, minor: false)))
        #expect(!k8A.mixes(with: CamelotKey(number: 10, minor: true)))
        #expect(CamelotKey(number: 12, minor: true).mixes(with: CamelotKey(number: 1, minor: true)))  // wraps
    }

    @Test func tempoMatchIncludesDoubleAndHalfTime() {
        #expect(MatchTarget.tempoMatches(124, 124))
        #expect(MatchTarget.tempoMatches(131, 124))      // +5.6 %
        #expect(!MatchTarget.tempoMatches(133, 124))     // +7.3 %
        #expect(MatchTarget.tempoMatches(62, 124))       // half time
        #expect(MatchTarget.tempoMatches(250, 124))      // double time
    }

    @Test func matchFiltersByKeyAndTempo() {
        let target = MatchTarget(deckName: "A", key: CamelotKey(number: 8, minor: true), bpm: 124)
        // Moss: 3A is not compatible. Halcyon: unknown key/BPM is never a match.
        #expect(titles(match: target) == ["Night Drive", "Glass Hours", "Low Tide"])
        let keyOnly = MatchTarget(deckName: "A", key: CamelotKey(number: 3, minor: true), bpm: nil)
        #expect(titles(match: keyOnly) == ["Moss"])
        let tempoOnly = MatchTarget(deckName: "A", key: nil, bpm: 118)
        #expect(titles(match: tempoOnly) == ["Night Drive", "Low Tide", "Moss"])  // 124 is +5.1 %, 62 is half time
    }

    @Test func sortsByBPMWithUnknownLast() {
        #expect(titles(sort: TrackSort(.bpm)) == ["Low Tide", "Moss", "Night Drive", "Glass Hours", "Halcyon"])
        #expect(titles(sort: TrackSort(.bpm, order: .reverse)) == ["Glass Hours", "Night Drive", "Moss", "Low Tide", "Halcyon"])
    }

    @Test func sortsByKeyRoundTheWheel() {
        // 3A, 8A, 8B, 9A; unknown last.
        #expect(titles(sort: TrackSort(.key)) == ["Moss", "Night Drive", "Low Tide", "Glass Hours", "Halcyon"])
    }

    @Test func sortsByTextAndTime() {
        #expect(titles(sort: TrackSort(.title)) == ["Glass Hours", "Halcyon", "Low Tide", "Moss", "Night Drive"])
        #expect(titles(sort: TrackSort(.time)) == ["Moss", "Glass Hours", "Night Drive", "Low Tide", "Halcyon"])
    }

    @Test func searchMatchAndSortCombine() {
        let target = MatchTarget(deckName: "A", key: CamelotKey(number: 8, minor: true), bpm: 124)
        #expect(TrackFilter.apply(tracks, search: "i", match: target, sort: TrackSort(.bpm, order: .reverse),
                                  info: lookup).map(\.title) == ["Night Drive", "Low Tide"])
    }

    @Test func tableComparatorForOwnFields() {
        let a = Self.track("Alpha", seconds: 10), b = Self.track("beta", seconds: 5)
        #expect(TrackSort(.title).compare(a, b) == .orderedAscending)
        #expect(TrackSort(.title, order: .reverse).compare(a, b) == .orderedDescending)
        #expect(TrackSort(.time).compare(a, b) == .orderedDescending)
    }
}
