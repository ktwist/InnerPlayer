import AppKit
import SwiftUI

/// The track selected in the list, for the right-hand inspector. Kept out of LibraryModel on
/// purpose: almost every view observes the library, so publishing a selection there re-rendered
/// the whole window (~70 ms) on every click.
@MainActor
final class Inspection: ObservableObject {
    static let shared = Inspection()
    @Published var track: Track?
    /// Bumped when tags are written, so the inspector re-reads the file.
    @Published var tagsVersion = 0
}

@MainActor
final class LibraryModel: ObservableObject {
    @Published private(set) var roots: [FolderNode] = []
    @Published private(set) var playlists: [Playlist] = []
    @Published private(set) var rbPlaylists: [RBPlaylist] = []
    @Published private(set) var rbError: String?

    @Published var source: Source? {
        didSet { if source != oldValue { loadTracks() } }
    }
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var isLoading = false

    /// Shown as an alert when a file operation fails.
    @Published var fileError: String?
    /// Called after files or folders were renamed or moved (old → new), so decks can follow them.
    var onFilesMoved: (([URL: URL]) -> Void)?
    /// True when a file (or a file inside a folder) is playing on a deck: those can't be trashed.
    var isOnAir: (URL) -> Bool = { _ in false }

    private var loadTask: Task<Void, Never>?
    private let rootsKey = "rootFolders"
    /// Watches the folder shown, so files added, renamed or removed in Finder show up.
    private var watcher: DispatchSourceFileSystemObject?
    private var refreshWork: DispatchWorkItem?

    private let playlistsURL: URL
    private let defaults: UserDefaults

    nonisolated static let defaultPlaylistsURL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("InnerPlayer/playlists.json")

    /// Tests pass their own playlists file and defaults, and skip Rekordbox.
    init(playlistsURL: URL = LibraryModel.defaultPlaylistsURL, defaults: UserDefaults = .standard,
         loadRekordbox: Bool = true) {
        self.playlistsURL = playlistsURL
        self.defaults = defaults
        let saved = defaults.stringArray(forKey: rootsKey)
        let paths = saved ?? [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music").path]
        roots = paths
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .map { FolderNode(url: $0) }
        loadPlaylists()
        if loadRekordbox { reloadRekordbox() }
        source = roots.first.map { .folder($0.url) }
    }

    var title: String {
        switch source {
        case .folder(let url): return url.lastPathComponent
        case .playlist(let id): return playlists.first { $0.id == id }?.name ?? "Playlist"
        case .rekordbox(let id): return findRB(id, in: rbPlaylists)?.name ?? "Rekordbox"
        case nil: return "InnerPlayer"
        }
    }

    var currentPlaylistID: Playlist.ID? {
        if case .playlist(let id) = source { return id }
        return nil
    }

    // MARK: - Folders

    func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        addRoots(panel.urls)
    }

    /// Adds folders to the sidebar (from Add Folder… or dropped from Finder) and shows the first.
    /// Files and folders already in the sidebar are skipped. Returns false if nothing was usable.
    @discardableResult
    func addRoots(_ urls: [URL]) -> Bool {
        let folders = urls.filter(isFolder)
        guard let first = folders.first else { return false }
        for url in folders where !roots.contains(where: { $0.url.path == url.path }) {
            roots.append(FolderNode(url: url))
        }
        saveRoots()
        source = .folder(roots.first { $0.url.path == first.path }?.url ?? first)
        return true
    }

    func removeRoot(_ url: URL) {
        roots.removeAll { $0.url == url }
        saveRoots()
        if source == .folder(url) { source = roots.first.map { .folder($0.url) } }
    }

    private func saveRoots() {
        defaults.set(roots.map(\.url.path), forKey: rootsKey)
    }

    // MARK: - InnerPlayer playlists

    private func loadPlaylists() {
        guard let data = try? Data(contentsOf: playlistsURL),
              let decoded = try? JSONDecoder().decode([Playlist].self, from: data) else { return }
        playlists = decoded
    }

    private func savePlaylists() {
        do {
            try FileManager.default.createDirectory(
                at: playlistsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted]
            try encoder.encode(playlists).write(to: playlistsURL, options: .atomic)
        } catch {
            NSLog("InnerPlayer: failed to save playlists: \(error)")
        }
    }

    @discardableResult
    func createPlaylist(with urls: [URL] = []) -> Playlist.ID {
        var name = "New Playlist"
        var n = 2
        while playlists.contains(where: { $0.name == name }) { name = "New Playlist \(n)"; n += 1 }
        let playlist = Playlist(name: name, paths: urls.map(\.path))
        playlists.append(playlist)
        savePlaylists()
        return playlist.id
    }

    func renamePlaylist(_ id: Playlist.ID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[i].name = trimmed
        savePlaylists()
    }

    func deletePlaylist(_ id: Playlist.ID) {
        playlists.removeAll { $0.id == id }
        savePlaylists()
        if source == .playlist(id) { source = nil; tracks = [] }
    }

    /// Adds audio files to a playlist. Non-audio files and folders are ignored.
    func add(_ urls: [URL], to id: Playlist.ID) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        let audio = urls.filter { audioExtensions.contains($0.pathExtension.lowercased()) }
        guard !audio.isEmpty else { return }
        playlists[i].paths += audio.map(\.path)
        savePlaylists()
        if source == .playlist(id) { loadTracks() }
    }

    /// Removes rows from the playlist currently shown.
    func removeFromCurrentPlaylist(_ trackIDs: Set<Track.ID>) {
        guard let id = currentPlaylistID, let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        let offsets = IndexSet(tracks.indices.filter { trackIDs.contains(tracks[$0].id) })
        playlists[i].paths.remove(atOffsets: offsets)
        savePlaylists()
        loadTracks()
    }

    // MARK: - Rekordbox

    func reloadRekordbox() {
        guard RekordboxLibrary.isInstalled else {
            rbError = "No Rekordbox library found."
            return
        }
        // Copying and decrypting the library takes ~70 ms: do it off the main thread so the
        // window opens (and ↻ responds) without a hitch.
        Task {
            let result = await Task.detached { () -> Result<[RBPlaylist], Error> in
                Result {
                    try RekordboxLibrary.refreshSnapshot()
                    return try RekordboxLibrary.playlists()
                }
            }.value
            switch result {
            case .success(let playlists):
                rbPlaylists = playlists
                TrackInfoStore.shared.rekordboxChanged()
                rbError = nil
            case .failure(let error):
                rbPlaylists = []
                rbError = error.localizedDescription
            }
            if case .rekordbox = source { loadTracks() }
        }
    }

    func rbPlaylist(_ id: RBPlaylist.ID) -> RBPlaylist? { findRB(id, in: rbPlaylists) }

    private func findRB(_ id: String, in list: [RBPlaylist]) -> RBPlaylist? {
        for p in list {
            if p.id == id { return p }
            if let found = findRB(id, in: p.children ?? []) { return found }
        }
        return nil
    }

    // MARK: - Reveal playing track

    struct RevealRequest: Equatable {
        let id = UUID()
        let url: URL
    }

    /// Asks the track list to select and scroll to a track.
    @Published private(set) var revealRequest: RevealRequest?

    /// Switches to the folder/playlist a track was played from, then selects it.
    func reveal(_ url: URL, in source: Source?) {
        if let source, self.source != source { self.source = source }
        revealRequest = RevealRequest(url: url)
    }

    // MARK: - Track list

    func loadTracks() {
        loadTask?.cancel()
        isLoading = false
        tracks = currentTracks(reusing: [])
        watchCurrentFolder()
        loadMissingMetadata()
    }

    /// Re-reads the folder or playlist shown, keeping rows for files that are still there
    /// (with their ids, so the selection stays, and their tags, so nothing flickers).
    func refreshTracks() {
        loadTask?.cancel()
        isLoading = false
        tracks = currentTracks(reusing: tracks)
        loadMissingMetadata()
    }

    private func currentTracks(reusing existing: [Track]) -> [Track] {
        var pool = Dictionary(grouping: existing, by: \.url)
        func track(_ url: URL) -> Track {
            if var reused = pool[url]?.first {
                pool[url]?.removeFirst()
                reused.isMissing = !FileManager.default.fileExists(atPath: url.path)
                return reused
            }
            return Track(url: url)
        }
        switch source {
        case .folder(let folder):
            let files = (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            return files
                .filter { audioExtensions.contains($0.pathExtension.lowercased()) }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                .map(track)
        case .playlist(let id):
            let paths = playlists.first { $0.id == id }?.paths ?? []
            return paths.map { track(URL(fileURLWithPath: $0)) }
        case .rekordbox(let id):
            return (try? RekordboxLibrary.tracks(inPlaylist: id)) ?? []
        case nil:
            return []
        }
    }

    private func watchCurrentFolder() {
        watcher?.cancel()
        watcher = nil
        guard case .folder(let folder) = source else { return }
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.folderDidChange() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        watcher = source
    }

    /// Changes come in bursts (a copy writes several times), so wait for them to settle.
    private func folderDidChange() {
        refreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.refreshFolders() }
        }
        refreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    /// Follows renamed or moved files and folders (old → new): playlists, the rows shown, the folder
    /// shown and the decks.
    func applyMoves(_ moves: [URL: URL]) {
        guard !moves.isEmpty else { return }
        var playlistsChanged = false
        for i in playlists.indices {
            for j in playlists[i].paths.indices {
                if let new = remap(URL(fileURLWithPath: playlists[i].paths[j]), moves) {
                    playlists[i].paths[j] = new.path
                    playlistsChanged = true
                }
            }
        }
        if playlistsChanged { savePlaylists() }
        for i in tracks.indices {
            if let new = remap(tracks[i].url, moves) { tracks[i] = tracks[i].moved(to: new) }
        }
        onFilesMoved?(moves)
        refreshFolderTree()
        if case .folder(let folder) = source, let new = remap(folder, moves) {
            source = .folder(new)
        } else {
            refreshTracks()
        }
    }

    /// ↻ in the Folders pane (and the folder watcher): lists subfolders and the shown folder's
    /// tracks again, for changes made outside the app. If the shown folder is gone, shows the first
    /// sidebar folder instead.
    func refreshFolders() {
        refreshFolderTree()
        if case .folder(let folder) = source, !FileManager.default.fileExists(atPath: folder.path) {
            source = roots.first.map { .folder($0.url) }
        } else {
            refreshTracks()
        }
    }

    /// Lists subfolders again in the sidebar.
    func refreshFolderTree() {
        roots.forEach { $0.invalidate() }
        objectWillChange.send()
    }

    /// Shows freshly written tags in the list without re-reading the folder.
    func applyTags(_ tags: TagSet, to url: URL) {
        Inspection.shared.tagsVersion += 1
        if tags.artwork != nil { Thumbnails.shared.invalidate(url) }
        TrackInfoStore.shared.invalidate(url)
        for i in tracks.indices where tracks[i].url == url {
            if !tags.title.isEmpty { tracks[i].title = tags.title }
            if !tags.artist.isEmpty { tracks[i].artist = tags.artist }
            if !tags.album.isEmpty { tracks[i].album = tags.album }
        }
    }

    private func loadMissingMetadata() {
        let pending = tracks.filter { $0.needsMetadata && !$0.isMissing }.map { ($0.id, $0.url) }
        guard !pending.isEmpty else { return }
        isLoading = true
        loadTask = Task { [weak self] in
            for (id, url) in pending {
                let info = await Metadata.info(for: url)
                guard !Task.isCancelled, let self else { return }
                guard let i = self.tracks.firstIndex(where: { $0.id == id }) else { continue }
                if let t = info.title, !t.isEmpty { self.tracks[i].title = t }
                self.tracks[i].artist = info.artist ?? ""
                self.tracks[i].album = info.album ?? ""
                self.tracks[i].duration = info.duration
                self.tracks[i].needsMetadata = false
            }
            self?.isLoading = false
        }
    }
}
