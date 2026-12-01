// swift-tools-version:5.10
import Foundation
import PackageDescription

/// Optional extras that aren't part of this repository: a separate repo checked out at
/// Sources/InnerPlayer/Private (its tests in Private/Tests, linked from Tests/InnerPlayerTests/Private).
/// Compiled with the PRIVATE_EXTRAS flag only when that folder exists; a plain checkout builds without it.
let packageDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let hasPrivate = FileManager.default.fileExists(atPath: packageDir + "/Sources/InnerPlayer/Private")
let privateFlags: [SwiftSetting] = hasPrivate ? [.define("PRIVATE_EXTRAS")] : []

let package = Package(
    name: "InnerPlayer",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Encrypted SQLite, used to read the Rekordbox library (master.db).
        .package(url: "https://github.com/sqlcipher/SQLCipher.swift", exact: "4.20.0"),
    ],
    targets: [
        .executableTarget(
            name: "InnerPlayer",
            dependencies: [.product(name: "SQLCipher", package: "SQLCipher.swift")],
            path: "Sources/InnerPlayer",
            exclude: hasPrivate ? ["Private/Tests", "Private/scripts", "Private/tools", "Private/design", "Private/README.md"] : [],
            swiftSettings: privateFlags
        ),
        // `swift test`. Uses temporary folders only; never touches the app's playlists, settings or caches.
        .testTarget(
            name: "InnerPlayerTests",
            dependencies: ["InnerPlayer"],
            path: "Tests/InnerPlayerTests",
            swiftSettings: privateFlags
        ),
    ]
)
