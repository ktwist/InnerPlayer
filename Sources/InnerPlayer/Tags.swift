import Foundation

struct TagError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// The tags we'll write. Empty fields are left untouched in the file.
struct TagSet: Codable, Equatable {
    var title = ""
    var artist = ""
    var remixer = ""
    var album = ""
    var genre = ""
    var label = ""
    var bpm = ""
    var key = ""
    var date = ""
    var isrc = ""
    var catalog = ""
    var artwork: String?
}
