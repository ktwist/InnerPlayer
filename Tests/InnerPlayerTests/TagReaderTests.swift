import AVFoundation
import Foundation
import Testing
@testable import InnerPlayer

@Suite("Tag reader")
struct TagReaderTests {
    // MARK: Builders

    private func synchsafe(_ n: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8(n >> ($0 / 8 * 7) & 0x7F) } }
    private func be32(_ n: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8(n >> $0 & 0xFF) } }
    private func le32(_ n: Int) -> [UInt8] { [0, 8, 16, 24].map { UInt8(n >> $0 & 0xFF) } }

    private func frame(_ id: String, _ body: [UInt8], version: Int) -> [UInt8] {
        let size = version == 4 ? synchsafe(body.count) : be32(body.count)
        return Array(id.utf8) + size + [0, 0] + body
    }

    private func text(_ s: String, encoding: UInt8 = 3) -> [UInt8] {
        switch encoding {
        case 1: return [1, 0xFF, 0xFE] + Array(s.data(using: .utf16LittleEndian)!)
        case 0: return [0] + Array(s.data(using: .isoLatin1)!)
        default: return [3] + Array(s.utf8)
        }
    }

    private func tag(version: Int, _ frames: [[UInt8]], padding: Int = 16) -> Data {
        let body = frames.flatMap { $0 } + [UInt8](repeating: 0, count: padding)
        return Data(Array("ID3".utf8) + [UInt8(version), 0, 0] + synchsafe(body.count) + body)
    }

    private func parse(_ d: Data) -> ID3.Tag? { ID3.parse(header: d.prefix(10), body: d.dropFirst(10)) }

    private func value(_ tags: [FileDetails.Tag], _ key: String) -> String? { tags.first { $0.key == key }?.value }

    // MARK: ID3v2

    @Test func readsID3v23TextFramesInEveryEncoding() throws {
        let d = tag(version: 3, [
            frame("TIT2", text("Café", encoding: 0), version: 3),
            frame("TPE1", text("Ünïcode", encoding: 1), version: 3),
            frame("TBPM", text("124", encoding: 0), version: 3),
            frame("TXXX", [0] + Array("INITIALKEY".utf8) + [0] + Array("8A".utf8), version: 3),
            frame("COMM", [0] + Array("eng".utf8) + [0] + Array("Nice".utf8), version: 3),
            frame("POPM", Array("a@b".utf8) + [0, 196], version: 3),
            frame("APIC", [0, 1, 2, 3], version: 3),
        ])
        let t = try #require(parse(d))
        #expect(t.type == "ID3v2.3")
        #expect(value(t.frames, "Title") == "Café")
        #expect(value(t.frames, "Artist") == "Ünïcode")
        #expect(value(t.frames, "BPM") == "124")
        #expect(value(t.frames, "INITIALKEY") == "8A")
        #expect(value(t.frames, "Comment") == "Nice")
        #expect(value(t.frames, "Rating") == "196/255")
        #expect(!t.frames.contains { $0.key == "APIC" })   // pictures aren't text
        #expect(t.size == d.count)
    }

    @Test func mergesID3v23YearAndDayMonthIntoOneDate() throws {
        let t = try #require(parse(tag(version: 3, [
            frame("TYER", text("2024", encoding: 0), version: 3),
            frame("TDAT", text("1803", encoding: 0), version: 3),
        ])))
        #expect(value(t.frames, "Date") == "2024-03-18")
        #expect(value(t.frames, "Year") == nil)
    }

    @Test func readsID3v24WithSynchsafeSizesAndMultipleValues() throws {
        let long = String(repeating: "x", count: 200)   // > 127 bytes: synchsafe size matters
        let t = try #require(parse(tag(version: 4, [
            frame("TIT2", text(long), version: 4),
            frame("TCON", [3] + Array("House".utf8) + [0] + Array("Deep House".utf8), version: 4),
            frame("TDRC", text("2025-06-01"), version: 4),
            frame("TCOM", text(""), version: 4),   // empty: left out
        ])))
        #expect(t.type == "ID3v2.4")
        #expect(value(t.frames, "Title") == long)
        #expect(value(t.frames, "Genre") == "House, Deep House")
        #expect(value(t.frames, "Date") == "2025-06-01")
        #expect(value(t.frames, "Composer") == nil)
    }

    @Test func readsID3v22ThreeLetterFrames() throws {
        func f22(_ id: String, _ body: [UInt8]) -> [UInt8] {
            Array(id.utf8) + [UInt8(body.count >> 16 & 0xFF), UInt8(body.count >> 8 & 0xFF), UInt8(body.count & 0xFF)] + body
        }
        let t = try #require(parse(tag(version: 2, [f22("TT2", text("Old", encoding: 0)), f22("TP1", text("School", encoding: 0))])))
        #expect(value(t.frames, "Title") == "Old")
        #expect(value(t.frames, "Artist") == "School")
    }

    @Test func readsID3v1() {
        var d = Data("TAG".utf8)
        func field(_ s: String, _ n: Int) -> Data { Data(s.utf8) + Data(count: n - s.utf8.count) }
        d += field("Title", 30) + field("Artist", 30) + field("Album", 30) + field("1999", 4)
        d += field("Comment", 28) + Data([0, 7]) + Data([255])
        let tags = ID3.v1(d)
        #expect(value(tags, "Title") == "Title")
        #expect(value(tags, "Date") == "1999")
        #expect(value(tags, "Comment (ID3v1 Comment)") == "Comment")
        #expect(value(tags, "Track #") == "7")
    }

    // MARK: FLAC, MP3 frames

    @Test func readsFLACStreamInfoAndVorbisComments() {
        // 44100 Hz, 2 channels, 24 bit, 441000 samples, packed into bytes 10...17.
        let packed = 44100 << 44 | (2 - 1) << 41 | (24 - 1) << 36 | 441_000
        let info = FLAC.streamInfo(Data(count: 10) + Data((0..<8).map { UInt8(packed >> (56 - 8 * $0) & 0xFF) }) + Data(count: 16))
        #expect(info?.sampleRate == 44100)
        #expect(info?.channels == 2)
        #expect(info?.bitsPerSample == 24)
        #expect(info?.totalSamples == 441_000)

        let vendor = Array("ref".utf8)
        let entries = ["ARTIST=Someone", "TITLE=Song", "bpm=122"].map { Array($0.utf8) }
        let block = Data(le32(vendor.count) + vendor + le32(entries.count) + entries.flatMap { le32($0.count) + $0 })
        let tags = FLAC.vorbisComments(block)
        #expect(value(tags, "Artist") == "Someone")
        #expect(value(tags, "Title") == "Song")
        #expect(value(tags, "bpm") == "122")
    }

    @Test func detectsMP3BitrateAndVBR() {
        // MPEG-1 Layer III, 320 kbps, 44.1 kHz, stereo.
        let header: [UInt8] = [0xFF, 0xFB, 0xE0, 0x00]
        #expect(MP3.parse(Data(header + [UInt8](repeating: 0, count: 60))).map { [$0.bitrate, $0.vbr ? 1 : 0] } == [320_000, 0])
        let xing = header + [UInt8](repeating: 0, count: 32) + Array("Xing".utf8) + [UInt8](repeating: 0, count: 20)
        #expect(MP3.parse(Data(xing))?.vbr == true)
        #expect(MP3.parse(Data([0xFF, 0xFB, 0xF0, 0x00])) == nil)   // bitrate index 15 is invalid
    }

    // MARK: Whole files

    @Test func readsWAVWithID3Chunk() async throws {
        let temp = TempDir()
        let url = temp.wav("tone.wav", seconds: 1)
        // Append an "id3 " chunk and fix the RIFF size.
        var data = try Data(contentsOf: url)
        let id3 = tag(version: 3, [frame("TIT2", text("Tone", encoding: 0), version: 3)])
        data.append(contentsOf: Array("id3 ".utf8) + le32(id3.count))
        data.append(id3)
        if id3.count % 2 == 1 { data.append(0) }
        data.replaceSubrange(4..<8, with: le32(data.count - 8))
        try data.write(to: url)

        let d = try await TagReader.read(url)
        #expect(d.format == "WAVE")
        #expect(d.tag_type == "ID3v2.3")
        #expect(value(d.tags, "Title") == "Tone")
        #expect(d.sample_rate == 44100)
        #expect(d.channels == 1)
        #expect(d.bits_per_sample == 16)
        #expect(d.bitrate == 44100 * 16)
        #expect(abs((d.length ?? 0) - 1) < 0.01)
    }
}
