import Foundation
import Combine

/// The rolling punctuality record behind the arrival forecast.
///
/// Two things feed it: flights the user actually took (recorded automatically
/// when they land) and backfilled history for a route the user is about to fly.
/// Everything is persisted to Application Support as JSON, pruned on load, and
/// de-duplicated so re-recording the same leg can't skew the statistics.
@MainActor
final class DelayHistoryStore: ObservableObject {

    /// Window and retention live on `DelayObservation` so the forecaster can
    /// read them without touching a main-actor type.
    static var windowDays: Int { DelayObservation.analysisWindowDays }
    static var retentionDays: Int { DelayObservation.retentionDays }

    @Published private(set) var observations: [DelayObservation] = []
    @Published private(set) var lastBackfill: [String: Date] = [:]

    private let fileURL: URL
    /// Until the file has been read, nothing may be written over it. A launch
    /// before the iPhone's first unlock finds it unreadable, not empty.
    private var isLoaded = false

    init(fileURL: URL = DelayHistoryStore.defaultFileURL) {
        self.fileURL = fileURL
        loadIfNeeded()
    }

    // MARK: - Reading

    /// Observations inside the analysis window, newest first.
    func window(days: Int = DelayObservation.analysisWindowDays,
                now: Date = .now) -> [DelayObservation] {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        return observations
            .filter { $0.scheduledDeparture >= cutoff && $0.scheduledDeparture <= now }
            .sorted { $0.scheduledDeparture > $1.scheduledDeparture }
    }

    /// Has this route been backfilled recently enough to skip re-fetching?
    func needsBackfill(originIATA: String, destinationIATA: String, now: Date = .now) -> Bool {
        let key = "\(originIATA.uppercased())-\(destinationIATA.uppercased())"
        guard let last = lastBackfill[key] else { return true }
        return now.timeIntervalSince(last) > 12 * 3600
    }

    func markBackfilled(originIATA: String, destinationIATA: String, at date: Date = .now) {
        loadIfNeeded()
        lastBackfill["\(originIATA.uppercased())-\(destinationIATA.uppercased())"] = date
        save()
    }

    // MARK: - Writing

    /// Record a flight the user took. Safe to call repeatedly — the newest
    /// version of a leg replaces the older one rather than adding a duplicate.
    @discardableResult
    func record(flown flight: Flight, at now: Date = .now) -> Bool {
        guard let observation = DelayObservation(observed: flight, source: .flown, at: now) else {
            return false
        }
        return ingest([observation]) > 0
    }

    /// Fold in a batch. Returns how many were genuinely new or updated.
    ///
    /// A first-hand `.flown` record always wins over a `.provider` or
    /// `.simulated` one for the same leg: the user was on the plane.
    @discardableResult
    func ingest(_ incoming: [DelayObservation]) -> Int {
        loadIfNeeded()
        // Older than the record goes back: adding it only for `prune` to drop
        // it again would count as a change, and rewrite the file, every time.
        let cutoff = Self.cutoff()
        let incoming = incoming.filter { $0.scheduledDeparture >= cutoff }
        guard !incoming.isEmpty else { return 0 }

        var byKey = Dictionary(observations.map { ($0.dedupKey, $0) },
                               uniquingKeysWith: { existing, _ in existing })
        var changed = 0

        for observation in incoming {
            if let existing = byKey[observation.dedupKey] {
                let isUpgrade = rank(observation.source) > rank(existing.source)
                // Same source, but the numbers moved — a flight whose actual
                // arrival firmed up after we first recorded it.
                let isCorrection = rank(observation.source) == rank(existing.source)
                    && (observation.arrivalDelayMinutes != existing.arrivalDelayMinutes
                        || observation.departureDelayMinutes != existing.departureDelayMinutes
                        || observation.wasCancelled != existing.wasCancelled)
                guard isUpgrade || isCorrection else { continue }
                var replacement = observation
                replacement.id = existing.id      // keep identity stable for the UI
                byKey[observation.dedupKey] = replacement
            } else {
                byKey[observation.dedupKey] = observation
            }
            changed += 1
        }

        guard changed > 0 else { return 0 }
        observations = byKey.values.sorted { $0.scheduledDeparture > $1.scheduledDeparture }
        prune()
        save()
        return changed
    }

    private func rank(_ source: DelayObservation.Source) -> Int {
        switch source {
        case .flown: return 3
        case .provider: return 2
        case .simulated: return 1
        }
    }

    func clearAll() {
        loadIfNeeded()
        observations = []
        lastBackfill = [:]
        save()
    }

    /// Drop anything past the retention horizon, and any simulated record once
    /// real data exists for the same leg.
    private func prune(now: Date = .now) {
        let cutoff = Self.cutoff(now)
        observations.removeAll { $0.scheduledDeparture < cutoff }
    }

    private static func cutoff(_ now: Date = .now) -> Date {
        now.addingTimeInterval(-Double(DelayObservation.retentionDays) * 86_400)
    }

    // MARK: - Persistence

    private struct Payload: Encodable {
        /// Files from before this was written hold flights nobody watched, and
        /// sample ones, as flights that ran on time.
        var version = 2
        var observations: [DelayObservation]
        var lastBackfill: [String: Date]
    }

    /// Record by record, so one that can't be read costs only itself.
    private struct StoredPayload: Decodable {
        var version: Int?
        var observations: [Lenient<DelayObservation>]
        var lastBackfill: [String: Date]?
    }

    nonisolated static var defaultFileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("delay-history.json")
    }

    private func save() {
        guard isLoaded else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let payload = Payload(observations: observations, lastBackfill: lastBackfill)
        if let data = try? encoder.encode(payload) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    /// Read the record, unless that has already worked.
    func loadIfNeeded() {
        guard !isLoaded else { return }
        guard FileManager.default.fileExists(atPath: fileURL.path) else { isLoaded = true; return }
        guard let data = try? Data(contentsOf: fileURL) else { return }
        isLoaded = true
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let payload = try? decoder.decode(StoredPayload.self, from: data) else {
            FlightFile.setAside(fileURL)
            return
        }
        let readable = payload.observations.compactMap(\.value)
        if readable.count < payload.observations.count { FlightFile.setAside(fileURL) }
        // Earlier versions generated practice history for sample flights and
        // stored it here, where it then counted toward real forecasts. Their
        // records of flown flights go too: `FlightStore` adds the genuine ones
        // back from the log as it loads.
        observations = readable.filter { payload.version == nil ? $0.source == .provider : $0.source.isReal }
            .sorted { $0.scheduledDeparture > $1.scheduledDeparture }
        lastBackfill = payload.lastBackfill ?? [:]
        prune()
    }
}
