import Foundation
import Combine

/// User settings, persisted to UserDefaults via @Published + didSet
/// (rather than @AppStorage, which doesn't publish changes reliably from
/// inside an ObservableObject). The API key is the exception: it lives in the
/// Keychain.
final class SettingsStore: ObservableObject {
    private let defaults: UserDefaults

    /// The user's own AeroDataBox key. Only people who set one up in an earlier
    /// version have it, and they keep it. It isn't offered to anyone new: the
    /// app finds and follows flights without it, and AeroDataBox's free plan
    /// is for non-commercial use.
    @Published var aeroDataBoxKey: String {
        didSet { SharedKeychain.set(aeroDataBoxKey, for: .aeroDataBoxKey) }
    }

    /// Lets someone with a key switch it off without losing it.
    @Published var usesOwnKey: Bool {
        didSet { defaults.set(usesOwnKey, forKey: Keys.usesOwnKey) }
    }

    /// Set once a key has ever been stored, so clearing the field by accident
    /// doesn't make the field itself disappear.
    private(set) var hasHadOwnKey: Bool

    @Published var favoriteAirports: [String] {
        didSet { defaults.set(favoriteAirports, forKey: "favoriteAirports") }
    }

    /// Stored as one encoded blob rather than a key per switch, so a group
    /// added in a later version defaults to on instead of silently off.
    @Published var notifications: NotificationPreferences {
        didSet {
            guard let data = try? JSONEncoder().encode(notifications) else { return }
            defaults.set(data, forKey: "notificationPreferences")
        }
    }

    private enum Keys {
        static let usesOwnKey = "usesOwnKey"
        static let hasHadOwnKey = "hasHadOwnKey"
        // Written by versions before this one.
        static let legacyKey = "aeroDataBoxKey"
        static let legacyDemoMode = "demoMode"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        // The key used to sit in UserDefaults, which ends up in unencrypted
        // backups. Move it, and only delete the old copy once the new one has
        // been read back.
        if let old = defaults.string(forKey: Keys.legacyKey), !old.isEmpty,
           SharedKeychain.set(old, for: .aeroDataBoxKey), SharedKeychain.string(for: .aeroDataBoxKey) == old {
            defaults.removeObject(forKey: Keys.legacyKey)
        }
        let key = SharedKeychain.string(for: .aeroDataBoxKey) ?? defaults.string(forKey: Keys.legacyKey) ?? ""
        aeroDataBoxKey = key
        if !key.isEmpty { defaults.set(true, forKey: Keys.hasHadOwnKey) }
        hasHadOwnKey = defaults.bool(forKey: Keys.hasHadOwnKey)

        // Demo Mode used to be the switch between made-up flights and the key.
        // Turning it off meant "use my key", so carry that choice over.
        let demoWasOff = defaults.object(forKey: Keys.legacyDemoMode) != nil && !defaults.bool(forKey: Keys.legacyDemoMode)
        usesOwnKey = defaults.object(forKey: Keys.usesOwnKey) as? Bool ?? demoWasOff

        favoriteAirports = defaults.stringArray(forKey: "favoriteAirports") ?? []
        notifications = defaults.data(forKey: "notificationPreferences")
            .flatMap { try? JSONDecoder().decode(NotificationPreferences.self, from: $0) }
            ?? NotificationPreferences()
    }

    /// iOS can start the app before the iPhone is first unlocked, when every
    /// setting reads as empty. Called whenever the app comes to the front, so
    /// that emptiness is never shown, or saved over what is really there.
    func reload() {
        let stored = SettingsStore(defaults: defaults)
        if !stored.favoriteAirports.isEmpty, stored.favoriteAirports != favoriteAirports { favoriteAirports = stored.favoriteAirports }
        if stored.notifications != notifications { notifications = stored.notifications }
        if stored.usesOwnKey != usesOwnKey { usesOwnKey = stored.usesOwnKey }
        hasHadOwnKey = stored.hasHadOwnKey
        // Never the other way round: assigning an empty key would delete it.
        if !stored.aeroDataBoxKey.isEmpty, stored.aeroDataBoxKey != aeroDataBoxKey { aeroDataBoxKey = stored.aeroDataBoxKey }
    }

    func toggleFavorite(_ iata: String) {
        if let idx = favoriteAirports.firstIndex(of: iata) {
            favoriteAirports.remove(at: idx)
        } else {
            favoriteAirports.append(iata)
        }
    }

    func isFavorite(_ iata: String) -> Bool { favoriteAirports.contains(iata) }

    // MARK: - Where flights come from

    /// Gates, delays and cancellations come from a schedule service when there
    /// is one to ask.
    var hasScheduleService: Bool { scheduleService != nil }

    private var scheduleService: AeroDataBoxProvider? {
        if usesOwnKey, !aeroDataBoxKey.isEmpty { return AeroDataBoxProvider(access: .userKey(aeroDataBoxKey)) }
        return LiveService.provider
    }

    var searchProvider: FlightDataProvider { scheduleService ?? OnDeviceProvider() }

    /// Decided per flight, because one list can hold all kinds.
    func provider(for flight: Flight) -> FlightDataProvider {
        if flight.isSample { return SampleProvider() }
        return scheduleService ?? OnDeviceProvider()
    }
}

/// The hosted relay described in `docs/live-service.md`. Off unless the build
/// names one in Info.plist, and none does yet.
enum LiveService {
    static let baseURL: URL? = (Bundle.main.object(forInfoDictionaryKey: "FDLiveServiceURL") as? String)
        .flatMap { $0.isEmpty ? nil : URL(string: $0) }

    static var provider: AeroDataBoxProvider? {
        baseURL.map { AeroDataBoxProvider(access: .service(baseURL: $0, token: { await PlusStore.signedEntitlement() })) }
    }
}
