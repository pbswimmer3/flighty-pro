import Foundation

/// iOS keeps an app's Keychain items when the app is deleted. Someone who
/// deletes Flight Dash and installs it again expects to start clean, so the
/// first launch of an install removes whatever an earlier one left behind.
enum FreshInstall {
    static var defaultMarker: URL {
        FlightStore.defaultFileURL.deletingLastPathComponent().appendingPathComponent("installed")
    }

    /// Call before anything reads the Keychain. The marker is a file, not a
    /// setting: whether a file exists can be told even before the first unlock
    /// after a restart, when settings read as empty.
    static func clearLeftovers(marker: URL = defaultMarker,
                               clear: () -> Void = { SharedKeychain.Item.allCases.forEach { SharedKeychain.set(nil as Data?, for: $0) } }) {
        guard !FileManager.default.fileExists(atPath: marker.path) else { return }
        // Without a marker next time would clear again, and by then the
        // Keychain may hold something worth keeping.
        guard FileManager.default.createFile(atPath: marker.path, contents: Data()) else { return }
        clear()
    }
}
