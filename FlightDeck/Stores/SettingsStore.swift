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

    /// Set by the app. Without a server address it changes nothing.
    weak var live: LiveStore?

    /// Someone's own key comes before everything else: they chose it.
    var ownService: AeroDataBoxProvider? {
        usesOwnKey && !aeroDataBoxKey.isEmpty ? AeroDataBoxProvider(key: aeroDataBoxKey) : nil
    }

    @MainActor private var liveService: LiveStore? { live.flatMap { $0.isAvailable ? $0 : nil } }

    /// Gates, delays and cancellations come from a schedule service when there
    /// is one to ask.
    @MainActor var hasScheduleService: Bool { ownService != nil || liveService?.isInUse == true }

    @MainActor var searchProvider: FlightDataProvider {
        ownService ?? liveService.map { LiveSearchProvider(live: $0) } ?? OnDeviceProvider()
    }

    /// Decided per flight, because one list can hold all kinds.
    @MainActor func provider(for flight: Flight, isAsked: Bool = false) -> FlightDataProvider {
        if flight.isSample { return SampleProvider() }
        if let ownService { return ownService }
        if let liveService, liveService.isFollowing(flight) { return LiveProvider(live: liveService, isAsked: isAsked) }
        return OnDeviceProvider()
    }

    // MARK: Times copied from another week

    /// How close a flight has to be before its real schedule can be asked for.
    /// `nil` when there is nobody to ask, or nobody who may be: the live service
    /// hears nothing by itself about someone who never followed a flight.
    @MainActor var confirmsWithinDays: Int? {
        ownService != nil ? AeroDataBoxProvider.liveWindowDays : liveService?.hasFollowed == true ? LiveService.reachDays : nil
    }

    @MainActor func confirmingProvider(for flight: Flight) -> FlightDataProvider {
        guard ownService == nil, let liveService, !liveService.isFollowing(flight) else { return provider(for: flight) }
        return LiveSearchProvider(live: liveService)
    }

    /// Whoever replaces a flight's route and times with every answer. Changing
    /// them in the app would last until the next one.
    enum Keeper { case live, ownKey }

    /// `nil` when they are the person's to change.
    @MainActor func keeper(of flight: Flight) -> Keeper? {
        guard flight.isLiveData else { return nil }
        return ownService != nil ? .ownKey : liveService?.isFollowing(flight) == true ? .live : nil
    }

    /// Whether something that knows more than the aircraft's position is
    /// keeping this flight up to date.
    @MainActor func isKeptUpToDate(_ flight: Flight) -> Bool {
        flight.isLiveData && (ownService != nil || liveService?.hasFreshNews(of: flight.id) == true)
    }
}
