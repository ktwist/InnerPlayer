import SwiftUI

/// An extra action on one track, shown as a button in the track list and in its right-click menu, that
/// opens a sheet. The app itself has none; optional modules compiled in (see Package.swift) register theirs
/// at launch.
struct TrackAction: Identifiable {
    let id: String
    /// Menu item and button tooltip, e.g. "Do Something…".
    let title: String
    /// SF Symbol for the track-list button.
    let systemImage: String
    /// The sheet's content. It calls `tagsWritten` after changing the file's tags, so the list updates.
    let sheet: (_ track: Track, _ tagsWritten: @escaping (TagSet) -> Void) -> AnyView
}

@MainActor
enum TrackActions {
    private(set) static var all: [TrackAction] = []

    static func register(_ action: TrackAction) {
        all.removeAll { $0.id == action.id }
        all.append(action)
    }
}

/// A track action about to open its sheet.
struct PendingTrackAction: Identifiable {
    let action: TrackAction
    let track: Track
    var id: String { "\(action.id)|\(track.url.path)" }
}
