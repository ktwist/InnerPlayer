import AVFoundation

/// All tags plus stream info for the track inspector, in Swift (no external tools):
/// ID3v2 (MP3, and the ID3 chunk of WAV / AIFF) and FLAC Vorbis comments are parsed directly,
/// MP4 / M4A atoms and stream info come from AVFoundation.
enum TagReader {
    static func read(_ url: URL) async throws -> FileDetails {
        var details = try await Task.detached(priority: .userInitiated) { try readFile(url) }.value
        if details.format == "MP4" {
            let tags = await MP4.tags(url)
            if !tags.isEmpty { (details.tag_type, details.tags) = ("MP4", tags) }
        }
        return details
    }

    private static func readFile(_ url: URL) throws -> FileDetails {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let fileSize = (try? handle.seekToEnd()).map(Int.init) ?? 0
        try handle.seek(toOffset: 0)
        let head = try handle.read(upToCount: 12) ?? Data()

        var format = url.pathExtension.uppercased()
        var tagType: String?
        var tags: [FileDetails.Tag] = []
        var flacInfo: FLAC.StreamInfo?
        var id3Size = 0

        if head.starts(with: Data("ID3".utf8)) || url.pathExtension.lowercased() == "mp3" {
            format = "MP3"
            if let tag = try ID3.read(handle, at: 0) {
                (tagType, tags, id3Size) = (tag.type, tag.frames, tag.size)
            }
            if fileSize >= 128 {
                try handle.seek(toOffset: UInt64(fileSize - 128))
                let v1 = ID3.v1(try handle.read(upToCount: 128) ?? Data())
                // Like mutagen: ID3v1 fields fill in what the ID3v2 tag doesn't have.
                let present = Set(tags.map(\.key))
                tags += v1.filter { !present.contains($0.key) }
                if tagType == nil, !v1.isEmpty { tagType = "ID3v1" }
            }
        } else if head.starts(with: Data("fLaC".utf8)) {
            format = "FLAC"
            let flac = try FLAC.read(handle)
            flacInfo = flac.info
            if let comments = flac.comments { (tagType, tags) = ("Vorbis comment", comments) }
        } else if head.count == 12, let chunked = Chunks.Kind(head) {
            format = chunked == .riff ? "WAVE" : "AIFF"
            if let offset = try Chunks.find(id3In: handle, kind: chunked, fileSize: fileSize),
               let tag = try ID3.read(handle, at: offset) {
                (tagType, tags) = (tag.type, tag.frames)
            }
        } else if head.count >= 8, head[4..<8] == Data("ftyp".utf8) {
            format = "MP4"  // tags via AVFoundation in read(_:)
        }

        // Stream info.
        var details = FileDetails(format: format, tag_type: tagType, length: nil, bitrate: nil, bitrate_mode: nil,
                                  sample_rate: nil, bits_per_sample: nil, channels: nil, tags: tags)
        if let audio = try? AVAudioFile(forReading: url) {
            let f = audio.fileFormat
            details.sample_rate = Int(f.sampleRate)
            details.channels = Int(f.channelCount)
            if f.sampleRate > 0 { details.length = Double(audio.length) / f.sampleRate }
            if let bits = f.settings[AVLinearPCMBitDepthKey] as? Int, bits > 0,
               (f.settings[AVFormatIDKey] as? UInt32) == kAudioFormatLinearPCM {
                details.bits_per_sample = bits
            }
        }
        if let info = flacInfo {
            details.sample_rate = info.sampleRate
            details.channels = info.channels
            details.bits_per_sample = info.bitsPerSample
            if info.sampleRate > 0, info.totalSamples > 0 { details.length = Double(info.totalSamples) / Double(info.sampleRate) }
        }
        if let length = details.length, length > 0 {
            if let bits = details.bits_per_sample, format == "WAVE" || format == "AIFF" {
                details.bitrate = (details.sample_rate ?? 0) * (details.channels ?? 0) * bits
            } else if format == "MP3", let frame = try MP3.firstFrame(handle, from: id3Size) {
                details.bitrate_mode = frame.vbr ? "VBR" : "CBR"
                details.bitrate = frame.vbr ? Int(Double(fileSize - id3Size) * 8 / length) : frame.bitrate
            } else {
                details.bitrate = Int(Double(fileSize) * 8 / length)
            }
        }
        return details
    }
}

// MARK: - Byte helpers

extension Data {
    /// Big-endian unsigned integer from `count` bytes at `offset` (relative to startIndex).
    func be(_ offset: Int, _ count: Int) -> Int {
        var v = 0
        for i in 0..<count { v = v << 8 | Int(self[startIndex + offset + i]) }
        return v
    }

    func le(_ offset: Int, _ count: Int) -> Int {
        var v = 0
        for i in (0..<count).reversed() { v = v << 8 | Int(self[startIndex + offset + i]) }
        return v
    }

    /// 7 bits per byte (ID3v2 sizes).
    func synchsafe(_ offset: Int) -> Int {
        (0..<4).reduce(0) { $0 << 7 | Int(self[startIndex + offset + $1] & 0x7F) }
    }

    /// Undoes ID3 unsynchronisation (FF 00 -> FF).
    func deunsynchronised() -> Data {
        var out = Data(capacity: count)
        var previous: UInt8 = 0
        for byte in self {
            if previous == 0xFF && byte == 0 { previous = 0; continue }
            out.append(byte)
            previous = byte
        }
        return out
    }
}

// MARK: - ID3v2

enum ID3 {
    struct Tag {
        var type: String
        var frames: [FileDetails.Tag]
        /// Whole tag including the 10-byte header (and footer).
        var size: Int
    }

    static let names: [String: String] = [
        "TIT2": "Title", "TIT3": "Subtitle", "TPE1": "Artist", "TPE2": "Album Artist", "TPE4": "Remixer",
        "TALB": "Album", "TCON": "Genre", "TPUB": "Label", "TBPM": "BPM", "TKEY": "Key", "TDRC": "Date",
        "TYER": "Year", "TDAT": "Date", "TORY": "Original Year", "TDOR": "Original Date", "TRCK": "Track #",
        "TPOS": "Disc #", "TSRC": "ISRC", "TCOM": "Composer", "TEXT": "Lyricist", "TCOP": "Copyright",
        "TENC": "Encoded By", "TSSE": "Encoder", "TLEN": "Length (ms)", "TMED": "Media", "WOAR": "Artist URL",
        "WXXX": "URL", "TFLT": "File Type", "TOAL": "Original Album", "TOPE": "Original Artist", "TIT1": "Grouping",
        "TCMP": "Compilation", "TDRL": "Release Date",
    ]
    /// Binary or noisy frames that don't make sense to show as text.
    static let skip: Set<String> = ["APIC", "PRIV", "GEOB", "MCDI", "UFID", "NCON", "RVA2", "SYLT", "ETCO", "PCNT",
                                    "RVAD", "EQUA", "MLLT", "SYTC", "AENC", "ENCR", "GRID", "SIGN", "SEEK", "ASPI"]
    /// ID3v2.2 three-letter frame IDs.
    static let v22: [String: String] = [
        "TT1": "TIT1", "TT2": "TIT2", "TT3": "TIT3", "TP1": "TPE1", "TP2": "TPE2", "TP3": "TPE3", "TP4": "TPE4",
        "TAL": "TALB", "TCO": "TCON", "TYE": "TYER", "TDA": "TDAT", "TRK": "TRCK", "TPA": "TPOS", "TBP": "TBPM",
        "TKE": "TKEY", "TCM": "TCOM", "TXT": "TEXT", "TEN": "TENC", "TSS": "TSSE", "TPB": "TPUB", "TCR": "TCOP",
        "TRC": "TSRC", "TLE": "TLEN", "TMT": "TMED", "TOA": "TOPE", "TOT": "TOAL", "TOR": "TORY", "TFT": "TFLT",
        "TXX": "TXXX", "COM": "COMM", "ULT": "USLT", "POP": "POPM", "PIC": "APIC", "WXX": "WXXX", "WAR": "WOAR",
        "UFI": "UFID", "CNT": "PCNT", "GEO": "GEOB", "MCI": "MCDI", "SLT": "SYLT", "ETC": "ETCO", "RVA": "RVAD",
        "TCP": "TCMP",
    ]

    /// Reads the tag starting at `offset`, or nil if there's none.
    static func read(_ handle: FileHandle, at offset: Int) throws -> Tag? {
        try handle.seek(toOffset: UInt64(offset))
        guard let header = try handle.read(upToCount: 10), header.count == 10,
              header.starts(with: Data("ID3".utf8)) else { return nil }
        let size = header.synchsafe(6)
        let body = try handle.read(upToCount: size) ?? Data()
        return parse(header: header, body: body)
    }

    static func parse(header: Data, body: Data) -> Tag? {
        let version = Int(header[header.startIndex + 3])
        let flags = header[header.startIndex + 5]
        guard (2...4).contains(version) else { return nil }
        var data = Data(body)
        // Whole-tag unsynchronisation (v2.2 / v2.3; v2.4 marks it per frame).
        if flags & 0x80 != 0, version < 4 { data = data.deunsynchronised() }
        var pos = 0
        if flags & 0x40 != 0, version >= 3, data.count >= 4 {
            pos = version == 4 ? data.synchsafe(0) : data.be(0, 4) + 4
        }
        let idLength = version == 2 ? 3 : 4, headerLength = version == 2 ? 6 : 10
        var frames: [FileDetails.Tag] = []
        while pos + headerLength <= data.count {
            let idBytes = data[data.startIndex + pos ..< data.startIndex + pos + idLength]
            guard idBytes.allSatisfy({ (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) }),
                  var id = String(data: idBytes, encoding: .ascii) else { break }  // padding
            let size: Int
            var formatFlags: UInt8 = 0
            switch version {
            case 2: size = data.be(pos + 3, 3)
            case 3: size = data.be(pos + 4, 4); formatFlags = data[data.startIndex + pos + 9]
            default:
                size = data.synchsafe(pos + 4); formatFlags = data[data.startIndex + pos + 9]
            }
            let start = pos + headerLength
            guard size >= 0, start + size <= data.count else { break }
            var content = Data(data[data.startIndex + start ..< data.startIndex + start + size])
            pos = start + size
            if version == 2 { id = v22[id] ?? id }

            if version == 3, formatFlags & 0xC0 != 0 { continue }  // compressed or encrypted
            if version == 4 {
                if formatFlags & 0x0C != 0 { continue }            // compressed or encrypted
                if formatFlags & 0x01 != 0 { content = content.dropFirst(4) }  // data length indicator
                if formatFlags & 0x02 != 0 { content = content.deunsynchronised() }
            }
            if let tag = frame(id, Data(content)) { frames.append(tag) }
        }
        frames = mergedDate(frames)
        frames.removeAll { $0.value.isEmpty }
        let footer = version == 4 && flags & 0x10 != 0 ? 10 : 0
        return Tag(type: "ID3v2.\(version)", frames: frames, size: 10 + body.count + footer)
    }

    /// ID3v2.3 keeps the year (TYER) and day + month (TDAT, "DDMM") apart; show them as one date
    /// ("2024-03-18"), as ID3v2.4's TDRC and mutagen do.
    static func mergedDate(_ frames: [FileDetails.Tag]) -> [FileDetails.Tag] {
        guard let year = frames.first(where: { $0.key == "Year" })?.value else { return frames }
        // A full date (TDRC, or a TDAT holding one) wins; the separate year is then redundant.
        if frames.contains(where: { $0.key == "Date" && $0.value.hasPrefix(year) }) {
            return frames.filter { $0.key != "Year" }
        }
        var date = year
        if let dm = frames.first(where: { $0.key == "Date" })?.value, dm.count == 4, Int(dm) != nil {
            date += "-\(dm.suffix(2))-\(dm.prefix(2))"
        }
        var out: [FileDetails.Tag] = []
        for f in frames where f.key != "Date" {
            out.append(f.key == "Year" ? .init(key: "Date", value: date) : f)
        }
        return out
    }

    /// The 128-byte ID3v1 tag at the end of an MP3.
    static func v1(_ d: Data) -> [FileDetails.Tag] {
        guard d.count == 128, d.starts(with: Data("TAG".utf8)) else { return [] }
        func field(_ at: Int, _ length: Int) -> String {
            let bytes = d[d.startIndex + at ..< d.startIndex + at + length]
            return decode(Data(bytes.prefix { $0 != 0 }), 0).trimmingCharacters(in: .whitespaces)
        }
        var out: [FileDetails.Tag] = [
            .init(key: "Title", value: field(3, 30)), .init(key: "Artist", value: field(33, 30)),
            .init(key: "Album", value: field(63, 30)), .init(key: "Date", value: field(93, 4)),
        ]
        let hasTrack = d[d.startIndex + 125] == 0 && d[d.startIndex + 126] != 0
        out.append(.init(key: "Comment (ID3v1 Comment)", value: field(97, hasTrack ? 28 : 30)))
        if hasTrack { out.append(.init(key: "Track #", value: "\(d[d.startIndex + 126])")) }
        return out.filter { !$0.value.isEmpty }
    }

    static func frame(_ id: String, _ d: Data) -> FileDetails.Tag? {
        guard !skip.contains(id), !d.isEmpty else { return nil }
        switch id {
        case "TXXX":
            let (desc, rest) = splitString(d.dropFirst(), encoding: d[d.startIndex])
            return .init(key: desc.isEmpty ? "TXXX" : desc, value: texts(rest, encoding: d[d.startIndex]))
        case "COMM", "USLT":
            guard d.count > 4 else { return nil }
            let (desc, rest) = splitString(d.dropFirst(4), encoding: d[d.startIndex])
            let key = id == "USLT" ? "Lyrics" : (desc.isEmpty ? "Comment" : "Comment (\(desc))")
            return .init(key: key, value: texts(rest, encoding: d[d.startIndex]))
        case "POPM":
            let (_, rest) = splitString(d, encoding: 0)
            guard let rating = rest.first else { return nil }
            return .init(key: "Rating", value: "\(rating)/255")
        case "WXXX":
            let (desc, rest) = splitString(d.dropFirst(), encoding: d[d.startIndex])
            return .init(key: desc.isEmpty ? "URL" : "URL (\(desc))", value: texts(rest, encoding: 0))
        default:
            if id.hasPrefix("T") {
                return .init(key: names[id] ?? id, value: texts(d.dropFirst(), encoding: d[d.startIndex]))
            }
            if id.hasPrefix("W") {
                return .init(key: names[id] ?? id, value: texts(d, encoding: 0))
            }
            return nil
        }
    }

    /// Text in the frame's encoding; several null-separated values are joined with ", ".
    static func texts(_ d: Data, encoding: UInt8) -> String {
        var parts: [String] = []
        var rest = Data(d)
        while !rest.isEmpty {
            let (s, r) = splitString(rest, encoding: encoding)
            if !s.isEmpty { parts.append(s) }
            if r.count >= rest.count { break }
            rest = r
        }
        return parts.joined(separator: ", ")
    }

    /// One null-terminated string from the start of `d`, and what follows it.
    static func splitString(_ d: Data, encoding: UInt8) -> (String, Data) {
        let d = Data(d)
        let wide = encoding == 1 || encoding == 2
        var end = d.count
        var i = 0
        while i < d.count {
            if wide {
                if i + 1 < d.count, d[i] == 0, d[i + 1] == 0 { end = i; break }
                i += 2
            } else {
                if d[i] == 0 { end = i; break }
                i += 1
            }
        }
        let bytes = d[0..<end]
        let next = min(d.count, end + (wide ? 2 : 1))
        return (decode(bytes, encoding), Data(d[next...]))
    }

    static func decode(_ bytes: Data, _ encoding: UInt8) -> String {
        let string: String?
        switch encoding {
        case 1:  // UTF-16 with BOM
            if bytes.starts(with: [0xFF, 0xFE]) {
                string = String(data: bytes.dropFirst(2), encoding: .utf16LittleEndian)
            } else if bytes.starts(with: [0xFE, 0xFF]) {
                string = String(data: bytes.dropFirst(2), encoding: .utf16BigEndian)
            } else {
                string = String(data: bytes, encoding: .utf16LittleEndian)
            }
        case 2: string = String(data: bytes, encoding: .utf16BigEndian)
        case 3: string = String(data: bytes, encoding: .utf8)
        default: string = String(data: bytes, encoding: .isoLatin1)
        }
        return (string ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
    }
}

// MARK: - WAV / AIFF chunks

enum Chunks {
    enum Kind {
        case riff, aiff
        init?(_ head: Data) {
            let id = head.prefix(4), form = head[head.startIndex + 8 ..< head.startIndex + 12]
            if id == Data("RIFF".utf8), form == Data("WAVE".utf8) { self = .riff }
            else if id == Data("FORM".utf8), form == Data("AIFF".utf8) || form == Data("AIFC".utf8) { self = .aiff }
            else { return nil }
        }
    }

    /// Offset of the ID3 tag inside an "id3 " / "ID3 " chunk, if the file has one.
    static func find(id3In handle: FileHandle, kind: Kind, fileSize: Int) throws -> Int? {
        var pos = 12
        while pos + 8 <= fileSize {
            try handle.seek(toOffset: UInt64(pos))
            guard let header = try handle.read(upToCount: 8), header.count == 8 else { return nil }
            let id = String(decoding: header.prefix(4), as: UTF8.self)
            let size = kind == .riff ? header.le(4, 4) : header.be(4, 4)
            if id.lowercased() == "id3 " { return pos + 8 }
            pos += 8 + size + (size & 1)
        }
        return nil
    }
}

// MARK: - FLAC

enum FLAC {
    struct StreamInfo {
        var sampleRate = 0, channels = 0, bitsPerSample = 0, totalSamples = 0
    }

    static func read(_ handle: FileHandle) throws -> (info: StreamInfo?, comments: [FileDetails.Tag]?) {
        try handle.seek(toOffset: 4)
        var info: StreamInfo?
        var comments: [FileDetails.Tag]?
        while let header = try handle.read(upToCount: 4), header.count == 4 {
            let last = header[header.startIndex] & 0x80 != 0
            let type = header[header.startIndex] & 0x7F
            let length = header.be(1, 3)
            switch type {
            case 0, 4:
                let block = try handle.read(upToCount: length) ?? Data()
                if type == 0 { info = streamInfo(block) } else { comments = vorbisComments(block) }
            default:
                try handle.seek(toOffset: handle.offset() + UInt64(length))
            }
            if last { break }
        }
        return (info, comments)
    }

    static func streamInfo(_ b: Data) -> StreamInfo? {
        guard b.count >= 18 else { return nil }
        // Bytes 10...17: 20 bits sample rate, 3 bits channels-1, 5 bits bps-1, 36 bits total samples.
        let packed = b.be(10, 8)
        return StreamInfo(sampleRate: packed >> 44,
                          channels: (packed >> 41 & 0x7) + 1,
                          bitsPerSample: (packed >> 36 & 0x1F) + 1,
                          totalSamples: packed & 0xF_FFFF_FFFF)
    }

    /// "KEY=value" pairs; keys shown in title case (ARTIST -> Artist), like the old reader.
    static func vorbisComments(_ b: Data) -> [FileDetails.Tag] {
        guard b.count >= 8 else { return [] }
        var pos = 4 + b.le(0, 4)
        guard pos + 4 <= b.count else { return [] }
        let count = b.le(pos, 4)
        pos += 4
        var out: [FileDetails.Tag] = []
        for _ in 0..<count {
            guard pos + 4 <= b.count else { break }
            let length = b.le(pos, 4)
            pos += 4
            guard pos + length <= b.count else { break }
            let entry = String(decoding: b[b.startIndex + pos ..< b.startIndex + pos + length], as: UTF8.self)
            pos += length
            guard let eq = entry.firstIndex(of: "="), !entry.hasPrefix("METADATA_BLOCK_PICTURE") else { continue }
            let key = String(entry[..<eq])
            out.append(.init(key: key == key.uppercased() ? key.capitalized : key, value: String(entry[entry.index(after: eq)...])))
        }
        return out
    }
}

// MARK: - MP3 frame header

enum MP3 {
    struct Frame { var bitrate: Int; var vbr: Bool }

    /// The first MPEG audio frame after the ID3 tag: its bitrate, and whether a Xing / VBRI header marks it VBR.
    static func firstFrame(_ handle: FileHandle, from offset: Int) throws -> Frame? {
        try handle.seek(toOffset: UInt64(offset))
        guard let d = try handle.read(upToCount: 64 * 1024) else { return nil }
        var i = 0
        while i + 4 <= d.count {
            if d[i] == 0xFF, d[i + 1] & 0xE0 == 0xE0, let frame = parse(Data(d[i...])) { return frame }
            i += 1
        }
        return nil
    }

    static func parse(_ d: Data) -> Frame? {
        guard d.count >= 4 else { return nil }
        let versionBits = d[1] >> 3 & 0x3, layerBits = d[1] >> 1 & 0x3
        let bitrateIndex = Int(d[2] >> 4), channelMode = d[3] >> 6
        guard versionBits != 1, layerBits == 1, (1...14).contains(bitrateIndex), d[2] >> 2 & 0x3 != 3 else { return nil }
        let mpeg1 = versionBits == 3
        let table = mpeg1 ? [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320]
                          : [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160]
        // Xing / Info sits after the side info; VBRI 32 bytes after the header.
        let side = mpeg1 ? (channelMode == 3 ? 17 : 32) : (channelMode == 3 ? 9 : 17)
        func marker(_ at: Int) -> String? {
            guard d.count >= at + 4 else { return nil }
            return String(decoding: d[at ..< at + 4], as: UTF8.self)
        }
        let xing = marker(4 + side)
        let vbr = xing == "Xing" || marker(36) == "VBRI"
        return Frame(bitrate: table[bitrateIndex] * 1000, vbr: vbr)
    }
}

// MARK: - MP4

enum MP4 {
    static let names: [String: String] = [
        "©nam": "Title", "©ART": "Artist", "aART": "Album Artist", "©alb": "Album", "©gen": "Genre",
        "©day": "Date", "tmpo": "BPM", "trkn": "Track #", "disk": "Disc #", "©wrt": "Composer",
        "©cmt": "Comment", "©too": "Encoder", "cprt": "Copyright", "©grp": "Grouping", "©lyr": "Lyrics",
        "cpil": "Compilation",
    ]

    /// iTunes atoms via AVFoundation (cover art left out); freeform "----" atoms by their name.
    static func tags(_ url: URL) async -> [FileDetails.Tag] {
        guard let items = try? await AVURLAsset(url: url).load(.metadata) else { return [] }
        var result: [FileDetails.Tag] = []
        for item in items {
            guard let id = item.identifier?.rawValue else { continue }
            let key: String
            if id.hasPrefix("itsk/") {
                key = String(id.dropFirst(5)).replacingOccurrences(of: "%A9", with: "©")
            } else if id.hasPrefix("itlk/") {
                key = "----:" + String(id.dropFirst(5))
            } else {
                continue
            }
            guard key != "covr" else { continue }
            let name = key.hasPrefix("----:")
                ? String(key.split(whereSeparator: { $0 == ":" || $0 == "." }).last ?? "")
                : names[key] ?? key
            if let value = await value(item, key: key) { result.append(.init(key: name, value: value)) }
        }
        return result
    }

    static func value(_ item: AVMetadataItem, key: String) async -> String? {
        if key == "trkn" || key == "disk", let d = try? await item.load(.dataValue), d.count >= 6 {
            let n = d.be(2, 2), total = d.be(4, 2)
            return total > 0 ? "\(n)/\(total)" : "\(n)"
        }
        if let s = try? await item.load(.stringValue) { return s }
        if let n = try? await item.load(.numberValue) { return n.stringValue }
        return nil
    }
}
