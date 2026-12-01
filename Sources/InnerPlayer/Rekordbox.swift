import SQLCipher
import Foundation

/// A playlist, folder, or smart playlist from the Rekordbox library.
struct RBPlaylist: Identifiable, Hashable {
    enum Kind: Int { case playlist = 0, folder = 1, smart = 4 }

    let id: String
    let name: String
    let kind: Kind
    var children: [RBPlaylist]?

    var icon: String {
        switch kind {
        case .folder: return "folder"
        case .smart: return "gearshape"
        case .playlist: return "music.note.list"
        }
    }
}

/// Read-only access to Rekordbox 6/7's encrypted library (master.db).
/// Works on a copy of the database so it never touches the file Rekordbox is using.
enum RekordboxLibrary {
    // Public key used by all Rekordbox 6/7 installs (see pyrekordbox).
    static let dbKey = "402fd482c38817c35ffa8ffb8c7d93143b749e7d315df7a81732a1ff43608497"

    static let sourceURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Pioneer/rekordbox/master.db")

    private static var snapshotDir: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("InnerPlayer/rekordbox", isDirectory: true)
    }

    private static var snapshotURL: URL { snapshotDir.appendingPathComponent("master.db") }
    static var snapshotPath: String { snapshotURL.path }

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: sourceURL.path) }

    // Opening the encrypted database derives its key (~70 ms), so keep one shared connection
    // (thread-safe: opened in SQLite's serialized mode) until the snapshot is refreshed.
    private static let dbLock = NSLock()
    nonisolated(unsafe) private static var sharedDB: SQLCipherDB?

    static func database() throws -> SQLCipherDB {
        dbLock.lock()
        defer { dbLock.unlock() }
        if let db = sharedDB { return db }
        let db = try SQLCipherDB(path: snapshotPath, key: dbKey)
        sharedDB = db
        return db
    }

    /// Copies master.db (and its write-ahead log) so we read a consistent snapshot.
    static func refreshSnapshot() throws {
        let fm = FileManager.default
        dbLock.lock()
        sharedDB = nil
        dbLock.unlock()
        try? fm.removeItem(at: snapshotDir)
        try fm.createDirectory(at: snapshotDir, withIntermediateDirectories: true)
        try fm.copyItem(at: sourceURL, to: snapshotURL)
        let wal = URL(fileURLWithPath: sourceURL.path + "-wal")
        if fm.fileExists(atPath: wal.path) {
            try fm.copyItem(at: wal, to: URL(fileURLWithPath: snapshotURL.path + "-wal"))
        }
    }

    static func playlists() throws -> [RBPlaylist] {
        let db = try database()
        struct Row { let id, name, parent: String; let kind: RBPlaylist.Kind }
        var rows: [Row] = []
        try db.query(
            "SELECT ID, Name, Attribute, ParentID FROM djmdPlaylist WHERE rb_local_deleted = 0 ORDER BY Seq"
        ) { r in
            rows.append(Row(
                id: r.string(0), name: r.string(1), parent: r.string(3),
                kind: RBPlaylist.Kind(rawValue: r.int(2)) ?? .playlist))
        }
        let byParent = Dictionary(grouping: rows, by: \.parent)
        func build(_ parent: String) -> [RBPlaylist] {
            (byParent[parent] ?? []).map { row in
                let kids = build(row.id)
                return RBPlaylist(
                    id: row.id, name: row.name, kind: row.kind,
                    children: row.kind == .folder && !kids.isEmpty ? kids : nil)
            }
        }
        return build("root")
    }

    static func tracks(inPlaylist id: String) throws -> [Track] {
        let db = try database()
        var tracks: [Track] = []
        try db.query(
            """
            SELECT c.FolderPath, c.Title, a.Name, al.Name, c.Length
            FROM djmdSongPlaylist s
            JOIN djmdContent c ON c.ID = s.ContentID
            LEFT JOIN djmdArtist a ON a.ID = c.ArtistID
            LEFT JOIN djmdAlbum al ON al.ID = c.AlbumID
            WHERE s.PlaylistID = ? AND s.rb_local_deleted = 0
            ORDER BY s.TrackNo
            """, [id]
        ) { r in
            let path = r.string(0)
            guard !path.isEmpty else { return }
            let length = r.double(4)
            tracks.append(Track(
                url: URL(fileURLWithPath: path), title: r.string(1), artist: r.string(2),
                album: r.string(3), duration: length > 0 ? length : nil))
        }
        return tracks
    }
}

// MARK: - Minimal SQLCipher wrapper

struct SQLiteError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

final class SQLCipherDB {
    private var db: OpaquePointer?

    struct Row {
        fileprivate let stmt: OpaquePointer
        func string(_ i: Int32) -> String {
            guard let c = sqlite3_column_text(stmt, i) else { return "" }
            return String(cString: c)
        }
        func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(stmt, i)) }
        func double(_ i: Int32) -> Double { sqlite3_column_double(stmt, i) }
    }

    init(path: String, key: String) throws {
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            throw SQLiteError(message: "Couldn't open the Rekordbox library.")
        }
        try query("PRAGMA key = '\(key)'") { _ in }
        do {
            try query("SELECT count(*) FROM sqlite_master") { _ in }
        } catch {
            throw SQLiteError(message: "Couldn't decrypt the Rekordbox library.")
        }
    }

    deinit { sqlite3_close(db) }

    func query(_ sql: String, _ args: [String] = [], row: (Row) -> Void) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw SQLiteError(message: String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, arg) in args.enumerated() {
            sqlite3_bind_text(stmt, Int32(i + 1), arg, -1, transient)
        }
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                row(Row(stmt: stmt))
            } else if rc == SQLITE_DONE {
                return
            } else {
                throw SQLiteError(message: String(cString: sqlite3_errmsg(db)))
            }
        }
    }
}

// MARK: - Analysis (BPM, key, beatgrid)

/// Beat positions from Rekordbox's analysis, used for beat sync.
struct Beatgrid: Sendable {
    /// Beat times in seconds from the start of the file, ascending.
    let times: [Double]
    /// Position of each beat within its bar (1–4).
    let beatNumbers: [Int]
    /// Tempo at each beat.
    let bpms: [Double]

    /// Steady-tempo stretches of the grid, each fitted to an exact straight line.
    private let segments: [Segment]

    /// Beats `first..<first+count` lie on `t = origin + k * period` (k = 0 at the segment's first beat).
    private struct Segment: Sendable {
        let first: Int
        let start: Double
        let origin: Double
        let period: Double
    }

    init(times: [Double], beatNumbers: [Int], bpms: [Double]) {
        self.times = times
        self.beatNumbers = beatNumbers
        self.bpms = bpms
        segments = Self.fit(times: times, bpms: bpms)
    }

    var isEmpty: Bool { times.count < 2 }

    /// Rekordbox stores beat times rounded to whole milliseconds, which adds up to ±0.5 ms of jitter.
    /// A least-squares line through each constant-tempo run recovers sub-millisecond beat positions
    /// and the true beat length.
    private static func fit(times: [Double], bpms: [Double]) -> [Segment] {
        guard !times.isEmpty else { return [] }
        var result: [Segment] = []
        var first = 0
        for i in 1...times.count where i == times.count || bpms[i] != bpms[first] {
            let n = i - first
            var period = 60 / max(bpms[first], 1)
            var origin = times[first]
            if n >= 3 {
                let meanK = Double(n - 1) / 2
                let meanT = times[first..<i].reduce(0, +) / Double(n)
                var sKT = 0.0, sKK = 0.0
                for k in 0..<n {
                    let dk = Double(k) - meanK
                    sKT += dk * (times[first + k] - meanT)
                    sKK += dk * dk
                }
                period = sKT / sKK
                origin = meanT - period * meanK
            }
            result.append(Segment(first: first, start: times[first], origin: origin, period: period))
            first = i
        }
        return result
    }

    /// The segment covering `t` (the first one before the grid starts).
    private func segment(at t: Double) -> Segment {
        var lo = 0, hi = segments.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if segments[mid].start <= t { lo = mid } else { hi = mid - 1 }
        }
        return segments[lo]
    }

    func bpm(at t: Double) -> Double { 60 / beatLength(at: t) }

    func beatLength(at t: Double) -> Double {
        segments.isEmpty ? 0.5 : segment(at: t).period
    }

    /// Beats between two times, with whether each starts a bar.
    func beats(from start: Double, to end: Double) -> [(time: Double, isDownbeat: Bool)] {
        var lo = 0, hi = times.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if times[mid] < start { lo = mid + 1 } else { hi = mid }
        }
        var result: [(time: Double, isDownbeat: Bool)] = []
        var i = lo
        while i < times.count, times[i] <= end {
            result.append((times[i], beatNumbers[i] == 1))
            i += 1
        }
        return result
    }

    /// The last beat at or before `t`: its index in the grid and its number in the bar (1…4).
    func beat(at t: Double) -> (index: Int, number: Int)? {
        var lo = 0, hi = times.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if times[mid] <= t { lo = mid + 1 } else { hi = mid }
        }
        guard lo > 0 else { return nil }
        return (lo - 1, beatNumbers[lo - 1])
    }

    /// The beat closest to `t`.
    func nearestBeat(to t: Double) -> Double {
        guard !segments.isEmpty else { return t }
        let seg = segment(at: t)
        return seg.origin + ((t - seg.origin) / seg.period).rounded() * seg.period
    }

    /// How far through the current beat `t` is, 0 ..< 1.
    func phase(at t: Double) -> Double {
        guard !segments.isEmpty else { return 0 }
        let seg = segment(at: t)
        let p = (t - seg.origin) / seg.period
        return p - p.rounded(.down)
    }

    /// Reads the beatgrid (PQTZ tag) from a Rekordbox ANLZ .DAT file.
    /// Format: https://djl-analysis.deepsymmetry.org/rekordbox-export-analysis/anlz.html
    static func load(anlz url: URL) -> Beatgrid? {
        guard let data = try? Data(contentsOf: url), data.count > 28 else { return nil }
        let bytes = [UInt8](data)
        func u32(_ o: Int) -> Int {
            Int(bytes[o]) << 24 | Int(bytes[o + 1]) << 16 | Int(bytes[o + 2]) << 8 | Int(bytes[o + 3])
        }
        func u16(_ o: Int) -> Int { Int(bytes[o]) << 8 | Int(bytes[o + 1]) }
        guard String(bytes: bytes[0..<4], encoding: .ascii) == "PMAI" else { return nil }

        var offset = u32(4)  // file header length
        while offset + 12 <= bytes.count {
            let type = String(bytes: bytes[offset..<offset + 4], encoding: .ascii)
            let headerLength = u32(offset + 4)
            let tagLength = u32(offset + 8)
            guard tagLength > 0 else { return nil }
            if type == "PQTZ", headerLength >= 24 {
                let count = u32(offset + 20)
                var entry = offset + headerLength
                var times: [Double] = [], numbers: [Int] = [], bpms: [Double] = []
                for _ in 0..<count where entry + 8 <= bytes.count {
                    numbers.append(u16(entry))
                    bpms.append(Double(u16(entry + 2)) / 100)
                    times.append(Double(u32(entry + 4)) / 1000)
                    entry += 8
                }
                let grid = Beatgrid(times: times, beatNumbers: numbers, bpms: bpms)
                return grid.isEmpty ? nil : grid
            }
            offset += tagLength
        }
        return nil
    }
}

struct TrackAnalysis: Sendable {
    var bpm: Double?
    var key: String?
    var beatgrid: Beatgrid?
}

extension RekordboxLibrary {
    private static var shareDir: URL {
        sourceURL.deletingLastPathComponent().appendingPathComponent("share")
    }

    /// BPM, key and beatgrid for a file, if it's in the Rekordbox collection.
    static func analysis(forPath path: String) -> TrackAnalysis? {
        guard let db = try? database() else { return nil }
        // File names can be stored in composed or decomposed Unicode form (É vs E + ́); try both.
        // Not de-duplicated with a Set: Swift treats both forms as equal strings, SQLite doesn't.
        let variants = [path, path.precomposedStringWithCanonicalMapping,
                        path.decomposedStringWithCanonicalMapping]
        let placeholders = variants.map { _ in "?" }.joined(separator: ", ")
        var result: TrackAnalysis?
        try? db.query(
            """
            SELECT c.BPM, k.ScaleName, c.AnalysisDataPath
            FROM djmdContent c LEFT JOIN djmdKey k ON k.ID = c.KeyID
            WHERE c.FolderPath IN (\(placeholders)) AND c.rb_local_deleted = 0
            LIMIT 1
            """, variants
        ) { r in
            let bpm = Double(r.int(0)) / 100
            let anlz = r.string(2)
            result = TrackAnalysis(
                bpm: bpm > 0 ? bpm : nil,
                key: r.string(1).isEmpty ? nil : r.string(1),
                beatgrid: anlz.isEmpty ? nil : Beatgrid.load(anlz: shareDir.appendingPathComponent(anlz)))
        }
        return result
    }
}
