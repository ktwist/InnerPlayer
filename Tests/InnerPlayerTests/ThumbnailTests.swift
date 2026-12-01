import AppKit
import Testing
@testable import InnerPlayer

@Suite("Track thumbnails")
struct ThumbnailTests {
    private func image(width: Int, height: Int) -> NSImage {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(rep)
        return image
    }

    @Test func downscalesToSquare() throws {
        let cg = try #require(Thumbnails.downscale(image(width: 1400, height: 1400), to: 48))
        #expect(cg.width == 48 && cg.height == 48)
    }

    @Test func cropsNonSquareArt() throws {
        let cg = try #require(Thumbnails.downscale(image(width: 600, height: 300), to: 48))
        #expect(cg.width == 48 && cg.height == 48)
    }

    @MainActor @Test func cachesMissingArtAndInvalidates() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("none.mp3")
        try Data().write(to: file)

        let store = Thumbnails.shared
        #expect(store.cached(file) == nil)
        #expect(await store.image(for: file) == nil)
        #expect(store.cached(file) != nil)  // "no art" is remembered

        let before = store.version
        store.invalidate(file)
        #expect(store.cached(file) == nil)
        #expect(store.version == before + 1)
    }

    @Test func pixelSideCoversEachViewMode() {
        #expect(Thumbnails.pixelSide(forPoints: 20) == 48)    // list rows
        #expect(Thumbnails.pixelSide(forPoints: 40) == 96)    // large rows
        #expect(Thumbnails.pixelSide(forPoints: 150) == 384)  // grid tiles
        #expect(Thumbnails.pixelSide(forPoints: 400) == 384)  // never bigger than the largest size
    }

    @MainActor @Test func sizesAreCachedSeparatelyAndInvalidatedTogether() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("none.mp3")
        try Data().write(to: file)

        let store = Thumbnails.shared
        _ = await store.image(for: file, side: 48)
        #expect(store.cached(file, side: 48) != nil)
        #expect(store.cached(file, side: 384) == nil)
        _ = await store.image(for: file, side: 384)
        store.invalidate(file)
        #expect(store.cached(file, side: 48) == nil && store.cached(file, side: 384) == nil)
    }
}
