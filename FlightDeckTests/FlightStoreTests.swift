import XCTest
@testable import FlightDeck

@MainActor
final class FlightStoreTests: XCTestCase {
    private var file: URL!
    private var defaults: UserDefaults!
    private let suite = "FlightStoreTests"

    override func setUp() async throws {
        file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: FlightFile.backupURL(for: file))
        defaults.removePersistentDomain(forName: suite)
    }

    private func store() -> FlightStore {
        FlightStore(settings: SettingsStore(defaults: defaults), history: DelayHistoryStore(), fileURL: file)
    }

    private func flight(_ number: String = "123", daysAhead: Int = 30, source: FlightSource = .manual) throws -> Flight {
        let day = Calendar.current.date(byAdding: .day, value: daysAhead, to: .now)!
        return try XCTUnwrap(FlightDraft(
            airlineCode: "UA", flightNumber: number, originIATA: "SFO", destinationIATA: "JFK",
            day: Calendar.current.dateComponents([.year, .month, .day], from: day),
            departure: .init(hour: 8, minute: 15), arrival: .init(hour: 16, minute: 45), source: source).flight())
    }

    func testStartsEmptyAndStaysThere() {
        XCTAssertTrue(store().flights.isEmpty)
    }

    /// What the app does at every start. The flights for store screenshots are
    /// for screenshots only.
    func testStartingTheAppAddsNoSampleFlights() throws {
        let empty = store()
        ScreenshotMode.seed(empty)
        XCTAssertTrue(empty.flights.isEmpty)
        let flight = try flight()
        empty.add(flight)
        let next = store()
        ScreenshotMode.seed(next)
        XCTAssertEqual(next.flights.map(\.id), [flight.id])
    }

    /// Build 10 put samples next to real flights, and the next edit saved both.
    func testSavedSamplesAreGoneOnceThereIsARealFlight() throws {
        let store = store(), flight = try flight()
        store.add(flight)
        store.seedScreenshotFlights(DemoFlightProvider.sampleFlights())
        store.setSeat("14A", for: flight)
        XCTAssertEqual(FlightFile.read(from: file)?.count, 5)

        let next = self.store()
        ScreenshotMode.seed(next)
        XCTAssertEqual(next.flights.map(\.id), [flight.id])
        XCTAssertEqual(next.flights.first?.seat, "14A")
        next.setSeat("15C", for: flight)
        XCTAssertEqual(FlightFile.read(from: file)?.map(\.id), [flight.id])
    }

    /// Nothing tells a leftover from a sample trip someone wanted, so one trip
    /// stays, and one tap on Remove ends it for good.
    func testASavedSampleTripStaysOnceAndGoesWithOneTap() throws {
        let store = store()
        for start in 0..<3 {
            store.seedScreenshotFlights(DemoFlightProvider.sampleFlights(now: .now.addingTimeInterval(Double(start) * 60)))
        }
        store.setSeat("1A", for: try XCTUnwrap(store.flights.first))
        XCTAssertEqual(FlightFile.read(from: file)?.count, 12)

        let next = self.store()
        XCTAssertEqual(next.flights.map(\.displayNumber).sorted(), DemoFlightProvider.sampleFlights().map(\.displayNumber).sorted())
        XCTAssertTrue(next.showsSamples)
        next.removeSamples()
        XCTAssertTrue(next.flights.isEmpty)
        XCTAssertTrue(self.store().flights.isEmpty)
    }

    func testEveryStorePictureHasItsSamples() {
        for scene in ScreenshotMode.Scene.allCases {
            let store = store()
            ScreenshotMode.seed(store, for: scene)
            XCTAssertEqual(store.flights.filter(\.isSample).count, 4, scene.rawValue)
            XCTAssertEqual(store.flights.count, scene == .passport || scene == .delays ? 14 : 4, scene.rawValue)
        }
    }

    func testFlightsSurviveARelaunch() throws {
        let flight = try flight()
        store().add(flight)
        XCTAssertEqual(store().flights.map(\.id), [flight.id])
    }

    func testSamplesLeaveWhenARealFlightArrives() throws {
        let store = store()
        store.addSampleTrip()
        XCTAssertTrue(store.showsSamples)
        store.add([try flight()])
        XCTAssertFalse(store.showsSamples)
        XCTAssertEqual(store.flights.count, 1)
    }

    func testAFlightMovedToAnotherDayMovesInTheList() throws {
        let store = store()
        store.add([try flight(), try flight("456", daysAhead: 40)])
        var moved = try XCTUnwrap(store.flights.first)
        moved.scheduledDeparture += 20 * 86_400
        moved.scheduledArrival += 20 * 86_400
        store.update(moved)
        XCTAssertEqual(store.flights.map(\.flightNumber), ["456", "123"])
    }

    func testImportSkipsFlightsAlreadyThere() throws {
        let store = store()
        XCTAssertEqual(store.add([try flight(), try flight("456")]), 2)
        // New identities, same flights.
        XCTAssertEqual(store.add([try flight(), try flight("456"), try flight("789"), try flight("789")]), 1)
        XCTAssertEqual(store.flights.count, 3)
    }

    func testRemovedFlightCanComeBack() throws {
        let store = store()
        var original = try flight()
        original.seat = "12A"
        store.add(original)
        store.remove(original)
        XCTAssertTrue(store.flights.isEmpty)
        XCTAssertEqual(store.lastRemoved?.id, original.id)
        store.restore(try XCTUnwrap(store.lastRemoved))
        XCTAssertEqual(store.flights.first?.seat, "12A")
        XCTAssertNil(store.lastRemoved)
    }

    /// One entry the app can't read used to wipe the whole log.
    func testOneBadEntryKeepsTheRestAndABackup() throws {
        FlightFile.write([try flight(), try flight("456")], to: file)
        var entries = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]])
        entries[0]["scheduledDeparture"] = "yesterday"
        try JSONSerialization.data(withJSONObject: entries).write(to: file)

        XCTAssertEqual(store().flights.map(\.flightNumber), ["456"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: FlightFile.backupURL(for: file).path))
    }

    /// Before the first unlock iOS won't open the file. Saving then would
    /// replace the log with an empty one.
    func testALogThatCannotBeOpenedIsNeverOverwritten() throws {
        FlightFile.write([try flight()], to: file)
        let before = try Data(contentsOf: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        try XCTSkipIf(FileManager.default.isReadableFile(atPath: file.path), "This machine ignores file permissions")
        let store = store()
        store.add(try flight("456"))
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        XCTAssertEqual(try Data(contentsOf: file), before)
    }

    func testFlightsSavedByVersionOneStillOpen() throws {
        let old = """
        [{"id":"7C1B3F0E-5B0B-4E55-9C55-0E7B8A2B4F10","airlineName":"Delta Air Lines","airlineCode":"DL","flightNumber":"482",
          "originIATA":"LAX","destinationIATA":"JFK","scheduledDeparture":"2026-08-01T15:00:00Z",
          "scheduledArrival":"2026-08-01T20:20:00Z","phase":"arrived","isLiveData":true,"lastUpdated":"2026-08-01T21:00:00Z"}]
        """
        try Data(old.utf8).write(to: file)
        let flight = try XCTUnwrap(store().flights.first)
        XCTAssertEqual(flight.displayNumber, "DL 482")
        XCTAssertNil(flight.source)
        XCTAssertFalse(flight.isSample)
    }

    /// Version one moved typed-in flights along by the clock and saved that.
    func testAnOldTypedInFlightIsNotCalledLanded() throws {
        var typed = try flight(daysAhead: -3)
        typed.source = nil
        typed.phase = .arrived
        var cancelled = try flight("456", daysAhead: -3)
        cancelled.source = nil
        cancelled.phase = .cancelled
        var seen = try flight("789", daysAhead: -3)
        seen.phase = .landed
        FlightFile.write([typed, cancelled, seen], to: file)

        let loaded = Dictionary(uniqueKeysWithValues: store().flights.map { ($0.flightNumber, $0) })
        XCTAssertEqual(loaded["123"]?.phase, .scheduled)
        XCTAssertEqual(loaded["123"]?.landingIsKnown, false)
        XCTAssertEqual(loaded["456"]?.phase, .cancelled)
        XCTAssertEqual(loaded["789"]?.phase, .landed)
    }

    // MARK: - Logbook

    func testAFlightNobodyWatchedIsNotCountedAsOnTime() throws {
        var watched = try flight("1", daysAhead: -10)
        watched.actualArrival = watched.scheduledArrival.addingTimeInterval(45 * 60)
        let stats = PassportStats.build(from: [watched, try flight("2", daysAhead: -9)], scope: .allTime, now: .now)
        XCTAssertEqual(stats.flightCount, 2)
        XCTAssertEqual(stats.delays.unobservedFlights, 1)
        XCTAssertEqual(stats.delays.flightsCounted, 1)
        XCTAssertEqual(stats.delays.delayedFlights, 1)
    }

    // MARK: - Background refresh

    func testBackgroundRefreshWaitsUntilThereIsSomethingToLearn() throws {
        let now = Date.now
        XCTAssertNil(BackgroundRefresh.nextDate(for: [], after: now))
        XCTAssertNil(BackgroundRefresh.nextDate(for: DemoFlightProvider.sampleFlights(), after: now))
        XCTAssertNil(BackgroundRefresh.nextDate(for: [try flight(daysAhead: -3)], after: now))
        let ahead = try flight()
        XCTAssertEqual(BackgroundRefresh.nextDate(for: [ahead], after: now),
                       ahead.scheduledDeparture.addingTimeInterval(-3 * 3600))
        XCTAssertEqual(BackgroundRefresh.nextDate(for: [ahead], after: ahead.scheduledDeparture),
                       ahead.scheduledDeparture.addingTimeInterval(15 * 60))
    }

    // MARK: - Links

    func testLinks() {
        let id = UUID()
        func link(_ text: String) -> AppRouter.Link? { AppRouter.link(from: URL(string: text)!) }
        XCTAssertEqual(link("flightdash://flight/\(id.uuidString)"), .flight(id))
        XCTAssertEqual(link("flightdash://add"), .add)
        XCTAssertNil(link("flightdash://flight/nonsense"))
        XCTAssertNil(link("flightdash://settings"))
        XCTAssertNil(link("https://example.com/add"))
        let file = URL(fileURLWithPath: "/tmp/pass.pkpass")
        XCTAssertEqual(AppRouter.link(from: file), .file(file))
    }

    // MARK: - Lists, history and a new install

    func testAFlightWaitingPastMidnightStaysOnTheList() throws {
        let store = store()
        var late = try flight(daysAhead: 0)
        late.scheduledDeparture = .now.addingTimeInterval(-26 * 3600)
        late.scheduledArrival = .now.addingTimeInterval(-20 * 3600)
        late.estimatedDeparture = .now.addingTimeInterval(1800)
        late.estimatedArrival = .now.addingTimeInterval(6 * 3600)
        store.add(late)
        XCTAssertEqual(store.todayFlights.map(\.id), [late.id])
        XCTAssertTrue(store.upcomingFlights.isEmpty)
    }

    func testDelayHistoryThatCannotBeOpenedIsNeverOverwritten() throws {
        let old = try JSONSerialization.data(withJSONObject: ["observations": [], "lastBackfill": ["SFO-JFK": "2026-12-01T00:00:00Z"]])
        try old.write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        let history = DelayHistoryStore(fileURL: file)
        history.markBackfilled(originIATA: "LAX", destinationIATA: "MCO")
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        XCTAssertEqual(try Data(contentsOf: file), old)
        history.loadIfNeeded()
        XCTAssertNotNil(history.lastBackfill["SFO-JFK"])
    }

    func testOneBadHistoryRecordCostsOnlyItself() throws {
        var landed = try flight(daysAhead: -10)
        landed.actualArrival = landed.scheduledArrival.addingTimeInterval(1200)
        landed.phase = .arrived
        XCTAssertTrue(DelayHistoryStore(fileURL: file).record(flown: landed))
        var stored = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        stored["observations"] = (try XCTUnwrap(stored["observations"] as? [Any])) + [["id": 7]]
        try JSONSerialization.data(withJSONObject: stored).write(to: file)
        XCTAssertEqual(DelayHistoryStore(fileURL: file).observations.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: FlightFile.backupURL(for: file).path))
    }

    /// Version one filed sample and unwatched flights as flown on time.
    func testFlownRecordsFromVersionOneAreRebuiltFromTheLog() throws {
        var landed = try flight(daysAhead: -10)
        landed.actualArrival = landed.scheduledArrival.addingTimeInterval(1200)
        XCTAssertTrue(DelayHistoryStore(fileURL: file).record(flown: landed))
        XCTAssertEqual(DelayHistoryStore(fileURL: file).observations.count, 1)
        var stored = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        stored["version"] = nil
        try JSONSerialization.data(withJSONObject: stored).write(to: file)

        let history = DelayHistoryStore(fileURL: file)
        XCTAssertTrue(history.observations.isEmpty)
        XCTAssertTrue(history.record(flown: landed))
    }

    func testFlightsOlderThanTheRecordAreNotNews() throws {
        let history = DelayHistoryStore(fileURL: file)
        var old = try flight(daysAhead: -(DelayObservation.retentionDays + 30))
        old.actualArrival = old.scheduledArrival
        old.phase = .arrived
        XCTAssertFalse(history.record(flown: old))
    }

    func testANewInstallClearsTheKeychainOnce() {
        var cleared = 0
        FreshInstall.clearLeftovers(marker: file) { cleared += 1 }
        FreshInstall.clearLeftovers(marker: file) { cleared += 1 }
        XCTAssertEqual(cleared, 1)
    }

    func testAnInstallThatCannotLeaveAMarkClearsNothing() {
        FreshInstall.clearLeftovers(marker: file.appendingPathComponent("nowhere/installed")) { XCTFail("would clear again next time") }
    }

    func testSettingsAreReadAgainWithoutLosingAnything() {
        let settings = SettingsStore(defaults: defaults)
        defaults.set(["SFO"], forKey: "favoriteAirports")
        settings.reload()
        XCTAssertEqual(settings.favoriteAirports, ["SFO"])
        settings.toggleFavorite("JFK")
        settings.reload()
        XCTAssertEqual(settings.favoriteAirports, ["SFO", "JFK"])
    }
}
