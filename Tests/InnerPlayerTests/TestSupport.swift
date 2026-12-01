import AVFoundation
import Foundation
@testable import InnerPlayer

/// A fresh temporary folder, deleted when the value is released.
final class TempDir {
    let url: URL

    init() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("InnerPlayerTests-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // /var/folders/… → /private/var/folders/…: folder listings return the resolved form, and the
        // app always works with the paths it listed.
        // (realpath: resolvingSymlinksInPath() would strip /private again.)
        url = URL(fileURLWithPath: String(cString: realpath(dir.path, nil)), isDirectory: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    func folder(_ name: String) -> URL {
        let folder = url.appendingPathComponent(name, isDirectory: true)
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// An empty placeholder file (enough for listing and file operations; not playable).
    @discardableResult
    func file(_ name: String, in folder: URL? = nil) -> URL {
        let file = (folder ?? url).appendingPathComponent(name)
        FileManager.default.createFile(atPath: file.path, contents: Data([0]))
        return file
    }

    /// A playable silent WAV (16-bit mono, 44.1 kHz).
    func wav(_ name: String, seconds: Double) -> URL {
        let file = url.appendingPathComponent(name)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100.0, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
        ]
        let out = try! AVAudioFile(forWriting: file, settings: settings)
        let frames = AVAudioFrameCount(seconds * 44_100)
        let buffer = AVAudioPCMBuffer(pcmFormat: out.processingFormat, frameCapacity: frames)!
        buffer.frameLength = frames  // zero-filled: silence
        try! out.write(from: buffer)
        return file
    }

    /// A playable WAV with a sine tone at `amplitude` (0…1).
    func tone(_ name: String, seconds: Double, amplitude: Float, hz: Double = 440) -> URL {
        let file = url.appendingPathComponent(name)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100.0, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
        ]
        let out = try! AVAudioFile(forWriting: file, settings: settings)
        let frames = AVAudioFrameCount(seconds * 44_100)
        let buffer = AVAudioPCMBuffer(pcmFormat: out.processingFormat, frameCapacity: frames)!
        buffer.frameLength = frames
        let data = buffer.floatChannelData![0]
        for i in 0..<Int(frames) { data[i] = amplitude * Float(sin(2 * .pi * hz * Double(i) / 44_100)) }
        try! out.write(from: buffer)
        return file
    }
}

/// A steady grid: `count` beats at `bpm` from `start`, bars of four.
func makeGrid(bpm: Double, start: Double = 0.1, count: Int = 400, roundToMs: Bool = false) -> Beatgrid {
    let period = 60 / bpm
    let times = (0..<count).map { k -> Double in
        let t = start + Double(k) * period
        return roundToMs ? (t * 1000).rounded() / 1000 : t
    }
    return Beatgrid(times: times, beatNumbers: (0..<count).map { $0 % 4 + 1 },
                    bpms: Array(repeating: bpm, count: count))
}

/// A minimal Rekordbox ANLZ .DAT file: PMAI header and one PQTZ (beatgrid) tag.
/// Layout: https://djl-analysis.deepsymmetry.org/rekordbox-export-analysis/anlz.html
func makeANLZ(beats: [(number: Int, bpm: Double, ms: Int)]) -> Data {
    func u32(_ v: Int) -> [UInt8] { [UInt8(v >> 24 & 0xff), UInt8(v >> 16 & 0xff), UInt8(v >> 8 & 0xff), UInt8(v & 0xff)] }
    func u16(_ v: Int) -> [UInt8] { [UInt8(v >> 8 & 0xff), UInt8(v & 0xff)] }
    let headerLength = 24
    var tag = Array("PQTZ".utf8) + u32(headerLength) + u32(headerLength + beats.count * 8)
    tag += u32(0) + u32(0x80000) + u32(beats.count)
    for b in beats { tag += u16(b.number) + u16(Int((b.bpm * 100).rounded())) + u32(b.ms) }
    let fileHeader = 28
    var bytes = Array("PMAI".utf8) + u32(fileHeader) + u32(fileHeader + tag.count)
    bytes += [UInt8](repeating: 0, count: fileHeader - bytes.count)
    return Data(bytes + tag)
}
