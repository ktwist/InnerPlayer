import Foundation
import Testing
@testable import InnerPlayer

/// A library that only sees `root`, with its playlists file and settings in the temp folder.
@MainActor
private func makeLibrary(_ dir: TempDir, root: URL,
                         defaults: UserDefaults = UserDefaults(suiteName: "InnerPlayerTests-\(UUID().uuidString)")!)
    -> LibraryModel {
    if defaults.stringArray(forKey: "rootFolders") == nil { defaults.set([root.path], forKey: "rootFolders") }
    return LibraryModel(playlistsURL: dir.url.appendingPathComponent("playlists.json"),
                        defaults: defaults, loadRekordbox: false)
}

@MainActor
private func names(_ library: LibraryModel) -> [String] {
    library.tracks.map(\.url.lastPathComponent)
}

/// Waits for the folder watcher / background copies to catch up.
/// Fixed wait, for checking that something did *not* happen.
private func settle(_ seconds: Double = 0.6) async {
    try? await Task.sleep(for: .seconds(seconds))
}

/// Waits until `condition` holds, up to `timeout` (file operations and folder watching are asynchronous,
/// and shared CI machines can take several times longer than a Mac on a desk).
@MainActor
private func eventually(timeout: Double = 5, _ condition: () -> Bool) async {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition(), Date() < deadline {
        try? await Task.sleep(for: .milliseconds(50))
    }
}

@MainActor
@Suite("Library")
struct LibraryTests {
    @Test func listsOnlyAudioSortedNaturally() {
        let dir = TempDir()
        let music = dir.folder("Music")
        for n in ["track 10.mp3", "track 2.mp3", "cover.jpg", "notes.txt", "Live.FLAC", ".hidden.mp3"] {
            dir.file(n, in: music)
        }
        let library = makeLibrary(dir, root: music)
        #expect(library.source == .folder(music))
        #expect(names(library) == ["Live.FLAC", "track 2.mp3", "track 10.mp3"])
    }

    @Test func playlistsPersist() {
        let dir = TempDir()
        let music = dir.folder("Music")
        let a = dir.file("a.mp3", in: music), b = dir.file("b.mp3", in: music)
        let library = makeLibrary(dir, root: music)

        let id = library.createPlaylist(with: [a])
        library.add([b, dir.file("cover.jpg", in: music)], to: id)  // the image is ignored
        library.renamePlaylist(id, to: "  Warmup  ")
        let second = library.createPlaylist()
        #expect(library.playlists.map(\.name) == ["Warmup", "New Playlist"])  // the name is free again

        library.source = .playlist(id)
        #expect(names(library) == ["a.mp3", "b.mp3"])
        library.removeFromCurrentPlaylist([library.tracks[0].id])
        #expect(names(library) == ["b.mp3"])
        library.deletePlaylist(second)

        // A new model reads the same file back.
        let reloaded = makeLibrary(dir, root: music)
        #expect(reloaded.playlists.map(\.name) == ["Warmup"])
        #expect(reloaded.playlists[0].paths == [b.path])
    }

    @Test func playlistCanHoldSameFileTwiceAndShowsMissing() {
        let dir = TempDir()
        let music = dir.folder("Music")
        let a = dir.file("a.mp3", in: music)
        let library = makeLibrary(dir, root: music)
        let id = library.createPlaylist(with: [a, a, music.appendingPathComponent("gone.mp3")])
        library.source = .playlist(id)
        #expect(library.tracks.count == 3)
        #expect(Set(library.tracks.map(\.id)).count == 3)
        #expect(library.tracks.map(\.isMissing) == [false, false, true])
        // Removing one copy keeps the other.
        library.removeFromCurrentPlaylist([library.tracks[1].id])
        #expect(names(library) == ["a.mp3", "gone.mp3"])
    }

    // MARK: File operations

    @Test func renameKeepsExtensionRowAndPlaylist() {
        let dir = TempDir()
        let music = dir.folder("Music")
        let one = dir.file("one.mp3", in: music)
        let library = makeLibrary(dir, root: music)
        let pid = library.createPlaylist(with: [one])
        var moves: [URL: URL] = [:]
        library.onFilesMoved = { moves.merge($0) { $1 } }
        let rowID = library.tracks[0].id

        library.rename(one, to: "Uno")
        let uno = music.appendingPathComponent("Uno.mp3")
        #expect(FileManager.default.fileExists(atPath: uno.path))
        #expect(library.tracks.first?.id == rowID)
        #expect(library.tracks.first?.url == uno)
        #expect(library.playlists.first { $0.id == pid }?.paths == [uno.path])
        #expect(moves[one] == uno)

        // Typing the extension doesn't double it; a change of case only works too.
        library.rename(uno, to: "uno.mp3")
        #expect((try? FileManager.default.contentsOfDirectory(atPath: music.path)) == ["uno.mp3"])
    }

    @Test func renameRefusesConflictsAndBadNames() {
        let dir = TempDir()
        let music = dir.folder("Music")
        let a = dir.file("a.mp3", in: music)
        dir.file("b.mp3", in: music)
        let library = makeLibrary(dir, root: music)

        library.rename(a, to: "b")
        #expect(library.fileError != nil)
        #expect(FileManager.default.fileExists(atPath: a.path))

        for bad in ["x/y", "x:y", ".hidden"] {
            library.fileError = nil
            library.rename(a, to: bad)
            #expect(library.fileError != nil, "\(bad)")
        }
        library.fileError = nil
        library.rename(a, to: "   ")  // blank: ignored, no error
        #expect(library.fileError == nil)
        #expect(FileManager.default.fileExists(atPath: a.path))
    }

    @Test func moveAndCopyToFolder() async {
        let dir = TempDir()
        let music = dir.folder("Music")
        let other = dir.folder("Other")
        let a = dir.file("a.mp3", in: music), b = dir.file("b.mp3", in: music)
        dir.file("b.mp3", in: other)  // already there
        let library = makeLibrary(dir, root: music)
        let pid = library.createPlaylist(with: [a])

        library.transfer([a], to: other, copy: false)
        await eventually { names(library) == ["b.mp3"] }
        #expect(names(library) == ["b.mp3"])
        #expect(library.playlists.first { $0.id == pid }?.paths == [other.appendingPathComponent("a.mp3").path])

        library.transfer([b], to: other, copy: true)
        await eventually { library.fileError != nil }
        #expect(library.fileError != nil)  // never replaces
        #expect(names(library) == ["b.mp3"])

        library.fileError = nil
        let c = dir.file("c.mp3", in: music)
        library.transfer([c], to: other, copy: true)
        await eventually { FileManager.default.fileExists(atPath: other.appendingPathComponent("c.mp3").path) }
        #expect(library.fileError == nil)
        #expect(FileManager.default.fileExists(atPath: other.appendingPathComponent("c.mp3").path))
        #expect(names(library).contains("c.mp3"))  // copy leaves the original
    }

    @Test func folderCantMoveIntoItself() async {
        let dir = TempDir()
        let music = dir.folder("Music")
        let sub = dir.folder("Music/Sub")
        let library = makeLibrary(dir, root: music)
        library.transfer([music], to: sub, copy: false)
        await settle()
        #expect(FileManager.default.fileExists(atPath: sub.path))
        #expect(library.fileError == nil)
    }

    @Test func newAndRenamedFolders() {
        let dir = TempDir()
        let music = dir.folder("Music")
        let house = dir.folder("Music/House")
        let track = dir.file("t.mp3", in: house)
        let library = makeLibrary(dir, root: music)
        let pid = library.createPlaylist(with: [track])

        library.newFolder(named: "Techno", in: music)
        #expect(library.source == .folder(music.appendingPathComponent("Techno", isDirectory: true)))
        library.newFolder(named: "Techno", in: music)
        #expect(library.fileError != nil)
        library.fileError = nil

        library.source = .folder(house)
        library.rename(house, to: "Deep House")
        let deep = music.appendingPathComponent("Deep House", isDirectory: true)
        #expect(library.source == .folder(deep))
        #expect(names(library) == ["t.mp3"])
        #expect(library.playlists.first { $0.id == pid }?.paths == [deep.appendingPathComponent("t.mp3").path])
        #expect(library.roots[0].children?.map(\.name) == ["Deep House", "Techno"])
    }

    @Test func trashRefusesWhatsOnAir() {
        let dir = TempDir()
        let music = dir.folder("Music")
        let a = dir.file("a.mp3", in: music)
        let library = makeLibrary(dir, root: music)
        library.isOnAir = { $0 == a }
        library.moveToTrash([a])
        #expect(library.fileError != nil)
        #expect(FileManager.default.fileExists(atPath: a.path))
    }

    @Test func rekordboxTracksAreReadOnly() {
        let dir = TempDir()
        let library = makeLibrary(dir, root: dir.folder("Music"))
        #expect(library.canEditFiles)
        library.source = .rekordbox("1")
        #expect(!library.canEditFiles)
        library.source = nil
        #expect(!library.canEditFiles)
    }

    // MARK: Dragging into the sidebar

    @Test func finderFoldersAreAddedToSidebar() {
        let dir = TempDir()
        let music = dir.folder("Music")
        let sets = dir.folder("Sets"), radio = dir.folder("Radio")
        let file = dir.file("loose.mp3")
        let defaults = UserDefaults(suiteName: "InnerPlayerTests-\(UUID().uuidString)")!
        let library = makeLibrary(dir, root: music, defaults: defaults)

        #expect(library.addRoots([file, sets, radio]))
        #expect(library.roots.map(\.name) == ["Music", "Sets", "Radio"])
        #expect(library.source == .folder(sets))  // the first one dropped is shown

        // Already there: skipped, but shown.
        #expect(library.addRoots([music]))
        #expect(library.roots.count == 3)
        #expect(library.source == .folder(music))

        // Only files: nothing to add.
        #expect(!library.addRoots([file]))
        #expect(library.roots.count == 3)

        // A folder inside a sidebar folder can still be added on its own.
        let sub = dir.folder("Music/Sub")
        library.addRoots([sub])
        #expect(library.roots.count == 4)

        // Remembered for next launch.
        let reloaded = makeLibrary(dir, root: music, defaults: defaults)
        #expect(reloaded.roots.map(\.name) == ["Music", "Sets", "Radio", "Sub"])
    }

    @Test func packagesAreNotFolders() {
        let dir = TempDir()
        let library = makeLibrary(dir, root: dir.folder("Music"))
        let bundle = dir.folder("Project.app")
        #expect(!library.addRoots([bundle]))
    }

    @Test func folderDroppedOnRowIsAddedNotMoved() async {
        let dir = TempDir()
        let music = dir.folder("Music")
        let target = dir.folder("Music/Target")
        let sets = dir.folder("Sets")
        let library = makeLibrary(dir, root: music)
        #expect(library.drop([sets], onFolder: target, copy: false))
        await settle()
        #expect(FileManager.default.fileExists(atPath: sets.path))  // not moved
        #expect(library.roots.map(\.name) == ["Music", "Sets"])
    }

    @Test func onlyTracksFromTheListAreMoved() async {
        let dir = TempDir()
        let music = dir.folder("Music")
        let target = dir.folder("Target")
        let listed = dir.file("listed.mp3", in: music)
        let fromFinder = dir.file("finder.mp3", in: dir.folder("Downloads"))
        let library = makeLibrary(dir, root: music)

        // A file dragged in from Finder is ignored.
        #expect(!library.drop([fromFinder], onFolder: target, copy: false))
        await settle()
        #expect(FileManager.default.fileExists(atPath: fromFinder.path))

        // A track from the list moves.
        #expect(library.drop([listed, fromFinder], onFolder: target, copy: false))
        await eventually { FileManager.default.fileExists(atPath: target.appendingPathComponent("listed.mp3").path) }
        #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent("listed.mp3").path))
        #expect(FileManager.default.fileExists(atPath: fromFinder.path))
        #expect(!FileManager.default.fileExists(atPath: target.appendingPathComponent("finder.mp3").path))
    }

    @Test func refreshShowsSubfoldersMadeOutside() throws {
        let dir = TempDir()
        let music = dir.folder("Music")
        let a = dir.folder("Music/A")
        let library = makeLibrary(dir, root: music)
        #expect(library.roots[0].children?.map(\.name) == ["A"])

        // Changed outside the app, in a folder that isn't shown (so not watched).
        dir.folder("Music/A/Inner")
        dir.folder("Music/B")
        #expect(library.roots[0].children?.map(\.name) == ["A"])  // still the cached list
        library.refreshFolders()
        #expect(library.roots[0].children?.map(\.name) == ["A", "B"])
        #expect(library.roots[0].children?.first?.children?.map(\.name) == ["Inner"])

        // The shown folder was deleted outside: falls back to the sidebar's first folder.
        library.source = .folder(a)
        try FileManager.default.removeItem(at: a)
        library.refreshFolders()
        #expect(library.source == .folder(music))
        #expect(library.roots[0].children?.map(\.name) == ["B"])
    }

    // MARK: Folder watching

    @Test func picksUpChangesMadeInFinder() async throws {
        let dir = TempDir()
        let music = dir.folder("Music")
        let a = dir.file("a.mp3", in: music)
        let library = makeLibrary(dir, root: music)
        let rowID = library.tracks[0].id

        dir.file("b.mp3", in: music)
        await eventually { names(library) == ["a.mp3", "b.mp3"] }
        #expect(names(library) == ["a.mp3", "b.mp3"])
        #expect(library.tracks[0].id == rowID)  // existing rows are kept

        try FileManager.default.moveItem(at: a, to: music.appendingPathComponent("c.mp3"))
        await eventually { names(library) == ["b.mp3", "c.mp3"] }
        #expect(names(library) == ["b.mp3", "c.mp3"])
    }

    @Test func shownFolderDeletedOutsideFallsBackToRoot() async throws {
        let dir = TempDir()
        let music = dir.folder("Music")
        let sub = dir.folder("Music/Sub")
        let library = makeLibrary(dir, root: music)
        library.source = .folder(sub)
        try FileManager.default.removeItem(at: sub)
        await eventually { library.source == .folder(music) }
        #expect(library.source == .folder(music))
    }
}
