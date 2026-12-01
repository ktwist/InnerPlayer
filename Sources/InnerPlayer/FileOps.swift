import AppKit

/// File management: rename, move or copy to a folder, move to Trash, new folder.
/// Playlists, the list shown and the decks follow renamed and moved files (`applyMoves`).
extension LibraryModel {
    /// Rekordbox tracks can only be copied: renaming or moving them would break Rekordbox's links.
    var canEditFiles: Bool {
        switch source {
        case .folder, .playlist: return true
        case .rekordbox, nil: return false
        }
    }

    // MARK: Rename

    /// Renames a file (keeping its extension) or a folder.
    func rename(_ url: URL, to name: String) {
        guard let name = validName(name) else { return }
        let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        var dest = url.deletingLastPathComponent().appendingPathComponent(name, isDirectory: isFolder)
        let ext = url.pathExtension
        if !isFolder, !ext.isEmpty, dest.pathExtension.lowercased() != ext.lowercased() {
            dest.appendPathExtension(ext)
        }
        guard dest.path != url.path else { return }
        // A change of case only ("song" → "Song") is the same file on a case-insensitive disk.
        let caseOnly = dest.path.lowercased() == url.path.lowercased()
        if !caseOnly, FileManager.default.fileExists(atPath: dest.path) {
            fileError = "“\(dest.lastPathComponent)” already exists."
            return
        }
        do {
            try FileManager.default.moveItem(at: url, to: dest)
            applyMoves([url: dest])
        } catch {
            fileError = error.localizedDescription
        }
    }

    // MARK: Move / copy

    /// Moves or copies files (or folders) into `folder`, off the main thread. Existing files are
    /// never replaced.
    func transfer(_ urls: [URL], to folder: URL, copy: Bool) {
        let items = urls.filter { url in
            if remap(folder, from: url, to: url) != nil { return false }  // a folder into itself
            return copy || url.deletingLastPathComponent().path != folder.path
        }
        guard !items.isEmpty else { return }
        Task {
            let (moves, errors) = await Task.detached { () -> ([URL: URL], [String]) in
                let fm = FileManager()
                var moves: [URL: URL] = [:], errors: [String] = []
                for url in items {
                    let dest = folder.appendingPathComponent(url.lastPathComponent)
                    if fm.fileExists(atPath: dest.path) {
                        errors.append("“\(url.lastPathComponent)” already exists in “\(folder.lastPathComponent)”.")
                        continue
                    }
                    do {
                        if copy {
                            try fm.copyItem(at: url, to: dest)
                        } else {
                            try fm.moveItem(at: url, to: dest)
                            moves[url] = dest
                        }
                    } catch {
                        errors.append(error.localizedDescription)
                    }
                }
                return (moves, errors)
            }.value
            if !errors.isEmpty { fileError = errors.joined(separator: "\n") }
            if moves.isEmpty {
                refreshFolderTree()
                refreshTracks()
            } else {
                applyMoves(moves)
            }
        }
    }

    /// Tracks dragged onto a sidebar folder: moved there (or copied). Only tracks dragged from the
    /// app's own list count: files dragged in from Finder are never moved, and folders dragged in
    /// from Finder are added to the sidebar instead. Rekordbox tracks are always copied.
    @discardableResult
    func drop(_ urls: [URL], onFolder folder: URL, copy: Bool) -> Bool {
        if addRoots(urls) { return true }
        let listed = Set(tracks.filter { !$0.isMissing }.map(\.url.path))
        let fromList = urls.filter { listed.contains($0.path) }
        guard !fromList.isEmpty else { return false }
        var copy = copy
        if case .rekordbox = source { copy = true }
        transfer(fromList, to: folder, copy: copy)
        return true
    }

    // MARK: Trash

    /// Moves files or folders to the Trash (Finder's Put Back restores them). Refuses anything
    /// playing on a deck.
    func moveToTrash(_ urls: [URL]) {
        if let onAir = urls.first(where: isOnAir) {
            fileError = "“\(onAir.lastPathComponent)” is playing on a deck. Stop it first."
            return
        }
        var errors: [String] = []
        for url in urls {
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            } catch {
                errors.append(error.localizedDescription)
            }
        }
        if !errors.isEmpty { fileError = errors.joined(separator: "\n") }
        refreshFolderTree()
        if case .folder(let shown) = source,
           let trashed = urls.first(where: { remap(shown, from: $0, to: $0) != nil }) {
            source = .folder(trashed.deletingLastPathComponent())
        } else {
            refreshTracks()
        }
    }

    // MARK: Folders

    func newFolder(named name: String, in parent: URL) {
        guard let name = validName(name) else { return }
        let dest = parent.appendingPathComponent(name, isDirectory: true)
        if FileManager.default.fileExists(atPath: dest.path) {
            fileError = "“\(name)” already exists in “\(parent.lastPathComponent)”."
            return
        }
        do {
            try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
            refreshFolderTree()
            source = .folder(dest)
        } catch {
            fileError = error.localizedDescription
        }
    }

    /// Asks for a destination folder, starting in the folder shown.
    func chooseFolder(prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = prompt
        if case .folder(let folder) = source { panel.directoryURL = folder }
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Trimmed name, or nil (with an error) if it can't be a file name.
    private func validName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard !trimmed.contains("/"), !trimmed.contains(":"), !trimmed.hasPrefix(".") else {
            fileError = "“\(trimmed)” can't be used as a name. Avoid “/”, “:” and a leading “.”."
            return nil
        }
        return trimmed
    }
}

/// A real folder (not a file, and not a package such as an .app or .logicx bundle).
func isFolder(_ url: URL) -> Bool {
    let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
    return values?.isDirectory == true && values?.isPackage != true
}
