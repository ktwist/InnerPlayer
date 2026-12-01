import AppKit
import AVFoundation

/// File extensions AVFoundation can play natively.
let audioExtensions: Set<String> = [
    "mp3", "m4a", "m4b", "aac", "wav", "aif", "aiff", "aifc", "flac", "caf", "alac", "mp2", "ac3", "eac3",
]

/// One row in a track list. Each row gets its own id, so a playlist can contain the same file twice.
struct Track: Identifiable, Hashable {
    let id = UUID()
    private(set) var url: URL
    var title: String
    var artist: String = ""
    var album: String = ""
    var duration: Double?
    /// False when tags came from a library (e.g. Rekordbox) and don't need to be read from the file.
    var needsMetadata = true
    var isMissing = false

    init(url: URL) {
        self.url = url
        self.title = url.deletingPathExtension().lastPathComponent
        self.isMissing = !FileManager.default.fileExists(atPath: url.path)
    }

    init(url: URL, title: String, artist: String, album: String, duration: Double?) {
        self.init(url: url)
        if !title.isEmpty { self.title = title }
        self.artist = artist
        self.album = album
        self.duration = duration
        self.needsMetadata = false
    }

    /// The same row (same id and tags) after its file was renamed or moved.
    func moved(to newURL: URL) -> Track {
        var copy = self
        copy.url = newURL
        copy.isMissing = !FileManager.default.fileExists(atPath: newURL.path)
        return copy
    }
}

/// `url` moved from `old` to `new` (directly, or because a parent folder moved), or nil.
func remap(_ url: URL, from old: URL, to new: URL) -> URL? {
    // Plain paths: standardizedFileURL would also rewrite /private/tmp → /tmp.
    let path = url.path, oldPath = old.path
    if path == oldPath { return new }
    guard path.hasPrefix(oldPath + "/") else { return nil }
    return URL(fileURLWithPath: new.path + path.dropFirst(oldPath.count))
}

func remap(_ url: URL, _ moves: [URL: URL]) -> URL? {
    for (old, new) in moves { if let mapped = remap(url, from: old, to: new) { return mapped } }
    return nil
}

/// An InnerPlayer playlist, saved as file paths.
struct Playlist: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var paths: [String] = []
}

/// What the track list is showing.
enum Source: Hashable {
    case folder(URL)
    case playlist(Playlist.ID)
    case rekordbox(RBPlaylist.ID)
}

/// A folder in the sidebar tree. Subfolders are listed lazily the first time they're needed.
final class FolderNode: Identifiable, Hashable {
    let url: URL
    let name: String
    var id: URL { url }
    private var cachedChildren: [FolderNode]??

    init(url: URL, name: String? = nil) {
        self.url = url
        self.name = name ?? url.lastPathComponent
    }

    /// `nil` when there are no subfolders, so the outline shows no disclosure arrow.
    var children: [FolderNode]? {
        if let cached = cachedChildren { return cached }
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        let items = (try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        let folders = items
            .filter {
                let v = try? $0.resourceValues(forKeys: Set(keys))
                return v?.isDirectory == true && v?.isPackage != true
            }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { FolderNode(url: $0) }
        let result = folders.isEmpty ? nil : folders
        cachedChildren = .some(result)
        return result
    }

    /// Forgets the cached subfolders so they're listed again (after files changed).
    func invalidate() {
        if case .some(.some(let children)) = cachedChildren { children.forEach { $0.invalidate() } }
        cachedChildren = nil
    }

    static func == (lhs: FolderNode, rhs: FolderNode) -> Bool { lhs.url == rhs.url }
    func hash(into hasher: inout Hasher) { hasher.combine(url) }
}

enum Metadata {
    struct Info {
        var title: String?
        var artist: String?
        var album: String?
        var duration: Double?
    }

    static func info(for url: URL) async -> Info {
        let asset = AVURLAsset(url: url)
        var info = Info()
        guard let (items, duration) = try? await asset.load(.commonMetadata, .duration) else { return info }
        if duration.isNumeric { info.duration = duration.seconds }
        for item in items {
            guard let key = item.commonKey else { continue }
            switch key {
            case .commonKeyTitle: info.title = try? await item.load(.stringValue)
            case .commonKeyArtist: info.artist = try? await item.load(.stringValue)
            case .commonKeyAlbumName: info.album = try? await item.load(.stringValue)
            default: break
            }
        }
        return info
    }

    /// BPM and key from the file's tags (for files that aren't in Rekordbox).
    static func tempoAndKey(for url: URL) async -> TrackAnalysis {
        var result = TrackAnalysis()
        guard let items = try? await AVURLAsset(url: url).load(.metadata) else { return result }
        func value(_ ids: [AVMetadataIdentifier]) async -> String? {
            for id in ids {
                for item in AVMetadataItem.metadataItems(from: items, filteredByIdentifier: id) {
                    if let s = try? await item.load(.stringValue), !s.isEmpty { return s }
                    if let n = try? await item.load(.numberValue) { return n.stringValue }
                }
            }
            return nil
        }
        if let bpm = await value([.id3MetadataBeatsPerMinute, .iTunesMetadataBeatsPerMin]),
           let number = Double(bpm.trimmingCharacters(in: .whitespaces)), number > 0 {
            result.bpm = number
        }
        result.key = await value([.id3MetadataInitialKey])
        return result
    }

    /// Embedded artwork first, then a cover image file in the same folder (cover.jpg, folder.png, ...).
    static func artwork(for url: URL) async -> NSImage? {
        let asset = AVURLAsset(url: url)
        if let items = try? await asset.load(.metadata) {
            let ids: [AVMetadataIdentifier] = [
                .commonIdentifierArtwork, .id3MetadataAttachedPicture, .iTunesMetadataCoverArt,
            ]
            for id in ids {
                for item in AVMetadataItem.metadataItems(from: items, filteredByIdentifier: id) {
                    if let data = try? await item.load(.dataValue), let image = NSImage(data: data) {
                        return image
                    }
                }
            }
        }
        return folderArtwork(in: url.deletingLastPathComponent())
    }

    private static func folderArtwork(in dir: URL) -> NSImage? {
        let names = ["cover", "folder", "front", "album", "artwork"]
        let exts: Set<String> = ["jpg", "jpeg", "png", "webp", "heic"]
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        let candidates = files.filter { exts.contains($0.pathExtension.lowercased()) }
        for name in names {
            if let match = candidates.first(where: {
                $0.deletingPathExtension().lastPathComponent.lowercased() == name
            }), let image = NSImage(contentsOf: match) {
                return image
            }
        }
        return nil
    }
}

func formatTime(_ seconds: Double?) -> String {
    guard let s = seconds, s.isFinite, s >= 0 else { return "--:--" }
    let total = Int(s.rounded(.down))
    let h = total / 3600, m = (total % 3600) / 60, sec = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}
