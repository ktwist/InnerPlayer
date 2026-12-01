import SwiftUI

/// A file's tags and stream info (TagReader).
struct FileDetails: Equatable {
    struct Tag: Hashable {
        let key: String
        let value: String
    }

    var format: String
    var tag_type: String?
    var length: Double?
    var bitrate: Int?
    var bitrate_mode: String?
    var sample_rate: Int?
    var bits_per_sample: Int?
    var channels: Int?
    var tags: [Tag]
}

/// The ⓘ button in the track list. Each row keeps its own popover state.
struct TrackInfoButton: View {
    let track: Track
    @State private var isShown = false

    var body: some View {
        Button {
            isShown.toggle()
        } label: {
            Image(systemName: "info.circle")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .help("Track Info")
        .disabled(track.isMissing)
        .popover(isPresented: $isShown, arrowEdge: .trailing) {
            TrackInfoView(url: track.url)
        }
    }
}

struct TrackInfoView: View {
    let url: URL

    @State private var details: FileDetails?
    @State private var artwork: NSImage?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.callout)
                } else if let details {
                    InfoGrid(title: "Tags", rows: details.tags.map { ($0.key, $0.value) },
                             empty: "This file has no tags.")
                    InfoGrid(title: "File", rows: fileInfoRows(details, url: url))
                } else {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Reading file…").foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Text(url.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(3)
                    Spacer()
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                    .controlSize(.small)
                }
            }
            .padding(18)
        }
        .frame(width: 440)
        .frame(maxHeight: 620)
        .fixedSize(horizontal: false, vertical: true)
        .task {
            async let art = Metadata.artwork(for: url)
            do {
                details = try await TagReader.read(url)
            } catch {
                self.error = "Couldn't read the file: \(error.localizedDescription)"
            }
            artwork = await art
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            ArtworkView(image: artwork, cornerRadius: 6)
                .frame(width: 96, height: 96)
            VStack(alignment: .leading, spacing: 3) {
                Text(tag("Title") ?? url.deletingPathExtension().lastPathComponent)
                    .font(.headline)
                if let artist = tag("Artist") { Text(artist).foregroundStyle(.secondary) }
                if let album = tag("Album") { Text(album).font(.callout).foregroundStyle(.tertiary) }
                if let artwork {
                    Text("Cover \(Int(artwork.size.width))×\(Int(artwork.size.height))")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.top, 4)
                }
            }
            .textSelection(.enabled)
        }
    }

    private func tag(_ key: String) -> String? {
        details?.tags.first { $0.key == key }?.value
    }
}

/// Format, bitrate, sample rate, size and dates for the File tab / section.
func fileInfoRows(_ d: FileDetails, url: URL) -> [(String, String)] {
    let fileValues = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .creationDateKey])
    var rows: [(String, String)] = [("Format", d.format)]
    if let t = d.tag_type { rows.append(("Tag Format", t)) }
    rows.append(("Duration", formatTime(d.length)))
    if let b = d.bitrate {
        rows.append(("Bitrate", "\(b / 1000) kbps" + (d.bitrate_mode.map { " \($0)" } ?? "")))
    }
    if let s = d.sample_rate {
        rows.append(("Sample Rate", String(format: "%.1f kHz", Double(s) / 1000)))
    }
    if let b = d.bits_per_sample { rows.append(("Bit Depth", "\(b)-bit")) }
    if let c = d.channels { rows.append(("Channels", c == 1 ? "Mono" : c == 2 ? "Stereo" : "\(c)")) }
    if let size = fileValues?.fileSize {
        rows.append(("Size", ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)))
    }
    if let date = fileValues?.contentModificationDate {
        rows.append(("Modified", date.formatted(date: .abbreviated, time: .shortened)))
    }
    if let date = fileValues?.creationDate {
        rows.append(("Created", date.formatted(date: .abbreviated, time: .shortened)))
    }
    return rows
}

/// A key/value list (labels right-aligned, values selectable), with an optional heading.
struct InfoGrid: View {
    var title: String? = nil
    let rows: [(String, String)]
    var empty = ""
    /// Drag-selectable values. Off in the inspector: selectable text uses AppKit text fields whose
    /// re-layout inside the always-visible inspector can loop until AppKit stops the app (crash).
    /// Values can still be copied from the right-click menu.
    var selectable = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
            }
            if rows.isEmpty {
                Text(empty).font(.callout).foregroundStyle(.secondary)
            } else {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 5) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        GridRow {
                            Text(row.0)
                                .foregroundStyle(.secondary)
                                .gridColumnAlignment(.trailing)
                            Group {
                                if selectable {
                                    Text(row.1).textSelection(.enabled)
                                } else {
                                    Text(row.1)
                                }
                            }
                            .copyable(row.1)
                            .lineLimit(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.callout)
                    }
                }
            }
        }
    }
}

extension View {
    /// Right-click → Copy for `text`.
    func copyable(_ text: String) -> some View {
        contextMenu {
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }
    }
}
