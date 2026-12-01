import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var library: LibraryModel
    @AppStorage("showFolders") private var showFolders = true
    @AppStorage("showPlaylists") private var showPlaylists = true
    @AppStorage("showRekordbox") private var showRekordbox = true
    @AppStorage("showArtwork") private var showArtwork = true
    @AppStorage("showBeatStrip") private var showBeatStrip = true
    // Pane widths: start at the minimum, remembered after resizing.
    @AppStorage("foldersWidth") private var foldersWidth = 160.0
    @AppStorage("playlistsWidth") private var playlistsWidth = 150.0
    @AppStorage("rekordboxWidth") private var rekordboxWidth = 150.0

    var body: some View {
        VStack(spacing: 0) {
            DecksBar()
            HStack(spacing: 0) {
                IconBar(items: [
                    .init(name: "Folders", icon: "folder", key: "1", isOn: $showFolders),
                    .init(name: "Playlists", icon: "music.note.list", key: "2", isOn: $showPlaylists),
                    .init(name: "Rekordbox", icon: "opticaldisc", key: "3", isOn: $showRekordbox),
                    .init(name: "Album Art", icon: "photo", key: "4", isOn: $showArtwork),
                    .init(name: "Beat Waveforms", icon: "waveform", key: "5", isOn: $showBeatStrip),
                ])
                Divider()
                HStack(spacing: 0) {
                    if showFolders {
                        FoldersPane().frame(width: foldersWidth)
                        PaneResizer(width: $foldersWidth, range: 160...420, defaultWidth: 160)
                    }
                    if showPlaylists {
                        PlaylistsPane().frame(width: playlistsWidth)
                        PaneResizer(width: $playlistsWidth, range: 150...360, defaultWidth: 150)
                    }
                    if showRekordbox {
                        RekordboxPane().frame(width: rekordboxWidth)
                        PaneResizer(width: $rekordboxWidth, range: 150...360, defaultWidth: 150)
                    }
                    TrackListView()
                        .frame(minWidth: 380, maxWidth: .infinity)
                        .inspector(isPresented: $showArtwork) {
                            NowPlayingView()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(Theme.current.sidebar ?? .clear)
                                .inspectorColumnWidth(min: 220, ideal: 280, max: 420)
                        }
                }
            }
        }
        .themeWindowBackground()
        .navigationTitle(library.title)
        .alert("Couldn't Complete the Operation", isPresented: Binding(
            get: { library.fileError != nil }, set: { if !$0 { library.fileError = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(library.fileError ?? "")
        }
    }
}

/// Divider between panes: drag to resize, double-click to snap back to the minimum width.
struct PaneResizer: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    let defaultWidth: Double
    @State private var dragStart: Double?
    @State private var isHovering = false

    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(width: 1)
            .overlay {
                // Wider, invisible grab area centered on the line.
                Color.clear
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        guard hovering != isHovering else { return }
                        isHovering = hovering
                        if hovering { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                let start = dragStart ?? width
                                dragStart = start
                                width = min(range.upperBound, max(range.lowerBound, start + value.translation.width))
                            }
                            .onEnded { _ in dragStart = nil }
                    )
                    .onTapGesture(count: 2) { width = defaultWidth }
            }
            .zIndex(1)
    }
}

/// Narrow vertical strip of icon toggles that show or hide the panes (⌘1–⌘4).
struct IconBar: View {
    struct Item: Identifiable {
        let name: String
        let icon: String
        let key: KeyEquivalent
        var isOn: Binding<Bool>
        var id: String { name }
    }

    let items: [Item]
    @EnvironmentObject private var engine: DeckEngine

    var body: some View {
        VStack(spacing: 6) {
            // Player / DJ mode
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { engine.djMode.toggle() }
            } label: {
                Image(systemName: engine.djMode ? "dial.medium.fill" : "play.square.fill")
                    .font(.system(size: 16))
                    .frame(width: 32, height: 32)
                    .foregroundStyle(.white)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(engine.djMode ? Color.purple : Color.accentColor)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("0", modifiers: .command)
            .help(engine.djMode ? "DJ mode — switch to Player mode (⌘0)" : "Player mode — switch to DJ mode (⌘0)")
            Divider().frame(width: 28).padding(.vertical, 2)

            ForEach(items) { item in
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { item.isOn.wrappedValue.toggle() }
                } label: {
                    Image(systemName: item.icon)
                        .font(.system(size: 15))
                        .frame(width: 32, height: 32)
                        .foregroundStyle(item.isOn.wrappedValue ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(item.isOn.wrappedValue ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.clear))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(item.key, modifiers: .command)
                .help(Text(verbatim: "\(item.isOn.wrappedValue ? "Hide" : "Show") \(item.name) (⌘\(item.key.character))"))
            }
            Spacer()
        }
        .padding(.top, 10)
        .frame(width: 46)
        .themeBar()
    }
}

// MARK: - Panes

/// A titled column with an optional button in its header.
struct Pane<Accessory: View, Content: View>: View {
    let title: String
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Spacer()
                accessory
                    .buttonStyle(.borderless)
                    .labelStyle(.iconOnly)
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            Divider()
            content
                .frame(maxHeight: .infinity)
        }
    }
}

struct FoldersPane: View {
    @EnvironmentObject private var library: LibraryModel
    @State private var dropTarget: URL?
    @State private var prompt: NamePrompt?
    @State private var isListTargeted = false

    private var selection: Binding<URL?> {
        Binding(
            get: {
                guard case .folder(let url) = library.source else { return nil }
                return url
            },
            set: { if let url = $0 { library.source = .folder(url) } }
        )
    }

    var body: some View {
        Pane(title: "Folders") {
            Button { library.refreshFolders() } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .help("Refresh folders (for changes made outside the app)")
            Button { library.addFolder() } label: { Label("Add Folder…", systemImage: "plus") }
                .help("Add Folder…")
        } content: {
            List(selection: selection) {
                ForEach(library.roots) { root in
                    OutlineGroup(root, children: \.children) { node in
                        FolderRow(name: node.name, isRoot: node == root, isTargeted: dropTarget == node.url)
                            .tag(node.url)
                            .dropDestination(for: URL.self) { urls, _ in
                                dropTarget = nil
                                return library.drop(urls, onFolder: node.url,
                                                    copy: NSEvent.modifierFlags.contains(.option))
                            } isTargeted: { targeted in
                                if targeted {
                                    dropTarget = node.url
                                } else if dropTarget == node.url {
                                    dropTarget = nil
                                }
                            }
                            .contextMenu { menu(node, isRoot: node == root) }
                    }
                }
            }
            .listStyle(.sidebar)
            .themeListBackground(Theme.current.sidebar)
            // Folders dragged in from Finder are added to the sidebar.
            .dropDestination(for: URL.self) { urls, _ in
                library.addRoots(urls)
            } isTargeted: { isListTargeted = $0 }
            .overlay {
                if isListTargeted && dropTarget == nil {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.accentColor.opacity(0.08))
                        )
                        .overlay(alignment: .bottom) {
                            Label("Add to Sidebar", systemImage: "plus.circle.fill")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(.tint)
                                .padding(.bottom, 14)
                        }
                        .padding(6)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: isListTargeted && dropTarget == nil)
        }
        .namePrompt($prompt)
    }

    @ViewBuilder
    private func menu(_ node: FolderNode, isRoot: Bool) -> some View {
        Button("New Folder…") {
            prompt = NamePrompt(title: "New Folder", action: "Create", name: "untitled folder") {
                library.newFolder(named: $0, in: node.url)
            }
        }
        if !isRoot {
            Button("Rename…") {
                prompt = NamePrompt(title: "Rename Folder", action: "Rename", name: node.name) {
                    library.rename(node.url, to: $0)
                }
            }
        }
        Divider()
        Button("Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([node.url])
        }
        Divider()
        if isRoot {
            Button("Remove from Sidebar") { library.removeRoot(node.url) }
        } else {
            Button("Move to Trash") { library.moveToTrash([node.url]) }
        }
    }
}

/// A folder in the sidebar; lights up while tracks are dragged over it.
struct FolderRow: View {
    let name: String
    let isRoot: Bool
    let isTargeted: Bool

    var body: some View {
        Label(name, systemImage: isRoot ? "folder.fill" : "folder")
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.accentColor.opacity(isTargeted ? 0.28 : 0))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: isTargeted ? 1.5 : 0)
                    )
                    .padding(.horizontal, -6)
                    .padding(.vertical, -3)
            }
            .animation(.easeOut(duration: 0.15), value: isTargeted)
    }
}

/// A one-field "name" alert (new folder, rename folder or file).
struct NamePrompt: Identifiable {
    let id = UUID()
    var title: String
    var action: String
    var name: String
    var onSubmit: (String) -> Void
}

extension View {
    func namePrompt(_ prompt: Binding<NamePrompt?>) -> some View {
        modifier(NamePromptModifier(prompt: prompt))
    }
}

private struct NamePromptModifier: ViewModifier {
    @Binding var prompt: NamePrompt?
    @State private var text = ""

    func body(content: Content) -> some View {
        content
            .alert(prompt?.title ?? "", isPresented: Binding(
                get: { prompt != nil }, set: { if !$0 { prompt = nil } }
            ), presenting: prompt) { p in
                TextField("Name", text: $text)
                Button(p.action) { p.onSubmit(text) }
                    .keyboardShortcut(.defaultAction)
                Button("Cancel", role: .cancel) {}
            }
            .onChange(of: prompt?.id) { text = prompt?.name ?? "" }
    }
}

struct PlaylistsPane: View {
    @EnvironmentObject private var library: LibraryModel
    @State private var renaming: Playlist.ID?
    @State private var newName = ""
    @State private var dropTarget: Playlist.ID?
    @State private var justDropped: Playlist.ID?
    @State private var isListTargeted = false

    private var selection: Binding<Playlist.ID?> {
        Binding(
            get: { library.currentPlaylistID },
            set: { if let id = $0 { library.source = .playlist(id) } }
        )
    }

    var body: some View {
        Pane(title: "Playlists") {
            Button {
                let id = library.createPlaylist()
                library.source = .playlist(id)
                startRename(id)
            } label: {
                Label("New Playlist", systemImage: "plus")
            }
            .help("New Playlist")
        } content: {
            List(selection: selection) {
                ForEach(library.playlists) { playlist in
                    PlaylistRow(
                        playlist: playlist,
                        isTargeted: dropTarget == playlist.id,
                        justDropped: justDropped == playlist.id
                    )
                        .tag(playlist.id)
                        .dropDestination(for: URL.self) { urls, _ in
                            library.add(urls, to: playlist.id)
                            confirmDrop(on: playlist.id)
                            return true
                        } isTargeted: { targeted in
                            if targeted {
                                dropTarget = playlist.id
                            } else if dropTarget == playlist.id {
                                dropTarget = nil
                            }
                        }
                        .contextMenu {
                            Button("Rename…") { startRename(playlist.id) }
                            Button("Delete", role: .destructive) { library.deletePlaylist(playlist.id) }
                        }
                }
            }
            .listStyle(.sidebar)
            .themeListBackground(Theme.current.sidebar)
            .dropDestination(for: URL.self) { urls, _ in
                // Dropping on empty space creates a new playlist.
                let id = library.createPlaylist(with: urls)
                library.source = .playlist(id)
                confirmDrop(on: id)
                return true
            } isTargeted: { isListTargeted = $0 }
            .overlay {
                if isListTargeted && dropTarget == nil {
                    // Hovering empty space: a drop here makes a new playlist.
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.accentColor.opacity(0.08))
                        )
                        .overlay(alignment: .bottom) {
                            Label("New Playlist", systemImage: "plus.circle.fill")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(.tint)
                                .padding(.bottom, 14)
                        }
                        .padding(6)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: isListTargeted && dropTarget == nil)
            .overlay {
                if library.playlists.isEmpty && !isListTargeted {
                    Text("Click + or drop tracks here to make a playlist.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                        .allowsHitTesting(false)
                }
            }
        }
        .alert("Rename Playlist", isPresented: Binding(
            get: { renaming != nil }, set: { if !$0 { renaming = nil } }
        )) {
            TextField("Name", text: $newName)
            Button("Rename") {
                if let id = renaming { library.renamePlaylist(id, to: newName) }
            }
            .keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) {}
        }
    }

    private func confirmDrop(on id: Playlist.ID) {
        dropTarget = nil
        justDropped = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            if justDropped == id { justDropped = nil }
        }
    }

    private func startRename(_ id: Playlist.ID) {
        newName = library.playlists.first { $0.id == id }?.name ?? ""
        renaming = id
    }
}

/// A playlist in the sidebar: lights up while a track is dragged over it, and briefly
/// shows a checkmark after a drop.
struct PlaylistRow: View {
    let playlist: Playlist
    let isTargeted: Bool
    let justDropped: Bool

    var body: some View {
        HStack(spacing: 6) {
            Label(playlist.name, systemImage: "music.note.list")
                .symbolEffect(.bounce, value: isTargeted)
            Spacer(minLength: 4)
            if justDropped {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.tint)
                    .transition(.scale.combined(with: .opacity))
            } else if !playlist.paths.isEmpty {
                Text("\(playlist.paths.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.accentColor.opacity(isTargeted ? 0.28 : justDropped ? 0.14 : 0))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: isTargeted ? 1.5 : 0)
                )
                .padding(.horizontal, -6)
                .padding(.vertical, -3)
        }
        .scaleEffect(isTargeted ? 1.03 : 1, anchor: .leading)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isTargeted)
        .animation(.easeOut(duration: 0.3), value: justDropped)
    }
}

struct RekordboxPane: View {
    @EnvironmentObject private var library: LibraryModel

    private var selection: Binding<RBPlaylist.ID?> {
        Binding(
            get: {
                guard case .rekordbox(let id) = library.source else { return nil }
                return id
            },
            set: { if let id = $0 { library.source = .rekordbox(id) } }
        )
    }

    var body: some View {
        Pane(title: "Rekordbox") {
            Button { library.reloadRekordbox() } label: {
                Label("Reload", systemImage: "arrow.clockwise")
            }
            .help("Reload playlists from Rekordbox")
        } content: {
            if let error = library.rbError {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: selection) {
                    OutlineGroup(library.rbPlaylists, children: \.children) { playlist in
                        Label(playlist.name, systemImage: playlist.icon)
                            .tag(playlist.id)
                    }
                }
                .listStyle(.sidebar)
                .themeListBackground(Theme.current.sidebar)
            }
        }
    }
}

// MARK: - Track list

struct TrackListView: View {
    @EnvironmentObject private var library: LibraryModel
    // Not @EnvironmentObject: observing the engine would rebuild the whole list on every
    // crossfader / volume / active-deck change. Only the mode is observed (shared UserDefaults key).
    @Environment(\.deckEngine) private var engineRef
    @AppStorage("djMode") private var djMode = true
    private var engine: DeckEngine { engineRef! }
    @State private var selection = Set<Track.ID>()
    @State private var pendingAction: PendingTrackAction?
    @State private var prompt: NamePrompt?
    /// Row a shift-click range starts from.
    @State private var selectionAnchor: Track.ID?
    @FocusState private var tableFocused: Bool
    @State private var search = ""
    @State private var matchOn = false
    @State private var match: MatchTarget?
    @State private var sortOrder: [TrackSort] = []
    @AppStorage("trackViewMode") private var viewMode: TrackViewMode = .list
    /// Observed for sorting / matching by BPM and key (changes only when a list's info loads).
    @ObservedObject private var infoStore = TrackInfoStore.shared

    /// What the table shows: the list searched, matched and sorted.
    private var rows: [Track] {
        TrackFilter.apply(library.tracks, search: search, match: match, sort: sortOrder.first,
                          info: { infoStore.cached($0) })
    }

    /// Sorting or matching by BPM / key needs them for every track, not just the visible rows.
    private var needsAllInfo: Bool {
        match != nil || sortOrder.first.map { $0.field == .bpm || $0.field == .key } == true
    }

    var body: some View {
        let rows = rows
        VStack(spacing: 0) {
        TrackFilterBar(search: $search, matchOn: $matchOn, match: $match, sortOrder: $sortOrder,
                       viewMode: $viewMode, shown: rows.count, total: library.tracks.count)
        Divider()
        ScrollViewReader { proxy in
        Group {
            if viewMode == .grid {
                TrackGrid(rows: rows, selection: $selection, djMode: djMode, engine: engine,
                          onClick: click, onOpen: { load([$0.id]) },
                          onLoadBadge: loadFromBadge, menu: { trackMenu($0) })
            } else {
                table(rows).id(viewMode)
            }
        }
        .onDeleteCommand {
            if library.currentPlaylistID != nil { library.removeFromCurrentPlaylist(selection) }
        }
        .overlay { emptyState }
        .sheet(item: $pendingAction) { pending in
            pending.action.sheet(pending.track) { tags in
                library.applyTags(tags, to: pending.track.url)
                engine.refreshMetadata(for: pending.track.url)
            }
        }
        .namePrompt($prompt)
        .focused($tableFocused)
        .focusedValue(\.trashTracks, trashAction)
        .onChange(of: selection) {
            setInspected(library, library.tracks.first { selection.contains($0.id) })
        }
        .onChange(of: library.revealRequest) {
            // Select, scroll to, and focus the playing track (from clicking the player's cover).
            guard let request = library.revealRequest,
                  let track = library.tracks.first(where: { $0.url == request.url }) else { return }
            // Hidden by the search or match filter: show the whole list again.
            if !rows.contains(where: { $0.id == track.id }) {
                search = ""
                matchOn = false
            }
            selection = [track.id]
            tableFocused = true
            withAnimation { proxy.scrollTo(track.id, anchor: .center) }
        }
        }
        }
        .onChange(of: needsAllInfo) { preloadIfNeeded() }
        .onChange(of: library.tracks) { preloadIfNeeded() }
    }

    private func preloadIfNeeded() {
        guard needsAllInfo else { return }
        infoStore.preload(library.tracks.filter { !$0.isMissing }.map(\.url))
    }

    private func table(_ rows: [Track]) -> some View {
        Table(of: Track.self, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("") { track in
                HStack(spacing: 3) {
                    TrackColorStripe(track: track)
                    TrackThumbnail(track: track, points: viewMode.thumbnailPoints,
                                   cornerRadius: viewMode == .large ? 5 : 3)
                }
                .modifier(cell(track))
            }
            // Fixed per mode; the table is rebuilt (.id) when the mode changes.
            .width(viewMode == .large ? 48 : 28)
            // Tag and info buttons share a column (a table takes at most 10 columns).
            TableColumn("") { track in
                HStack(spacing: 4) {
                    ForEach(TrackActions.all) { action in
                        Button {
                            pendingAction = PendingTrackAction(action: action, track: track)
                        } label: {
                            Image(systemName: action.systemImage)
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help(action.title)
                        .disabled(track.isMissing)
                    }
                    TrackInfoButton(track: track)
                }
            }
            .width(40)
            TableColumn("") { track in
                if track.isMissing {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                        .help("File not found")
                } else {
                    DeckColumnBadge(track: track, deck: engine.decks[0]) { loadFromBadge(track, engine.decks[0]) }
                }
            }
            .width(22)
            TableColumn("") { track in
                // Empty in player mode (Deck B isn't used).
                if !track.isMissing && djMode {
                    DeckColumnBadge(track: track, deck: engine.decks[1]) { loadFromBadge(track, engine.decks[1]) }
                }
            }
            // Fixed width: the table only applies widths when it first appears, so a width that
            // changes with the mode would get stuck (the B badge then spills into Title).
            .width(22)
            TableColumn("Title", sortUsing: TrackSort(.title)) { track in
                Text(track.title)
                    .foregroundStyle(track.isMissing ? .tertiary : .primary)
                    .modifier(cell(track))
            }
            TableColumn("Artist", sortUsing: TrackSort(.artist)) { Text($0.artist).foregroundStyle(.secondary).modifier(cell($0)) }
            TableColumn("Album", sortUsing: TrackSort(.album)) { Text($0.album).foregroundStyle(.secondary).modifier(cell($0)) }
            TableColumn("BPM", sortUsing: TrackSort(.bpm)) { track in
                TrackBPMCell(track: track).modifier(cell(track))
            }
            .width(52)
            TableColumn("Key", sortUsing: TrackSort(.key)) { track in
                TrackKeyCell(track: track).modifier(cell(track))
            }
            .width(40)
            TableColumn("Time", sortUsing: TrackSort(.time)) { track in
                Text(formatTime(track.duration))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .modifier(cell(track))
            }
            .width(56)
        } rows: {
            ForEach(rows) { track in
                TableRow(track)
            }
        }
        .themeListBackground(Theme.current.window)
        .contextMenu(forSelectionType: Track.ID.self) { ids in
            trackMenu(ids)
        } primaryAction: { ids in
            load(ids)
        }
    }

    @ViewBuilder
    private func trackMenu(_ ids: Set<Track.ID>) -> some View {
        if djMode {
            Button("Load to Deck A") { load(ids, into: engine.decks[0]) }
            Button("Load to Deck B") { load(ids, into: engine.decks[1]) }
        } else {
            Button("Play") { load(ids) }
        }
        Divider()
        if ids.count == 1, let track = library.tracks.first(where: { ids.contains($0.id) }), !track.isMissing {
            ForEach(TrackActions.all) { action in
                Button(action.title) { pendingAction = PendingTrackAction(action: action, track: track) }
            }
        }
        Menu("Add to Playlist") {
            Button("New Playlist") { library.createPlaylist(with: urls(ids)) }
            if !library.playlists.isEmpty { Divider() }
            ForEach(library.playlists) { playlist in
                Button(playlist.name) { library.add(urls(ids), to: playlist.id) }
            }
        }
        if library.currentPlaylistID != nil {
            Button("Remove from Playlist") { library.removeFromCurrentPlaylist(ids) }
        }
        Divider()
        let files = existingFiles(ids)
        if library.canEditFiles {
            if files.count == 1, let file = files.first {
                Button("Rename…") { rename(file) }
            }
            Button("Move to Folder…") {
                if let folder = library.chooseFolder(prompt: "Move") {
                    library.transfer(files, to: folder, copy: false)
                }
            }
            .disabled(files.isEmpty)
        }
        Button("Copy to Folder…") {
            if let folder = library.chooseFolder(prompt: "Copy") {
                library.transfer(files, to: folder, copy: true)
            }
        }
        .disabled(files.isEmpty)
        Button("Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting(urls(ids))
        }
        if library.canEditFiles {
            Divider()
            Button("Move to Trash") { library.moveToTrash(files) }
                .disabled(files.isEmpty)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !library.tracks.isEmpty && rows.isEmpty {
            if !search.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                ContentUnavailableView(
                    "No Matching Tracks", systemImage: "dial.medium",
                    description: Text("Nothing here mixes with the active deck's key and tempo. Turn off Match to see every track."))
            }
        } else if library.tracks.isEmpty {
            switch library.source {
            case .folder:
                ContentUnavailableView(
                    "No Audio Files", systemImage: "music.note",
                    description: Text("This folder has no audio files."))
            case .playlist:
                ContentUnavailableView(
                    "Empty Playlist", systemImage: "music.note.list",
                    description: Text("Drag tracks onto the playlist, or right-click tracks and choose Add to Playlist."))
            case .rekordbox(let id):
                switch library.rbPlaylist(id)?.kind {
                case .folder:
                    ContentUnavailableView("Rekordbox Folder", systemImage: "folder",
                        description: Text("Pick a playlist inside this folder."))
                case .smart:
                    ContentUnavailableView("Smart Playlist", systemImage: "gearshape",
                        description: Text("Rekordbox smart playlists aren't supported yet."))
                default:
                    ContentUnavailableView("Empty Playlist", systemImage: "music.note.list")
                }
            case nil:
                ContentUnavailableView(
                    "Nothing Selected", systemImage: "music.note",
                    description: Text("Pick a folder or playlist."))
            }
        }
    }

    private func cell(_ track: Track) -> TrackCell {
        TrackCell(track: track, onClick: { click(track) }, onDoubleClick: { load([track.id]) })
    }

    /// Clicks on text cells. Those cells are draggable (for the custom drag preview), which keeps
    /// the click from reaching the table, so selection is handled here, matching the usual rules.
    private func click(_ track: Track) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if selection.contains(track.id) { selection.remove(track.id) } else { selection.insert(track.id) }
        } else if flags.contains(.shift), let anchor = selectionAnchor,
                  case let shown = rows,
                  let from = shown.firstIndex(where: { $0.id == anchor }),
                  let to = shown.firstIndex(where: { $0.id == track.id }) {
            selection = Set(shown[min(from, to)...max(from, to)].map(\.id))
            tableFocused = true
            return
        } else {
            selection = [track.id]
        }
        selectionAnchor = track.id
        tableFocused = true
    }

    private func urls(_ ids: Set<Track.ID>) -> [URL] {
        library.tracks.filter { ids.contains($0.id) }.map(\.url)
    }

    /// The selected files that exist, each once (a playlist can list a file twice).
    private func existingFiles(_ ids: Set<Track.ID>) -> [URL] {
        var seen = Set<URL>()
        return library.tracks
            .filter { ids.contains($0.id) && !$0.isMissing }
            .map(\.url)
            .filter { seen.insert($0).inserted }
    }

    private func rename(_ file: URL) {
        prompt = NamePrompt(title: "Rename File", action: "Rename",
                            name: file.deletingPathExtension().lastPathComponent) {
            library.rename(file, to: $0)
        }
    }

    /// Edit → Move to Trash (⌘⌫), while the list has focus and the selection can be edited.
    private var trashAction: TrashAction? {
        let files = existingFiles(selection)
        guard library.canEditFiles, !files.isEmpty else { return nil }
        return TrashAction { library.moveToTrash(files) }
    }

    /// Click on a faint A/B badge. Refuses (beep) if that deck is playing another track,
    /// so a stray click can't replace what's on air.
    private func loadFromBadge(_ track: Track, _ deck: Deck) {
        guard deck.track?.url != track.url else { return }
        if deck.isPlaying {
            NSSound.beep()
            return
        }
        engine.load(track, from: library.source, into: deck)
    }

    /// Loads into the given deck, or (double-click) into whichever deck isn't playing.
    private func load(_ ids: Set<Track.ID>, into deck: Deck? = nil) {
        guard let track = library.tracks.first(where: { ids.contains($0.id) }), !track.isMissing else { return }
        // Player mode plays on through the list as shown (searched / sorted).
        engine.load(track, from: library.source, into: deck, queue: rows.filter { !$0.isMissing })
    }
}

// MARK: - Album art panel

/// Right-hand inspector: the track selected in the list, or (with nothing selected) the
/// track on the last-used deck.
struct NowPlayingView: View {
    @EnvironmentObject private var engine: DeckEngine
    @ObservedObject private var inspection = Inspection.shared

    var body: some View {
        if let track = inspection.track {
            TrackInspector(track: track, deck: nil, refresh: inspection.tagsVersion)
        } else {
            ActiveDeckInspector(deck: engine.activeDeck, refresh: inspection.tagsVersion)
        }
    }
}

private struct ActiveDeckInspector: View {
    @ObservedObject var deck: Deck
    let refresh: Int

    var body: some View {
        if let track = deck.track {
            TrackInspector(track: track, deck: deck, refresh: refresh)
        } else {
            ContentUnavailableView("No Track Selected", systemImage: "music.note",
                                   description: Text("Select a track in the list to see its details."))
        }
    }
}

struct TrackInspector: View {
    let track: Track
    /// Set when showing a deck's track (adds a "DECK A" label).
    let deck: Deck?
    let refresh: Int

    enum Tab: String, CaseIterable { case tags = "Tags", file = "File" }

    @AppStorage("inspectorTab") private var tab: Tab = .tags
    @State private var details: FileDetails?
    @State private var artwork: NSImage?
    @State private var tint: Color?
    @State private var error: String?

    private func tag(_ key: String) -> String? {
        details?.tags.first { $0.key == key }?.value
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let deck {
                    Text("DECK \(deck.name)")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(deck.color, in: Capsule())
                }

                ArtworkView(image: artwork, cornerRadius: 10)
                    .aspectRatio(1, contentMode: .fit)
                    .shadow(color: .black.opacity(0.25), radius: 12, y: 6)

                VStack(spacing: 3) {
                    let artist = tag("Artist") ?? track.artist
                    if !artist.isEmpty {
                        Text(artist).foregroundStyle(.secondary).copyable(artist)
                    }
                    let title = tag("Title") ?? track.title
                    Text(title)
                        .font(.title3.weight(.semibold))
                        .copyable(title)
                }
                .multilineTextAlignment(.center)
                // Not .textSelection: see InfoGrid.selectable.

                Picker("", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Group {
                    if track.isMissing {
                        Label("File not found", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.secondary)
                    } else if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.callout)
                    } else if let details {
                        switch tab {
                        case .tags:
                            InfoGrid(rows: details.tags.map { ($0.key, $0.value) }, empty: "This file has no tags.", selectable: false)
                        case .file:
                            VStack(alignment: .leading, spacing: 10) {
                                InfoGrid(rows: fileInfoRows(details, url: track.url), selectable: false)
                                Text(track.url.path)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .copyable(track.url.path)
                                Button("Show in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([track.url])
                                }
                                .controlSize(.small)
                            }
                        }
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(18)
        }
        .background(alignment: .top) {
            if let tint {
                LinearGradient(colors: [tint.opacity(0.4), tint.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 420)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.5), value: tint)
        // Re-read when the track changes or its tags are rewritten. The short pause avoids
        // reading every file while arrowing quickly through the list.
        .task(id: "\(track.url.path)#\(refresh)") {
            details = nil
            error = nil
            artwork = nil
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            guard !track.isMissing else { tint = nil; return }
            async let art = Metadata.artwork(for: track.url)
            do {
                let result = try await TagReader.read(track.url)
                guard !Task.isCancelled else { return }
                details = result
            } catch {
                guard !Task.isCancelled else { return }
                self.error = "Couldn't read the file: \(error.localizedDescription)"
            }
            let image = await art
            guard !Task.isCancelled else { return }
            artwork = image
            tint = image.flatMap(ArtColor.accent).map { Color(nsColor: $0) }
        }
    }
}

/// One deck's column in the track list: a faint letter on every row (click to load onto that
/// deck), shown in the deck's color while the track is loaded there and filled while it plays.
struct DeckColumnBadge: View {
    let track: Track
    @ObservedObject var deck: Deck
    let load: () -> Void

    private var isLoaded: Bool { deck.track?.url == track.url }

    var body: some View {
        Button(action: load) {
            Text(deck.name)
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .foregroundStyle(foreground)
                .frame(width: 18, height: 18)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(background)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(track.isMissing)
        .help(isLoaded ? "Loaded on Deck \(deck.name)" : "Load to Deck \(deck.name)")
    }

    private var foreground: Color {
        if isLoaded { return deck.isPlaying ? .white : deck.color }
        return Color.secondary.opacity(0.35)
    }

    private var background: Color {
        if isLoaded { return deck.isPlaying ? deck.color : deck.color.opacity(0.18) }
        return Color.secondary.opacity(0.07)
    }
}

struct ArtworkView: View {
    let image: NSImage?
    var cornerRadius: CGFloat = 6

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle().fill(.quaternary)
                Image(systemName: "music.note")
                    .resizable()
                    .scaledToFit()
                    .padding(.all, 12)
                    .frame(maxWidth: 64, maxHeight: 64)
                    .foregroundStyle(.secondary)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

// MARK: - Track dragging

/// A track-list text cell: drag it to get the translucent track card; click / double-click
/// are passed back to the list (see `TrackListView.click`).
struct TrackCell: ViewModifier {
    let track: Track
    let onClick: () -> Void
    let onDoubleClick: () -> Void

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .draggable(track.url) {
                TrackDragPreview(track: track)
            }
            .simultaneousGesture(TapGesture(count: 2).onEnded(onDoubleClick))
            .simultaneousGesture(TapGesture(count: 1).onEnded(onClick))
    }
}

struct TrackDragPreview: View {
    let track: Track

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "music.note")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .font(.callout.weight(.semibold))
                Text([track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " — "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 12)
            Text(formatTime(track.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(width: 360)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1)
        )
        .opacity(0.85)
    }
}

@MainActor
func setInspected(_ library: LibraryModel, _ track: Track?) {
    if Inspection.shared.track?.id != track?.id { Inspection.shared.track = track }
}

private struct DeckEngineKey: EnvironmentKey {
    static let defaultValue: DeckEngine? = nil
}

extension EnvironmentValues {
    /// The deck engine without observing it (for views that only call into it).
    var deckEngine: DeckEngine? {
        get { self[DeckEngineKey.self] }
        set { self[DeckEngineKey.self] = newValue }
    }
}
