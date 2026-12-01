import SwiftUI

/// Track list as cover tiles. Selection, clicks, drag and the right-click menu behave like the
/// table's (shared from `TrackListView`); arrow-key navigation is table-only.
struct TrackGrid<Menu: View>: View {
    let rows: [Track]
    @Binding var selection: Set<Track.ID>
    let djMode: Bool
    let engine: DeckEngine
    let onClick: (Track) -> Void
    let onOpen: (Track) -> Void
    let onLoadBadge: (Track, Deck) -> Void
    @ViewBuilder let menu: (Set<Track.ID>) -> Menu

    /// Cover size of a tile.
    static var tile: CGFloat { 150 }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.tile + 12, maximum: Self.tile + 12), spacing: 10)],
                      spacing: 12) {
                ForEach(rows) { track in
                    TrackTile(track: track, isSelected: selection.contains(track.id), djMode: djMode,
                              engine: engine, onLoadBadge: onLoadBadge)
                        .modifier(TrackCell(track: track, onClick: { onClick(track) }, onDoubleClick: { onOpen(track) }))
                        // Right-click on a selected tile acts on the whole selection, like the table.
                        .contextMenu { menu(selection.contains(track.id) ? selection : [track.id]) }
                        .id(track.id)
                }
            }
            .padding(14)
        }
        .background(Theme.current.window ?? Color(nsColor: .controlBackgroundColor))
        // Focusable (without a ring) so ⌘⌫ and Delete reach the list like in the table.
        .focusable()
        .focusEffectDisabled()
    }
}

/// One cover tile: art with key / BPM and the A / B deck badges on it, then title and artist.
struct TrackTile: View {
    let track: Track
    let isSelected: Bool
    let djMode: Bool
    let engine: DeckEngine
    let onLoadBadge: (Track, Deck) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TrackThumbnail(track: track, points: TrackGrid<EmptyView>.tile, cornerRadius: 8)
                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                .overlay(alignment: .bottomLeading) {
                    TrackKeyBPMBadge(track: track).padding(6)
                }
                .overlay(alignment: .topTrailing) {
                    if !track.isMissing {
                        HStack(spacing: 3) {
                            DeckColumnBadge(track: track, deck: engine.decks[0]) { onLoadBadge(track, engine.decks[0]) }
                            if djMode {
                                DeckColumnBadge(track: track, deck: engine.decks[1]) { onLoadBadge(track, engine.decks[1]) }
                            }
                        }
                        .padding(3)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .padding(6)
                    }
                }
                .overlay {
                    if track.isMissing {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.title2)
                            .foregroundStyle(.white.opacity(0.8))
                            .help("File not found")
                    }
                }

            HStack(alignment: .top, spacing: 5) {
                TrackColorStripe(track: track)
                    .frame(height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(track.isMissing ? .tertiary : .primary)
                    Text(track.artist.isEmpty ? " " : track.artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
        }
        .frame(width: TrackGrid<EmptyView>.tile)
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.3) : .clear)
        )
        .help(track.artist.isEmpty ? track.title : "\(track.title) — \(track.artist)")
    }
}
