import XCTest
@testable import FlightDeck

/// What an independent review of the app's side of live updates found. Each of
/// these failed before it was put right.
@MainActor
extension LiveTests {
    /// Everything about a flight that an answer can leave out.
    private func details(_ flight: Flight?) -> [String?] {
        [flight?.departureTerminal, flight?.departureGate, flight?.arrivalTerminal, flight?.arrivalGate, flight?.baggageClaim, flight?.aircraftModel,
         flight?.registration, flight?.callSign, flight?.operatedBy, flight?.airlineName, flight?.seat, flight?.note, flight?.inbound?.flightNumber]
    }

    // MARK: 1. What an answer doesn't say

    func testAnAnswerThatDoesNotSayLeavesWhatIsKnown() async throws {
        let live = live()
        let (_, store) = app(live)
        var flight = try flight()
        flight.departureTerminal = "5"; flight.departureGate = "A10"; flight.arrivalTerminal = "8"; flight.arrivalGate = "12"; flight.baggageClaim = "3"
        flight.aircraftModel = "Boeing 777-300ER"; flight.registration = "G-STBA"; flight.callSign = "BAW117"; flight.operatedBy = "Partner Air"
        flight.seat = "14A"; flight.note = "Window"
        flight.inbound = InboundFlight(flightNumber: "BA 116", originIATA: "JFK", scheduledArrival: flight.scheduledDeparture - 7200)
        store.add(flight)
        server.gate = nil
        server.airline = "BA"   // what the service says when it has no name
        try await live.follow(flight)
        XCTAssertTrue(store.flights.first?.isLiveData == true)
        XCTAssertEqual(details(store.flights.first), details(flight), "following it")
        clock += 7200
        let result = await store.refresh(flight)
        XCTAssertEqual(result, .updated)
        XCTAssertEqual(details(store.flights.first), details(flight), "looking again")

        server.gate = "B36"
        clock += 7200
        await store.refresh(flight)
        XCTAssertEqual(store.flights.first?.departureGate, "B36")
        XCTAssertEqual(store.flights.first?.departureTerminal, "5")
    }

    /// The aircraft's own signal can be ahead of what the airline has said.
    func testAnAnswerThatDoesNotKnowYetLeavesWhatTheAircraftShowed() async throws {
        let live = live()
        let (_, store) = app(live)
        var flight = try flight(hoursAhead: -1)
        let landing = flight.scheduledArrival + 1500
        flight.phase = .enRoute; flight.actualDeparture = flight.scheduledDeparture + 600; flight.estimatedArrival = landing
        server.flight = flight
        store.add(flight)
        try await live.follow(flight)
        for look in 1...2 {
            let now = try XCTUnwrap(store.flights.first)
            XCTAssertEqual(now.phase, .enRoute, "\(look)")
            XCTAssertEqual(now.actualDeparture, flight.actualDeparture, "\(look)")
            XCTAssertEqual(now.estimatedArrival, landing, "\(look)")
            clock += 1800
            await store.refresh(now)
        }
        // It went back to the gate: that is an answer.
        server.leavesAt = .now + 5400
        clock += 1800
        await store.refresh(try XCTUnwrap(store.flights.first))
        XCTAssertEqual(store.flights.first?.phase, .scheduled)
        XCTAssertNil(store.flights.first?.actualDeparture)
        XCTAssertGreaterThan(try XCTUnwrap(store.flights.first).bestDeparture, .now)
    }

    /// Before departure, no new time means the old one. Going by a delay that is
    /// over is how someone misses a flight.
    func testADelayThatIsOverIsOver() async throws {
        let live = live()
        let (_, store) = app(live)
        let flight = try flight(hoursAhead: 5)
        server.flight = flight
        server.leavesAt = flight.scheduledDeparture + 2700
        store.add(flight)
        try await live.follow(flight)
        XCTAssertEqual(store.flights.first?.departureDelayMinutes, 45)
        server.leavesAt = nil
        clock += 1800
        await store.refresh(try XCTUnwrap(store.flights.first))
        XCTAssertEqual(store.flights.first?.departureDelayMinutes, 0)
    }

    // MARK: 2, 3. Alerts and a closed app

    func testAfterARestartTheServiceStillSendsTheAlerts() async throws {
        let live = live()
        let flight = try flight()
        try await live.follow(flight)
        await live.setAlerts(address: "abc", preferences: NotificationPreferences())
        XCTAssertTrue(live.sendsAlerts)

        let next = self.live()
        XCTAssertTrue(next.sendsAlerts)
        XCTAssertFalse(next.announces(flight.id), "not before it has been heard from")
        _ = try await next.latest(for: flight)
        XCTAssertTrue(next.announces(flight.id), "or the app would say it a second time")
        await next.setAlerts(address: nil, preferences: NotificationPreferences())
        XCTAssertFalse(self.live().sendsAlerts)

        // A backup brings the setting to a new iPhone, which gets no alerts yet.
        await next.setAlerts(address: "abc", preferences: NotificationPreferences())
        SharedKeychain.set(nil as String?, for: .livePass)
        XCTAssertFalse(self.live().sendsAlerts)
    }

    /// iOS starts the app for an alert without showing a page.
    func testAnAlertBringsAClosedAppUpToDate() async throws {
        let first = live()
        let (_, before) = app(first)
        let flight = try flight(hoursAhead: 5)
        server.flight = flight
        before.add(flight)
        try await first.follow(flight)

        let (_, store) = app(live())
        server.status = "Canceled"
        await PushDelegate.onAlert?(flight.id)
        XCTAssertEqual(store.flights.first?.phase, .cancelled, "its boarding alert would still come")
        XCTAssertEqual(FlightFile.read(from: file)?.first?.phase, .cancelled)
    }

    // MARK: 4. Deleted flights

    func testADeletedFlightIsLetGoWhenUndoIsOver() async throws {
        let live = live()
        let (_, store) = app(live)
        let flight = try flight()
        store.add(flight)
        try await live.follow(flight)
        store.remove(flight)
        await live.refresh(flights: store.flights, removed: store.lastRemoved)
        XCTAssertEqual(server.follows.count, 1, "it can still be taken back")

        // The bar with Undo goes, and with it whatever it was waiting for.
        let bar = Task { await store.forgetRemoved() }
        bar.cancel()
        await bar.value
        XCTAssertNil(store.lastRemoved)
        XCTAssertTrue(server.follows.isEmpty)
        XCTAssertFalse(live.isInUse)
    }

    func testAnAlertAboutADeletedFlightEndsIt() async throws {
        let first = live()
        let (_, before) = app(first)
        let flight = try flight()
        before.add(flight)
        try await first.follow(flight)
        before.remove(flight)
        // The app was ended while Undo was on the screen.
        let (_, store) = app(live())
        XCTAssertTrue(store.flights.isEmpty)
        await PushDelegate.onAlert?(flight.id)
        XCTAssertTrue(server.follows.isEmpty)
    }

    /// A list that couldn't be read isn't an empty one.
    func testAnUnreadListEndsNothing() async throws {
        let first = live()
        let (_, before) = app(first)
        let flight = try flight()
        before.add(flight)
        try await first.follow(flight)
        // As before the iPhone is unlocked for the first time.
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        let (_, store) = app(live())
        XCTAssertFalse(store.isLoaded)
        await PushDelegate.onAlert?(flight.id)
        XCTAssertEqual(server.follows.count, 1)
    }

    // MARK: 5. Nothing is sent before someone asks

    func testTheSubscriptionPageSaysNothingAboutAnyone() async throws {
        let live = live()
        server.perMonth = 12
        await live.checkService()
        XCTAssertEqual(live.flightsPerMonth, 12)
        XCTAssertTrue(live.isReachable)
        XCTAssertFalse(live.isFull)
        server.room = "full"
        await live.checkService()
        XCTAssertTrue(live.isFull)
        server.isDown = true
        await live.checkService()
        XCTAssertFalse(live.isReachable)
        XCTAssertEqual(Set(server.asked.map(\.path)), ["/v1/service"])
        XCTAssertTrue(server.asked.allSatisfy { $0.pass == nil && $0.body.isEmpty && $0.query == nil })
        XCTAssertNil(SharedKeychain.string(for: .livePass))
        XCTAssertNil(live.freeLeft)
    }

    func testTimesFromAnotherWeekAreLookedUpOnlyForThoseWhoFollowedLive() async throws {
        let live = live()
        let (settings, store) = app(live)
        var projected = try flight()
        projected.projectedFrom = projected.scheduledDeparture - 7 * 86_400
        projected.source = .liveLookup
        store.add(projected)
        await store.refreshActive()
        XCTAssertTrue(server.asked.isEmpty)
        XCTAssertNil(settings.confirmsWithinDays)

        let other = try flight(hoursAhead: 40)
        store.add(other)
        try await live.follow(other)
        await live.stop(other.id)
        XCTAssertEqual(settings.confirmsWithinDays, LiveService.reachDays)
        await store.refreshActive()
        XCTAssertNil(store.flights.first { $0.id == projected.id }?.projectedFrom)

        let next = self.live()
        XCTAssertTrue(next.hasFollowed)
        let deleted = await next.forgetMe()
        XCTAssertTrue(deleted)
        XCTAssertFalse(next.hasFollowed)
        XCTAssertFalse(self.live().hasFollowed)
    }

    // MARK: 6. The page that sells it

    func testThePageSaysItIsCheckingBeforeItSaysNo() {
        func shelf(_ isChecking: Bool, reachable: Bool = true, full: Bool = false, product: Bool = true) -> LivePlanStore.Shelf {
            LivePlanStore.shelf(isChecking: isChecking, isReachable: reachable, isFull: full, hasProduct: product)
        }
        XCTAssertEqual(shelf(true, product: false), .checking)
        XCTAssertEqual(shelf(true, reachable: false), .checking, "what it was the last time")
        XCTAssertEqual(shelf(true), .checking, "nobody pays before the service has answered")
        XCTAssertEqual(shelf(false), .forSale)
        XCTAssertEqual(shelf(false, reachable: false), .unreachable)
        XCTAssertEqual(shelf(false, full: true), .full)
        XCTAssertEqual(shelf(false, product: false), .noPrice)
    }

    // MARK: 8. Started before the iPhone was unlocked

    func testWhatCouldNotBeReadAtTheStartIsReadLater() async throws {
        server.hasPaid = true
        let live = live()
        let stopped = try flight(), followed = try flight(hoursAhead: 40)
        await live.use(proof("1"), isActive: true)
        await live.refresh(flights: [stopped, followed])
        await live.stop(stopped.id)
        await live.setAlerts(address: "abc", preferences: NotificationPreferences())
        XCTAssertEqual(server.follows.count, 1)

        let (saved, pass) = (try XCTUnwrap(defaults.persistentDomain(forName: suite)), SharedKeychain.string(for: .livePass))
        defaults.removePersistentDomain(forName: suite)
        SharedKeychain.set(nil as String?, for: .livePass)
        let next = self.live()
        XCTAssertTrue(next.follows.isEmpty)
        defaults.setPersistentDomain(saved, forName: suite)
        SharedKeychain.set(pass, for: .livePass)

        next.reload()
        XCTAssertEqual(Array(next.follows.keys), [followed.id])
        XCTAssertTrue(next.sendsAlerts)
        await next.use(proof("1"), isActive: true)
        await next.refresh(flights: [stopped, followed])
        XCTAssertFalse(next.isFollowing(stopped), "it was stopped")
        XCTAssertEqual(server.follows.count, 1)
    }

    // MARK: 9. A new iPhone

    func testASubscribersNewIPhoneUsesNoFreeFlight() async throws {
        server.knowsPurchases = true
        let flight = try flight()
        let old = live()
        await old.use(proof("1"), isActive: true)
        await old.refresh(flights: [flight])
        XCTAssertEqual(old.follows[flight.id]?.kind, .paid)

        // The backup brings everything but the pass, and the service has never
        // seen this iPhone. The App Store answers last.
        SharedKeychain.set(nil as String?, for: .livePass)
        server = FakeServer()
        server.flight = flight
        server.knowsPurchases = true
        let new = live()
        await new.refresh(flights: [flight])
        await new.use(proof("1"), isActive: true)
        await new.refresh(flights: [flight])
        XCTAssertEqual(new.follows[flight.id]?.kind, .paid)
        XCTAssertEqual(server.freeLeft, 2)
    }

    func testAServiceThatLostThePurchaseIsShownItAgain() async throws {
        server.knowsPurchases = true
        let live = live()
        let first = try flight(), second = try flight(hoursAhead: 40)
        await live.use(proof("1"), isActive: true)
        await live.refresh(flights: [first])
        server.hasPaid = false
        await live.refresh(flights: [first, second])
        XCTAssertEqual(live.follows[second.id]?.kind, .paid)
        XCTAssertEqual(server.freeLeft, 2)
    }

    // MARK: 10. Another airport

    func testADiversionIsShownAndAnotherFlightIsNot() async throws {
        let live = live()
        let (_, store) = app(live)
        let flight = try flight(hoursAhead: 5)
        server.flight = flight
        store.add(flight)
        try await live.follow(flight)
        func look() async -> Flight? {
            clock += 1800
            await store.refresh(store.flights[0])
            return store.flights.first
        }

        // Not this flight, whatever it says.
        server.goesTo = "BOS"; server.gate = "Z99"
        server.number = "BA 119"
        var seen = await look()
        XCTAssertEqual([seen?.phase.rawValue, seen?.departureGate], ["scheduled", "B36"], "another number")
        server.number = "BA 117"
        server.flight.originIATA = "LGW"
        seen = await look()
        XCTAssertEqual([seen?.phase.rawValue, seen?.departureGate], ["scheduled", "B36"], "another airport to leave from")
        server.flight.originIATA = "LHR"
        server.flight.scheduledDeparture += 3 * 3600
        seen = await look()
        XCTAssertEqual([seen?.phase.rawValue, seen?.departureGate], ["scheduled", "B36"], "another time")
        server.flight = flight

        // The same departure can't be two flights.
        server.status = "EnRoute"
        seen = await look()
        XCTAssertEqual(seen?.phase, .diverted)
        XCTAssertEqual([seen?.id.uuidString, seen?.originIATA, seen?.destinationIATA], [flight.id.uuidString, "LHR", "JFK"])
        XCTAssertEqual(seen?.scheduledArrival, flight.scheduledArrival)
        XCTAssertTrue(live.isFollowing(try XCTUnwrap(seen)))
        server.status = "Diverted"
        seen = await look()
        XCTAssertEqual(seen?.phase, .diverted)
        await live.refresh(flights: store.flights)
        XCTAssertEqual(server.follows.count, 1, "still the flight it was")
    }

    func testAFirstAnswerAboutAnotherFlightChangesNothing() async throws {
        let live = live()
        let (_, store) = app(live)
        let flight = try flight()
        store.add(flight)
        server.goesTo = "BOS"; server.number = "BA 119"
        try await live.follow(flight)
        XCTAssertTrue(live.isFollowing(flight))
        XCTAssertEqual(store.flights.first, flight)
    }

    // MARK: 11. Free flights that are used

    func testDeletingDoesNotPromiseFreeFlightsAgain() async throws {
        let live = live()
        for _ in 1...2 { try await live.follow(try flight()) }
        XCTAssertTrue(live.isKnown)
        let deleted = await live.forgetMe()
        XCTAssertTrue(deleted)
        XCTAssertEqual(live.freeLeft, 0)
        XCTAssertFalse(live.isKnown, "there is nothing left to delete")
        XCTAssertEqual(self.live().freeLeft, 0)
        // Installed again, the app can't know without asking.
        XCTAssertFalse(LiveCard.freeFlights(left: nil).contains("Your first"), "may not be true")
        XCTAssertTrue(LiveCard.freeFlights(left: nil).contains("If this one has had them"))
    }

    // MARK: 12. A newer service

    func testAWordTheAppDoesNotKnowIsSkipped() async throws {
        let live = live()
        let flight = try flight()
        server.state = "resting"
        try await live.follow(flight)
        XCTAssertEqual(live.follows[flight.id]?.state, .live, "it came with a flight")
        XCTAssertEqual(live.freeLeft, 1, "the rest of the answer counts")
        server.strangers = [["id": "f9", "flight": UUID().uuidString, "kind": "gift", "state": "live"], ["what": "is this"]]
        server.freeLeft = 0
        await live.refresh(flights: [flight])
        XCTAssertTrue(live.isFollowing(flight))
        XCTAssertEqual(live.freeLeft, 0)
    }
}
