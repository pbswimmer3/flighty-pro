import UserNotifications
import XCTest
@testable import FlightDeck

/// What an alert changes while the app is closed, and what the app makes of it.
///
/// This is the extension's own code, run here without the extension. That iOS
/// runs it with an alert, only a real iPhone can show.
@MainActor
extension LiveTests {
    /// iOS's list of planned alerts, as slow as the real one.
    private final class Center: PlannedAlertCenter {
        var requests: [UNNotificationRequest] = []
        /// Everything that was planned at any time, to see that none was missing in between.
        var fewest = Int.max

        func plannedIdentifiers() async -> [String] {
            try? await Task.sleep(for: .milliseconds(5))
            return requests.map(\.identifier)
        }

        func add(_ request: UNNotificationRequest) async throws {
            try? await Task.sleep(for: .milliseconds(2))
            requests.removeAll { $0.identifier == request.identifier }
            requests.append(request)
            fewest = min(fewest, requests.count)
        }

        func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
            requests.removeAll { identifiers.contains($0.identifier) }
        }

        func says(of flight: UUID) -> [String] {
            requests.filter { $0.identifier.contains(flight.uuidString) }.map { "\($0.content.title): \($0.content.body)" }.sorted()
        }

        func fires(_ alert: FlightAlert, for flight: UUID) -> TimeInterval? {
            (requests.first { $0.identifier.hasSuffix("\(flight.uuidString).\(alert.rawValue)") }?.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval
        }
    }

    private func pushed(_ id: UUID) -> [AnyHashable: Any] {
        ["aps": ["alert": ["title": "BA 117 delayed 2h 0m"], "thread-id": id.uuidString, "mutable-content": 1], "news": server.wire()]
    }

    private func says(_ flight: Flight) -> [String] {
        PlannedAlerts.list(for: [flight], preferences: NotificationPreferences(), now: clock).map { "\($0.content.title): \($0.content.body)" }.sorted()
    }

    /// A followed flight, with the app closed again, and what iOS then holds.
    private func closed(hoursAhead: Double = 5, change: (inout Flight) -> Void = { _ in }) async throws -> (flight: Flight, center: Center) {
        let live = live()
        let (settings, store) = app(live)
        var flight = try flight(hoursAhead: hoursAhead)
        change(&flight)
        server.flight = flight
        server.told = clock - 3600
        store.add(flight)
        try await live.follow(flight)
        let followed = try XCTUnwrap(store.flights.first)
        let center = Center()
        center.requests = PlannedAlerts.list(for: store.flights, preferences: settings.notifications, now: clock).map { $0.request(from: clock) }
        return (followed, center)
    }

    private func widget(_ id: UUID) -> FlightSnapshot? { FlightSnapshot.stored()?.first { $0.id == id } }

    private func delay(_ flight: Flight, by minutes: Double, gate: String, told: Date) {
        server.leavesAt = flight.scheduledDeparture + minutes * 60
        server.landsAt = flight.scheduledArrival + minutes * 60
        server.gate = gate
        server.told = told
    }

    // MARK: With the app closed

    func testAnAlertBringsTheWidgetAndThePlannedAlertsAlong() async throws {
        let (flight, center) = try await closed()
        let before = try XCTUnwrap(center.fires(.boarding, for: flight.id))
        center.requests.append(UNNotificationRequest(identifier: "flightdeck.\(UUID().uuidString).boarding", content: UNNotificationContent(), trigger: nil))
        center.requests.append(UNNotificationRequest(identifier: "flightdeck.\(flight.id.uuidString).gateChange.\(UUID().uuidString)", content: UNNotificationContent(), trigger: nil))
        delay(flight, by: 120, gate: "C62", told: clock)

        await AlertNews.take(pushed(flight.id), center: center, now: clock)

        XCTAssertEqual(widget(flight.id)?.gate, "C62")
        XCTAssertEqual(widget(flight.id)?.departure, flight.scheduledDeparture + 7200)
        XCTAssertEqual(try XCTUnwrap(center.fires(.boarding, for: flight.id)), before + 7200, accuracy: 1)
        XCTAssertTrue(center.says(of: flight.id).contains { $0.hasPrefix("BA 117 should be boarding: Gate C62 at LHR.") })
        XCTAssertEqual(center.requests.count { !$0.identifier.contains(flight.id.uuidString) }, 1, "another flight's")
        XCTAssertEqual(center.requests.count { $0.identifier.contains("gateChange") }, 1, "one about a change isn't a planned one")
        XCTAssertGreaterThanOrEqual(center.fewest, 7, "cut short at any moment, it leaves alerts and not a gap")
    }

    /// What the extension plans and what the app plans once it is open are the same.
    func testTheAppPlansTheSameAlertsAsTheExtension() async throws {
        let (flight, center) = try await closed { $0.originIATA = "SFO"; $0.destinationIATA = "NRT" }
        delay(flight, by: 95, gate: "G9", told: clock)
        await AlertNews.take(pushed(flight.id), center: center, now: clock)
        let (_, store) = app(live())
        store.loadIfNeeded()
        store.takeNews()
        let known = try XCTUnwrap(store.flights.first)
        XCTAssertEqual(known.departureGate, "G9")
        XCTAssertEqual(center.says(of: flight.id), says(known))
        XCTAssertEqual(widget(flight.id), SnapshotPublisher.snapshot(of: known, at: clock))
    }

    func testAFlightThatIsOffHasNoPlannedAlertsLeft() async throws {
        for (status, phase) in [("Canceled", FlightPhase.cancelled), ("Diverted", .diverted)] {
            let (flight, center) = try await closed()
            XCTAssertFalse(center.requests.isEmpty)
            server.status = status
            server.told = clock
            await AlertNews.take(pushed(flight.id), center: center, now: clock)
            XCTAssertEqual(center.says(of: flight.id), [], status)
            XCTAssertEqual(widget(flight.id)?.phase, SnapshotPublisher.snapshot(of: { var off = flight; off.phase = phase; return off }(), at: clock).phase, status)
            server.status = "Expected"
            KeptFlights.clear()
        }
    }

    func testAlertsThatAreSwitchedOffStayOff() async throws {
        let (flight, center) = try await closed()
        var kept = try XCTUnwrap(KeptFlights.load())
        kept.preferences.isEnabled = false
        kept.save()
        delay(flight, by: 120, gate: "C62", told: clock)
        await AlertNews.take(pushed(flight.id), center: center, now: clock)
        XCTAssertEqual(center.says(of: flight.id), [])
        XCTAssertEqual(widget(flight.id)?.gate, "C62", "the widget is not an alert")
    }

    // MARK: Which news counts

    func testOlderNewsNeverComesBack() async throws {
        let (flight, center) = try await closed()
        delay(flight, by: 120, gate: "C62", told: clock)
        await AlertNews.take(pushed(flight.id), center: center, now: clock)
        let after = center.says(of: flight.id)
        delay(flight, by: 0, gate: "B40", told: clock - 60)
        await AlertNews.take(pushed(flight.id), center: center, now: clock)
        XCTAssertEqual(widget(flight.id)?.gate, "C62")
        XCTAssertEqual(center.says(of: flight.id), after)
        XCTAssertEqual(KeptFlights.load()?.entries[flight.id]?.news?.answer.departure?.gate, "C62")

        // The app, open since: an answer from before the alert doesn't count either.
        let (_, store) = app(live())
        store.loadIfNeeded()
        await store.refresh(flight)
        XCTAssertEqual(store.flights.first?.departureGate, "C62")
        XCTAssertNil(KeptFlights.load()?.entries[flight.id]?.news, "taken in")
        clock += 7200
        await store.refresh(try XCTUnwrap(store.flights.first))
        XCTAssertEqual(store.flights.first?.departureGate, "C62")
        server.told = clock
        clock += 7200
        await store.refresh(try XCTUnwrap(store.flights.first))
        XCTAssertEqual(store.flights.first?.departureGate, "B40", "later news does")
    }

    /// A new time and a new gate are two alerts in the same second.
    func testTwoAlertsAtOnceBothEndWell() async throws {
        for newestFirst in [false, true] {
            let (flight, center) = try await closed()
            delay(flight, by: 60, gate: "C1", told: clock - 30)
            let one = pushed(flight.id)
            delay(flight, by: 120, gate: "C62", told: clock)
            let two = pushed(flight.id)
            await withTaskGroup(of: Void.self) { group in
                for info in newestFirst ? [two, one] : [one, two] {
                    group.addTask { @MainActor in await AlertNews.take(info, center: center, now: self.clock) }
                }
            }
            let known = try XCTUnwrap(KeptFlights.load()?.entries[flight.id]?.flight)
            XCTAssertEqual(known.departureGate, "C62")
            XCTAssertEqual(widget(flight.id)?.gate, "C62")
            XCTAssertEqual(center.says(of: flight.id), says(known))
            (server.leavesAt, server.landsAt) = (nil, nil)
            KeptFlights.clear()
        }
    }

    func testAnAlertThatSaysNothingUsefulChangesNothing() async throws {
        let (flight, center) = try await closed()
        let before = center.says(of: flight.id), kept = KeptFlights.load(), shown = widget(flight.id)
        let aps: [String: Any] = ["thread-id": flight.id.uuidString]
        var elsewhere = server.wire()
        elsewhere["departure"] = ["airport": ["iata": "CDG"], "scheduledTime": ["utc": "2027-01-12 15:00Z"]]
        elsewhere["updated"] = "2040-01-01T00:00:00.000Z"
        var notLive = server.wire()
        notLive["live"] = false
        notLive["updated"] = "2040-01-01T00:00:00.000Z"
        var undated = server.wire()
        undated["updated"] = "soon"
        let useless: [[AnyHashable: Any]] = [[:], ["aps": aps], ["aps": aps, "news": "gate C62"], ["aps": aps, "news": ["departure": 7]],
                                             ["aps": aps, "news": elsewhere], ["aps": aps, "news": notLive], ["aps": aps, "news": undated],
                                             ["aps": ["thread-id": UUID().uuidString], "news": server.wire()]]
        for info in useless {
            await AlertNews.take(info, center: center, now: clock)
            XCTAssertEqual(center.says(of: flight.id), before)
            XCTAssertEqual(KeptFlights.load(), kept)
            XCTAssertEqual(widget(flight.id), shown)
        }
    }

    // MARK: The app, opened later

    /// In Airplane Mode, too, with nothing to ask.
    func testTheAppKnowsWhatTheAlertSaidWithoutAConnection() async throws {
        let (flight, center) = try await closed { $0.seat = "14A"; $0.note = "Window" }
        let kept = try XCTUnwrap(KeptFlights.load()?.entries[flight.id]?.flight)
        XCTAssertEqual([kept.seat, kept.note], [nil, nil], "neither is needed outside the app")
        delay(flight, by: 132, gate: "B17", told: clock)
        await AlertNews.take(pushed(flight.id), center: center, now: clock)

        server.isDown = true
        let live = live()
        let (_, store) = app(live)
        store.loadIfNeeded()
        await store.refreshLive()
        let known = try XCTUnwrap(store.flights.first)
        XCTAssertFalse(live.isReachable)
        XCTAssertEqual(known.departureGate, "B17")
        XCTAssertEqual(known.departureDelayMinutes, 132)
        XCTAssertEqual([known.seat, known.note], ["14A", "Window"])
        XCTAssertEqual(FlightFile.read(from: file)?.first?.departureGate, "B17", "and still does next time")
        XCTAssertNil(KeptFlights.load()?.entries[flight.id]?.news)

        // Online again, the service says the same, and there is nothing to announce.
        server.isDown = false
        clock += 7200
        await store.refresh(known)
        XCTAssertEqual(FlightChange.between(known, try XCTUnwrap(store.flights.first)).map(\.title), [])
    }

    /// The app is open and saves its list before it looks at the news.
    func testNewsOutlastsWhatTheAppSavesMeanwhile() async throws {
        let (flight, center) = try await closed()
        let (_, store) = app(live())
        store.loadIfNeeded()
        delay(flight, by: 120, gate: "C62", told: clock)
        await AlertNews.take(pushed(flight.id), center: center, now: clock)
        store.setSeat("2B", for: flight)
        XCTAssertNotNil(KeptFlights.load()?.entries[flight.id]?.news)
        store.takeNews()
        XCTAssertEqual(store.flights.first?.departureGate, "C62")
        XCTAssertEqual(store.flights.first?.seat, "2B")
    }

    // MARK: Nothing stays behind

    func testAFlightThatIsNoLongerFollowedIsForgotten() async throws {
        let ends: [(String, (LiveStore, FlightStore, Flight) async throws -> Void)] = [
            ("stopped", { live, _, flight in await live.stop(flight.id) }),
            ("deleted", { _, store, flight in store.remove(flight) }),
            ("all deleted", { _, store, _ in store.clearAll() }),
            ("live data deleted", { live, _, _ in _ = await live.forgetMe() }),
            ("a new installation", { _, _, _ in
                FreshInstall.clearLeftovers(marker: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
            }),
        ]
        for (name, end) in ends {
            let live = live()
            let (_, store) = app(live)
            let flight = try flight(hoursAhead: 5)
            server.flight = flight
            server.told = clock - 3600
            store.add(flight)
            try await live.follow(flight)
            XCTAssertNotNil(KeptFlights.load()?.entries[flight.id], name)
            try await end(live, store, flight)
            XCTAssertNil(KeptFlights.load(), name)

            let center = Center()
            delay(flight, by: 120, gate: "C62", told: clock)
            await AlertNews.take(pushed(flight.id), center: center, now: clock)
            XCTAssertEqual(center.says(of: flight.id), [], name)
            XCTAssertNotEqual(widget(flight.id)?.gate, "C62", name)
            store.clearAll()
            (server.leavesAt, server.landsAt, server.gate, server.freeLeft, server.follows) = (nil, nil, "B36", 2, [])
        }
    }

    // MARK: The list of planned alerts

    func testEveryPlannedAlertCanBeFoundAgain() throws {
        let flight = try flight(hoursAhead: 40)
        let planned = PlannedAlerts.list(for: [flight], preferences: NotificationPreferences(), now: clock).map(\.identifier)
        XCTAssertEqual(Set(planned), Set(PlannedAlerts.identifiers(for: flight.id)))
    }

    /// Over iOS's limit it would drop some without a word.
    func testOneFlightDoesNotPushOutTheOthers() async throws {
        let center = Center(), flight = try flight(hoursAhead: 40)
        center.requests = (0..<PlannedAlerts.maxPending - 2).map {
            UNNotificationRequest(identifier: "flightdeck.\(UUID().uuidString).\($0)", content: UNNotificationContent(), trigger: nil)
        }
        await PlannedAlerts.replace(for: flight, preferences: NotificationPreferences(), in: center, now: clock)
        XCTAssertEqual(center.requests.count, PlannedAlerts.maxPending)
    }
}
