import SwiftUI

// MARK: - Sorting

/// A track-list column to sort by. BPM and key come from `TrackInfoStore`, so the actual sorting
/// is done by `TrackFilter.apply` (with a snapshot of that info), not by `compare`.
struct TrackSort: SortComparator, Hashable {
    enum Field: String, Hashable, CaseIterable {
        case title, artist, album, bpm, key, time

        var name: String {
            switch self {
            case .title: "Title"
            case .artist: "Artist"
            case .album: "Album"
            case .bpm: "BPM"
            case .key: "Key"
            case .time: "Time"
            }
        }
    }

    var field: Field
    var order: SortOrder = .forward

    init(_ field: Field, order: SortOrder = .forward) {
        self.field = field
        self.order = order
    }

    /// Only used for the fields a track carries itself; BPM and key sort in `TrackFilter.apply`.
    func compare(_ a: Track, _ b: Track) -> ComparisonResult {
        let result: ComparisonResult
        switch field {
        case .title: result = a.title.localizedStandardCompare(b.title)
        case .artist: result = a.artist.localizedStandardCompare(b.artist)
        case .album: result = a.album.localizedStandardCompare(b.album)
        case .time:
            let x = a.duration ?? 0, y = b.duration ?? 0
            result = x == y ? .orderedSame : (x < y ? .orderedAscending : .orderedDescending)
        case .bpm, .key: result = .orderedSame
        }
        return order == .forward ? result : result.reversed
    }
}

private extension ComparisonResult {
    var reversed: ComparisonResult {
        switch self {
        case .orderedAscending: .orderedDescending
        case .orderedDescending: .orderedAscending
        case .orderedSame: .orderedSame
        }
    }
}

// MARK: - Matching the playing deck

/// "Show tracks that mix with this deck": compatible key and close tempo.
struct MatchTarget: Equatable {
    var deckName: String
    var key: CamelotKey?
    var bpm: Double?

    /// How far the tempo may differ (as a fraction) and still match.
    static let bpmTolerance = 0.06

    var isUsable: Bool { key != nil || bpm != nil }

    func matches(_ info: ListInfo?) -> Bool {
        guard isUsable, let info else { return false }
        if let key {
            guard let other = info.key.flatMap(CamelotKey.parse), other.mixes(with: key) else { return false }
        }
        if let bpm {
            guard let other = info.bpm, Self.tempoMatches(other, bpm) else { return false }
        }
        return true
    }

    /// Within the tolerance, also at double or half time (70 ↔ 140).
    static func tempoMatches(_ bpm: Double, _ target: Double) -> Bool {
        guard bpm > 0, target > 0 else { return false }
        return [target, target * 2, target / 2].contains { abs(bpm / $0 - 1) <= bpmTolerance }
    }
}

extension CamelotKey {
    /// Harmonic mixing: same key, one step round the wheel (±1, same letter), or the
    /// relative major / minor (same number, other letter).
    func mixes(with other: CamelotKey) -> Bool {
        if number == other.number { return true }
        guard minor == other.minor else { return false }
        let step = (number - other.number + 12) % 12
        return step == 1 || step == 11
    }
}

// MARK: - Filter + sort

enum TrackFilter {
    /// The rows to show: `tracks` narrowed by the search words and the match target, then sorted.
    /// With nothing to filter or sort, the list's own order (folder / playlist) is kept.
    static func apply(_ tracks: [Track], search: String, match: MatchTarget?, sort: TrackSort?,
                      info: (URL) -> ListInfo?) -> [Track] {
        let words = searchWords(search)
        guard !words.isEmpty || match != nil || sort != nil else { return tracks }

        var rows = tracks.map { (track: $0, info: info($0.url)) }
        if !words.isEmpty {
            rows = rows.filter { row in
                let haystack = fold(searchText(row.track, row.info))
                return words.allSatisfy { haystack.contains($0) }
            }
        }
        if let match {
            rows = rows.filter { match.matches($0.info) }
        }
        if let sort {
            rows = sorted(rows, by: sort)
        }
        return rows.map(\.track)
    }

    static func searchWords(_ search: String) -> [String] {
        fold(search).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// Title, artist, album and the key (as written and as Camelot), so "8a" finds 8A / Am tracks.
    private static func searchText(_ track: Track, _ info: ListInfo?) -> String {
        var parts = [track.title, track.artist, track.album]
        if let key = info?.key {
            parts.append(key)
            if let camelot = CamelotKey.parse(key) { parts.append(camelot.code) }
        }
        return parts.joined(separator: " ")
    }

    /// Sorts by the field; tracks without a value go last in either direction, and ties keep
    /// their original order.
    private static func sorted(_ rows: [(track: Track, info: ListInfo?)], by sort: TrackSort)
        -> [(track: Track, info: ListInfo?)] {
        enum Value { case text(String), number(Double), none }
        func value(_ row: (track: Track, info: ListInfo?)) -> Value {
            switch sort.field {
            case .title: return .text(row.track.title)
            case .artist: return row.track.artist.isEmpty ? .none : .text(row.track.artist)
            case .album: return row.track.album.isEmpty ? .none : .text(row.track.album)
            case .time: return row.track.duration.map(Value.number) ?? .none
            case .bpm: return row.info?.bpm.map(Value.number) ?? .none
            case .key:
                // Round the wheel: 1A 1B 2A 2B …
                guard let k = row.info?.key.flatMap(CamelotKey.parse) else { return .none }
                return .number(Double(k.number * 2 + (k.minor ? 0 : 1)))
            }
        }
        let decorated = rows.enumerated().map { (index: $0.offset, row: $0.element, value: value($0.element)) }
        let forward = sort.order == .forward
        return decorated.sorted { a, b in
            switch (a.value, b.value) {
            case (.none, .none): return a.index < b.index
            case (.none, _): return false
            case (_, .none): return true
            case let (.text(x), .text(y)):
                let r = x.localizedStandardCompare(y)
                if r == .orderedSame { return a.index < b.index }
                return forward ? r == .orderedAscending : r == .orderedDescending
            case let (.number(x), .number(y)):
                if x == y { return a.index < b.index }
                return forward ? x < y : x > y
            default: return a.index < b.index
            }
        }.map(\.row)
    }
}

// MARK: - View mode

enum TrackViewMode: String, CaseIterable, Identifiable {
    case list, large, grid
    var id: String { rawValue }

    var name: String {
        switch self {
        case .list: "List"
        case .large: "Large Rows"
        case .grid: "Grid"
        }
    }

    var icon: String {
        switch self {
        case .list: "list.bullet"
        case .large: "list.bullet.rectangle"
        case .grid: "square.grid.2x2"
        }
    }

    /// Thumbnail size in the table's first column.
    var thumbnailPoints: CGFloat { self == .large ? 40 : 20 }
}

// MARK: - Filter bar

/// Above the track list: search field, "match the active deck" toggle, row count and sort.
struct TrackFilterBar: View {
    @Binding var search: String
    @Binding var matchOn: Bool
    @Binding var match: MatchTarget?
    @Binding var sortOrder: [TrackSort]
    @Binding var viewMode: TrackViewMode
    let shown: Int
    let total: Int
    @EnvironmentObject private var engine: DeckEngine
    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search title, artist, album, key", text: $search)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onExitCommand { search = ""; searchFocused = false }
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help("Clear search (Esc)")
                }
            }
            .padding(.horizontal, 7)
            .frame(height: 22)
            .frame(maxWidth: 320)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            // ⌘F focuses the search field.
            .background(
                Button("") { searchFocused = true }
                    .keyboardShortcut("f", modifiers: .command)
                    .opacity(0)
                    .allowsHitTesting(false)
            )

            MatchToggle(deck: engine.activeDeck, isOn: $matchOn, target: $match)

            Spacer(minLength: 4)

            if shown != total {
                Text("\(shown) of \(total)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let sort = sortOrder.first {
                Button {
                    sortOrder = []
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: sort.order == .forward ? "arrow.up" : "arrow.down")
                        Text(sort.field.name)
                        Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                    }
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("Sorted by \(sort.field.name). Click to go back to the list's own order.")
            }
            Picker("View", selection: $viewMode) {
                ForEach(TrackViewMode.allCases) { mode in
                    Image(systemName: mode.icon).help(mode.name).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()
            .help("List, large rows or grid")
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
    }
}

/// "Match" toggle for the active deck: shows its key and tempo, and keeps `target` up to date
/// while it plays (tempo changes, a new track). Observes only this one deck.
private struct MatchToggle: View {
    @ObservedObject var deck: Deck
    @Binding var isOn: Bool
    @Binding var target: MatchTarget?

    private var current: MatchTarget {
        MatchTarget(deckName: deck.name,
                    key: deck.analysis.key.flatMap(CamelotKey.parse),
                    bpm: deck.currentBPM.map { ($0 * 10).rounded() / 10 })
    }

    var body: some View {
        let now = current
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "dial.medium")
                Text("Match \(deck.name)")
                if let key = now.key {
                    Text(key.code)
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .foregroundStyle(.black.opacity(0.8))
                        .padding(.horizontal, 4)
                        .background(key.color, in: Capsule())
                }
                if let bpm = now.bpm {
                    Text(String(format: "%.1f", bpm)).monospacedDigit()
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(isOn ? Color.white : deck.color)
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isOn ? deck.color : deck.color.opacity(0.12))
            )
        }
        .buttonStyle(.plain)
        .disabled(!now.isUsable)
        .opacity(now.isUsable ? 1 : 0.4)
        .help(now.isUsable
              ? "Show only tracks that mix with Deck \(deck.name): compatible key (same, ±1 or relative) and tempo within ±6 % (also double / half time)"
              : "Load a track with a key or BPM on Deck \(deck.name) to match against it")
        .onAppear { target = isOn && now.isUsable ? now : nil }
        .onChange(of: now) { target = isOn && now.isUsable ? now : nil }
        .onChange(of: isOn) { target = isOn && now.isUsable ? now : nil }
    }
}
