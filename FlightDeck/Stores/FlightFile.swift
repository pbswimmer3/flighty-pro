import Foundation

/// Reads and writes `flights.json`, the only copy of the user's flight log.
///
/// Reading is lenient per flight. It used to be all or nothing: one entry the
/// app couldn't read meant an empty list, and the next save wrote that empty
/// list over years of flights. Now unreadable entries are skipped, and the
/// original file is set aside before anything can overwrite it.
enum FlightFile {
    /// `nil` when there is a file but iOS won't open it, which happens when a
    /// background refresh runs before the iPhone is first unlocked. That must
    /// never be taken for an empty log.
    static func read(from url: URL) -> [Flight]? {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard let entries = try? decoder.decode([Lenient<Flight>].self, from: data) else {
            setAside(url)
            return []
        }
        let flights = entries.compactMap(\.value)
        if flights.count < entries.count { setAside(url) }
        return flights
    }

    static func write(_ flights: [Flight], to url: URL) {
        guard let data = try? encoder.encode(flights) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// Where a file with unreadable entries is kept.
    static func backupURL(for url: URL) -> URL {
        url.deletingPathExtension().appendingPathExtension("unreadable.json")
    }

    private static func setAside(_ url: URL) {
        let backup = backupURL(for: url)
        // Keep the first one: it is the most complete.
        guard !FileManager.default.fileExists(atPath: backup.path) else { return }
        try? FileManager.default.copyItem(at: url, to: backup)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
