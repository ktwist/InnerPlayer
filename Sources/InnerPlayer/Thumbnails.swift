import AppKit
import SwiftUI

/// Small cover thumbnails for the track list, cached in memory (downscaled, so a long list
/// doesn't hold full-size covers). Kept off LibraryModel: `version` only changes when tags are
/// written, which is the one time every visible thumbnail should re-check its file.
@MainActor
final class Thumbnails: ObservableObject {
    static let shared = Thumbnails()

    /// Pixel size of the list thumbnails (2x the 20 pt cell).
    nonisolated static let pixelSize = 48
    /// Sizes in use: list rows, large rows (40 pt), grid tiles (up to ~190 pt).
    nonisolated static let sizes = [48, 96, 384]

    /// Pixel side to load for a thumbnail shown `points` wide (2x, rounded up to a stored size).
    nonisolated static func pixelSide(forPoints points: CGFloat) -> Int {
        sizes.first { CGFloat($0) >= points * 2 } ?? sizes.last!
    }

    @Published private(set) var version = 0

    final class Entry {
        let image: NSImage?
        init(_ image: NSImage?) { self.image = image }
    }

    private let cache: NSCache<NSString, Entry> = {
        let c = NSCache<NSString, Entry>()
        c.totalCostLimit = 160 * 1024 * 1024  // bytes of bitmaps; big grid covers are evicted first
        return c
    }()
    private var inFlight: [String: Task<CGImage?, Never>] = [:]

    private static func key(_ url: URL, _ side: Int) -> String { "\(side)|\(url.path)" }

    /// The cached result, if the file has been looked at (an entry with no image means "no art").
    func cached(_ url: URL, side: Int = pixelSize) -> Entry? { cache.object(forKey: Self.key(url, side) as NSString) }

    func image(for url: URL, side: Int = pixelSize) async -> NSImage? {
        if let entry = cached(url, side: side) { return entry.image }
        let key = Self.key(url, side)
        let task = inFlight[key] ?? Task.detached(priority: .utility) { await Self.load(url, side: side) }
        inFlight[key] = task
        let cg = await task.value
        inFlight[key] = nil
        let image = cg.map { NSImage(cgImage: $0, size: NSSize(width: $0.width / 2, height: $0.height / 2)) }
        cache.setObject(Entry(image), forKey: key as NSString, cost: max(1, side * side * 4 * (image == nil ? 0 : 1)))
        return image
    }

    /// The file's artwork may have changed (tags written).
    func invalidate(_ url: URL) {
        for side in Self.sizes { cache.removeObject(forKey: Self.key(url, side) as NSString) }
        version += 1
    }

    nonisolated private static func load(_ url: URL, side: Int) async -> CGImage? {
        guard let art = await Metadata.artwork(for: url) else { return nil }
        return downscale(art, to: side)
    }

    /// Center-cropped square bitmap of `side` pixels.
    nonisolated static func downscale(_ image: NSImage, to side: Int) -> CGImage? {
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              source.width > 0, source.height > 0,
              let ctx = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .high
        let scale = CGFloat(side) / CGFloat(min(source.width, source.height))
        let w = CGFloat(source.width) * scale, h = CGFloat(source.height) * scale
        ctx.draw(source, in: CGRect(x: (CGFloat(side) - w) / 2, y: (CGFloat(side) - h) / 2, width: w, height: h))
        return ctx.makeImage()
    }
}

/// Cover thumbnail: 20 pt in list rows, 40 pt in large rows, a full tile in the grid.
/// Tracks without art get a soft colour from their title, so a grid isn't a wall of grey.
struct TrackThumbnail: View {
    let track: Track
    var points: CGFloat = 20
    var cornerRadius: CGFloat = 3
    @ObservedObject private var store = Thumbnails.shared
    @State private var image: NSImage?

    private var side: Int { Thumbnails.pixelSide(forPoints: points) }

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Rectangle().fill(placeholder)
                Image(systemName: "music.note")
                    .font(.system(size: max(9, points * 0.3)))
                    .foregroundStyle(.white.opacity(points > 30 ? 0.5 : 0.35))
            }
        }
        .frame(width: points, height: points)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: "\(track.url.path)#\(store.version)#\(side)") {
            if let entry = store.cached(track.url, side: side) {
                image = entry.image
                return
            }
            image = nil
            guard !track.isMissing else { return }
            // Skip rows that only flash past while scrolling.
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            let loaded = await store.image(for: track.url, side: side)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }

    private var placeholder: some ShapeStyle {
        var hash: UInt64 = 5381
        for b in track.title.utf8 { hash = hash &* 33 &+ UInt64(b) }
        let hue = Double(hash % 360) / 360
        return LinearGradient(colors: [Color(hue: hue, saturation: 0.45, brightness: 0.45),
                                       Color(hue: (hue + 0.08).truncatingRemainder(dividingBy: 1), saturation: 0.5, brightness: 0.3)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
