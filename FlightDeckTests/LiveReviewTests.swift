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

    /// The airline moves the flight by two hours. Whether a closed airport is in
    /// its way goes by the new times, at both ends.
    func testAClosedAirportCountsForTheTimesLiveGives() async throws {
        let live = live()
        let (_, store) = app(live)
        var planned = try flight(hoursAhead: 3)
        planned.originIATA = "BOS"
        server.flight = planned
        let moved = 2.0 * 3600
        server.leavesAt = planned.scheduledDeparture + moved
        server.landsAt = planned.scheduledArrival + moved
        store.add(planned)
        try await live.follow(planned)
        let now = try XCTUnwrap(store.flights.first)
        XCTAssertEqual(now.departureDelayMinutes, 120)

        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX"); format.timeZone = .gmt; format.dateFormat = "yyMMddHHmm"
        /// Whether an airport that is closed for the hour around a time is named as a reason for a delay.
        func counts(closedAt time: Date, isOrigin: Bool, for flight: Flight) -> Bool {
            let airport = isOrigin ? "BOS" : "JFK"
            let hours = [time - 1800, time + 1800].map(format.string).joined(separator: "-")
            let closed = AirportEvent(airportIATA: airport, kind: .closure, notice: ClosureNotice("!\(airport) 12/036 \(airport) AD AP CLSD \(hours)"))
            let context = isOrigin ? ForecastContext(originEvents: [closed]) : ForecastContext(destinationEvents: [closed])
            return ArrivalForecaster.forecast(for: flight, history: [], context: context, now: clock)?.factors.contains { $0.label == "Airport Closed at \(airport)" } == true
        }
        for (time, isOrigin) in [(planned.scheduledDeparture, true), (planned.scheduledArrival, false)] {
            XCTAssertTrue(counts(closedAt: time, isOrigin: isOrigin, for: planned))
            XCTAssertFalse(counts(closedAt: time, isOrigin: isOrigin, for: now), "it has reopened by then")
            XCTAssertFalse(counts(closedAt: time + moved, isOrigin: isOrigin, for: planned))
            XCTAssertTrue(counts(closedAt: time + moved, isOrigin: isOrigin, for: now), "the delay moves the flight into it")
        }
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

    #if os(iOS)
    /// The same by the way iOS comes in. "Done" lets iOS put the app to sleep,
    /// so by then nothing may be left to do. That iOS does come in, only a real
    /// iPhone can show: the Simulator starts the app and leaves it at that.
    func testIOSHearsDoneOnceTheCancelledFlightsAlertsAreGone() async throws {
        let first = live()
        let (_, before) = app(first)
        let flight = try flight(hoursAhead: 5)
        server.flight = flight
        before.add(flight)
        try await first.follow(flight)
        func planned(_ store: FlightStore) -> [String] {
            NotificationService.shared.planned(for: store.flights, preferences: NotificationPreferences()).map(\.content.title)
        }
        func widget() -> FlightSnapshot? { FlightSnapshot.stored()?.first { $0.id == flight.id } }
        XCTAssertTrue(planned(before).contains("\(flight.displayNumber) should be boarding"))
        XCTAssertEqual(widget()?.phase, .scheduled)

        let (_, store) = app(live())
        server.status = "Canceled"
        let answer = await withCheckedContinuation { done in
            PushDelegate().application(.shared, didReceiveRemoteNotification: ["aps": ["thread-id": flight.id.uuidString]]) { done.resume(returning: $0) }
        }
        XCTAssertEqual(answer, .newData)
        XCTAssertEqual(planned(store), [])
        XCTAssertEqual(widget()?.phase, .cancelled)
    }
    #endif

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

    // MARK: - The second look

    // MARK: A. A gate that isn't true any more

    private func gates(_ flight: Flight?) -> [String?] {
        [flight?.departureTerminal, flight?.departureGate, flight?.arrivalTerminal, flight?.arrivalGate, flight?.baggageClaim]
    }

    func testAGateGoesWithItsTerminal() async throws {
        let live = live()
        let (_, store) = app(live)
        let flight = try flight(hoursAhead: 5)
        server.flight = flight
        server.terminal = "5"; server.gate = "B36"
        store.add(flight)
        try await live.follow(flight)
        XCTAssertEqual(gates(store.flights.first), ["5", "B36", nil, nil, nil])
        func look() async -> [String?] {
            clock += 1800
            await store.refresh(store.flights[0])
            return gates(store.flights.first)
        }
        server.terminal = "3"; server.gate = nil
        var seen = await look()
        XCTAssertEqual(seen, ["3", nil, nil, nil, nil], "B36 is in the other terminal")
        server.gate = "12"
        seen = await look()
        XCTAssertEqual(seen, ["3", "12", nil, nil, nil])
        server.gate = nil
        seen = await look()
        XCTAssertEqual(seen, ["3", nil, nil, nil, nil], "taken back")
        server.terminal = nil
        seen = await look()
        XCTAssertEqual(seen, [nil, nil, nil, nil, nil], "taken back")
        // Also after the app was closed, which is when it is read from the file.
        server.gate = "14"
        _ = await look()
        let next = self.live()
        let (_, again) = app(next)
        XCTAssertEqual(again.flights.first?.departureGate, "14")
        server.gate = nil
        clock += 1800
        await again.refresh(again.flights[0])
        XCTAssertNil(again.flights.first?.departureGate)
    }

    func testWhatWasTypedStaysUntilTheServiceKnowsBetter() throws {
        var typed = try flight(hoursAhead: 5)
        typed.departureTerminal = "5"; typed.departureGate = "A10"; typed.arrivalGate = "12"
        func answer(terminal: String? = nil, gate: String? = nil, arrivalGate: String? = nil) throws -> Flight {
            var answer = try flight(hoursAhead: 5)
            answer.isLiveData = true
            answer.departureTerminal = terminal; answer.departureGate = gate; answer.arrivalGate = arrivalGate
            return answer
        }
        XCTAssertEqual(gates(try answer().keepingOwnDetails(of: typed)), ["5", "A10", nil, "12", nil])
        XCTAssertEqual(gates(try answer(terminal: "T5").keepingOwnDetails(of: typed)), ["T5", "A10", nil, "12", nil], "the same terminal")
        XCTAssertEqual(gates(try answer(terminal: "3").keepingOwnDetails(of: typed)), ["3", nil, nil, "12", nil], "a gate in the other one")
        let known = try answer(gate: "B1", arrivalGate: "12").keepingOwnDetails(of: typed)
        XCTAssertEqual(gates(known), ["5", "B1", nil, "12", nil])
        XCTAssertEqual(gates(try answer().keepingOwnDetails(of: known)), ["5", nil, nil, nil, nil], "only what the service had said is taken back")

        // After it has left, where it left from is history, not news.
        var gone = known
        gone.phase = .enRoute; gone.actualDeparture = .now
        var later = try answer()
        later.phase = .enRoute; later.actualDeparture = .now
        XCTAssertEqual(later.keepingOwnDetails(of: gone).departureGate, "B1")

        // A schedule, for someone who doesn't follow it, says nothing about gates.
        var schedule = try answer()
        schedule.isLiveData = false
        XCTAssertEqual(gates(schedule.keepingOwnDetails(of: known)), gates(known))

        // Saved by a version that didn't note who said what: a live answer had
        // replaced everything, so all of it came from there.
        var old = typed
        old.isLiveData = true
        XCTAssertEqual(gates(try answer().keepingOwnDetails(of: old)), [nil, nil, nil, nil, nil])
    }

    func testATypedGateCanBeCorrectedWhileTheFlightIsFollowed() async throws {
        let live = live()
        let (_, store) = app(live)
        var flight = try flight(hoursAhead: 5)
        flight.departureGate = "A10"
        server.flight = flight
        server.terminal = "5"; server.gate = nil
        store.add(flight)
        try await live.follow(flight)
        XCTAssertEqual(gates(store.flights.first), ["5", "A10", nil, nil, nil])

        func correct(_ change: (inout FlightDraft) -> Void, meanwhile: () async -> Void = {}) async {
            let offered = FlightDraft(editing: store.flights[0])
            var draft = offered
            change(&draft)
            await meanwhile()
            store.update(draft.groundDetails(changedFrom: offered, on: store.flights[0], gateIn: nil))
        }
        await correct { $0.gate = " a11 "; $0.seat = "14a" }
        XCTAssertEqual(gates(store.flights.first), ["5", "A11", nil, nil, nil])
        XCTAssertEqual(store.flights.first?.seat, "14A")
        XCTAssertTrue(live.isFollowing(flight))
        clock += 1800
        await store.refresh(store.flights[0])
        XCTAssertEqual(store.flights.first?.departureGate, "A11", "nobody has said anything else")

        // The service names one while the form is open.
        await correct({ $0.gate = "A12"; $0.seat = "15A" }) {
            server.gate = "C62"
            clock += 1800
            await store.refresh(store.flights[0])
        }
        XCTAssertEqual(store.flights.first?.departureGate, "C62")
        XCTAssertEqual(store.flights.first?.seat, "15A")
        await live.refresh(flights: store.flights)
        XCTAssertEqual(server.follows.count, 1)
    }

    /// Live says terminal 5, then none, then 3. Whoever typed a gate meant
    /// one in terminal 5.
    func testATypedGateStaysInItsTerminal() async throws {
        let live = live()
        var (_, store) = app(live)
        let flight = try flight(hoursAhead: 5)
        server.flight = flight
        server.terminal = "5"; server.gate = nil
        store.add(flight)
        try await live.follow(flight)
        func says(_ terminal: String?) async -> [String?] {
            server.terminal = terminal
            clock += 1800
            await store.refresh(store.flights[0])
            return Array(gates(store.flights.first).prefix(2))
        }
        func type(_ gate: String, in shown: String?) {
            let offered = FlightDraft(editing: store.flights[0])
            var draft = offered
            draft.gate = gate
            store.update(draft.groundDetails(changedFrom: offered, on: store.flights[0], gateIn: shown))
        }
        type("B36", in: "5")
        var seen = await says(nil)
        XCTAssertEqual(seen, [nil, "B36"], "taking back the terminal says nothing about the gate")
        seen = await says("T5")
        XCTAssertEqual(seen, ["T5", "B36"], "the same terminal")
        _ = await says(nil)
        // Also after the app was closed, and with the seat corrected meanwhile.
        (_, store) = app(self.live())
        var draft = FlightDraft(editing: store.flights[0])
        draft.seat = "14A"
        store.update(try XCTUnwrap(draft.applied(to: store.flights[0])))
        let next = self.live()
        (_, store) = app(next)
        seen = await says("3")
        XCTAssertEqual(seen, ["3", nil], "B36 is in terminal 5")

        // Typed when nobody had named a terminal: it can be in any.
        _ = await says(nil)
        type("C2", in: nil)
        seen = await says("3")
        XCTAssertEqual(seen, ["3", "C2"])
        _ = await says(nil)
        seen = await says("1")
        XCTAssertEqual(seen, ["1", nil], "by now it was in terminal 3")
    }

    /// The page goes on changing under an open form.
    func testAGateTypedWhileTheTerminalMoves() async throws {
        let live = live()
        let (_, store) = app(live)
        let flight = try flight(hoursAhead: 5)
        server.flight = flight
        server.terminal = nil; server.gate = nil
        store.add(flight)
        try await live.follow(flight)
        func says(_ terminal: String?) async {
            server.terminal = terminal
            clock += 1800
            await store.refresh(store.flights[0])
        }
        /// - Parameter shown: the terminal the form named when the gate was typed.
        func save(_ gate: String, typed terminal: String = "", shown: String?, from before: String?, to after: String?) async -> [String?] {
            var clean = store.flights[0]
            clean.departureGate = nil; clean.departureTerminal = nil; clean.heard = nil
            store.update(clean)
            await says(before)
            // The service's own terminal isn't in the draft, but above the field.
            var offered = FlightDraft(editing: store.flights[0])
            offered.terminal = ""
            var draft = offered
            draft.gate = gate; draft.terminal = terminal
            await says(after)
            store.update(draft.groundDetails(changedFrom: offered, on: store.flights[0], gateIn: shown))
            return Array(gates(store.flights.first).prefix(2))
        }
        var saved = await save("B36", shown: "5", from: "5", to: "3")
        XCTAssertEqual(saved, ["3", nil], "typed for terminal 5")
        saved = await save("B36", shown: "3", from: "5", to: "3")
        XCTAssertEqual(saved, ["3", "B36"], "typed after the form showed terminal 3")
        saved = await save("B36", shown: nil, from: nil, to: "3")
        XCTAssertEqual(saved, ["3", "B36"], "typed without a terminal")
        saved = await save("B36", typed: "5", shown: nil, from: nil, to: "3")
        XCTAssertEqual(saved, ["3", nil], "typed with terminal 5")
        saved = await save("B36", typed: "t3", shown: nil, from: nil, to: "3")
        XCTAssertEqual(saved, ["3", "B36"])
        saved = await save("B36", shown: "5", from: "5", to: nil)
        XCTAssertEqual(saved, [nil, "B36"])
        await says("3")
        XCTAssertEqual(Array(gates(store.flights.first).prefix(2)), ["3", nil], "typed for terminal 5")
    }

    /// With someone's own key there is no Stop, so the page has to name the way.
    func testWhoKeepsTheTimesIsKnown() async throws {
        let live = live()
        let (settings, store) = app(live)
        let flight = try flight()
        store.add(flight)
        XCTAssertNil(settings.keeper(of: store.flights[0]))
        try await live.follow(flight)
        XCTAssertEqual(settings.keeper(of: store.flights[0]), .live)
        settings.aeroDataBoxKey = "made-up"
        settings.usesOwnKey = true
        defer { settings.aeroDataBoxKey = "" }
        XCTAssertEqual(settings.keeper(of: store.flights[0]), .ownKey)
        // Switched off, or stopped: nobody, so everything can be edited again.
        settings.usesOwnKey = false
        await live.stop(flight.id)
        XCTAssertNil(settings.keeper(of: store.flights[0]))
        var known = store.flights[0]
        known.isLiveData = true
        XCTAssertNil(settings.keeper(of: known), "heard with a key that is off now")
    }

    // MARK: Stopped, and followed again

    /// Stop promises that the same flight can be followed again without using
    /// another one, and the page of a followed flight sends people to Stop.
    func testAStoppedFlightCanBeFollowedAgainWhenTheFreeOnesAreUsed() async throws {
        let first = live()
        var (_, store) = app(first)
        server.knowsLegs = true
        server.freeLeft = 1
        let flight = try flight()
        var other = try self.flight()
        other.flightNumber = "118"
        store.add(flight)
        try await first.follow(flight)
        await first.stop(flight.id)
        XCTAssertEqual(first.freeLeft, 0)
        func offered(_ flight: Flight, by live: LiveStore, plan: LivePlanStore.Plan = .none) -> Bool {
            let needsPlan = LiveCard.needsPlan(flight, live: live, plan: plan)
            XCTAssertEqual(LiveCard.price(of: flight, live: live, plan: plan).contains("doesn't use another"), !needsPlan)
            return !needsPlan
        }
        XCTAssertTrue(offered(flight, by: first), "it leads to the subscription")
        XCTAssertTrue(offered(flight, by: first, plan: .ended(.now)))
        XCTAssertFalse(offered(other, by: first))

        // The same after the app was closed, and with the times corrected, which
        // is what someone stops it for.
        let next = live()
        (_, store) = app(next)
        var draft = FlightDraft(editing: store.flights[0])
        draft.gate = "A10"; draft.arrival?.minute = 1
        store.update(try XCTUnwrap(draft.applied(to: store.flights[0])))
        XCTAssertTrue(offered(store.flights[0], by: next))
        try await next.follow(store.flights[0])
        XCTAssertTrue(next.isFollowing(flight))
        XCTAssertEqual(server.freeLeft, 0)

        // Deleted, and added again by hand.
        await next.refresh(flights: [])
        XCTAssertEqual(server.follows.count, 0)
        XCTAssertTrue(offered(try self.flight(), by: next))
        // On another day it is another flight.
        var tomorrow = try self.flight()
        tomorrow.scheduledDeparture += 86_400; tomorrow.scheduledArrival += 86_400
        XCTAssertFalse(offered(tomorrow, by: next))

        // The service has the last word, for example after a refund.
        server.knowsLegs = false
        let again = try self.flight()
        do { try await next.follow(again); XCTFail("followed") } catch { XCTAssertEqual(error as? LiveError, .trialUsed) }
        XCTAssertFalse(offered(again, by: next))
    }

    func testAfterDeletingTheLiveDataAStoppedFlightNeedsAnother() async throws {
        let live = live()
        server.knowsLegs = true
        server.freeLeft = 1
        let flight = try flight()
        try await live.follow(flight)
        await live.stop(flight.id)
        XCTAssertFalse(LiveCard.needsPlan(flight, live: live, plan: .none))
        let isDone = await live.forgetMe()
        XCTAssertTrue(isDone)
        XCTAssertTrue(LiveCard.needsPlan(flight, live: live, plan: .none), "the service no longer knows that it was followed")
    }

    /// The service forgets a flight two days after it lands, and so does the app.
    /// Each time counts among the look-ups of a subscription, which are for a month.
    func testAFlightTheServiceDoesNotKnowIsAskedAboutOnceADay() async throws {
        server.hasPaid = true
        server.refusal = (404, "not_found")
        var flight = try flight(hoursAhead: 80)
        func questions() -> Int { server.asked.filter { $0.path == "/v1/follows" && $0.method == "POST" || $0.path.hasPrefix("/flights/number") }.count }
        for hour in 0..<47 {
            // iOS has ended the app each time.
            let live = live()
            await live.use(proof("1"), isActive: true)
            await live.refresh(flights: [flight])
            _ = try? await LiveSearchProvider(live: live).refresh(flight: flight)
            XCTAssertEqual(questions(), hour < 24 ? 1 : 2, "hour \(hour)")
            clock += 3600
        }
        // Someone who corrects the flight or taps the button isn't kept waiting.
        let live = live()
        await live.use(proof("1"), isActive: true)
        _ = try? await live.follow(flight)
        XCTAssertEqual(questions(), 3)
        flight.flightNumber = "118"
        await live.refresh(flights: [flight])
        XCTAssertEqual(questions(), 4)
        // And nothing of it is kept for longer than the flight.
        clock = flight.scheduledArrival + 6 * 86_400
        await self.live().refresh(flights: [])
        XCTAssertEqual((defaults.dictionary(forKey: "liveUnknown") ?? [:]).count, 0)
    }

    func testAStoppedFlightIsForgottenWhenItIsOver() async throws {
        let first = live()
        let flight = try flight()
        try await first.follow(flight)
        await first.stop(flight.id)
        func noted() -> Int { defaults.data(forKey: "liveStopped").flatMap { try? JSONDecoder().decode([UUID: LiveFollow].self, from: $0) }?.count ?? 0 }
        XCTAssertEqual(noted(), 1)
        XCTAssertEqual(defaults.stringArray(forKey: "liveCounted")?.count, 1)
        clock = flight.scheduledArrival + 86_400
        await live().refresh(flights: [])
        XCTAssertEqual(noted(), 1)
        clock = flight.scheduledArrival + 6 * 86_400
        await live().refresh(flights: [])
        XCTAssertEqual(noted(), 0)
        XCTAssertEqual(defaults.stringArray(forKey: "liveCounted"), [])
    }

    /// Between two and three and a half days ahead the service has found the
    /// flight, but nothing has begun. The free flight comes back, and can be used
    /// for another one. Further ahead it is the same.
    func testAStoppedFlightThatNeverBeganGivesItsPlaceBack() async throws {
        for (hours, state) in [(70.0, "live"), (300, "waiting")] {
            defaults.removePersistentDomain(forName: suite)
            server = FakeServer()
            server.freeLeft = 1
            server.begins = false
            server.state = state
            server.isLive = false
            let flight = try flight(hoursAhead: hours)
            server.flight = flight
            let live = live()
            try await live.follow(flight)
            XCTAssertEqual(live.freeLeft, 0)
            server.isDown = true
            await live.stop(flight.id)
            XCTAssertFalse(LiveCard.needsPlan(flight, live: live, plan: .none), "the service hasn't heard of the stop, so it still follows it")
            server.isDown = false
            await live.refresh(flights: [flight])
            XCTAssertEqual(live.freeLeft, 1, state)
            XCTAssertFalse(live.isCounted(flight), state)
            XCTAssertTrue(LiveCard.price(of: flight, live: live, plan: .none).contains("last free"), state)
            XCTAssertFalse(LiveCard.price(of: flight, live: live, plan: .active(until: .now, renews: true)).contains("doesn't use another"), state)
            server.freeLeft = 0
            await live.checkService()
            XCTAssertTrue(LiveCard.needsPlan(flight, live: live, plan: .none), state)
        }
    }

    /// A backup brings what the app remembers to another iPhone, or to the same
    /// one after it was erased. The service knows neither of them by it.
    func testABackupPromisesNothingAboutStoppedFlights() async throws {
        let old = live()
        let flight = try flight()
        server.freeLeft = 1
        server.knowsLegs = true
        try await old.follow(flight)
        await old.stop(flight.id)
        XCTAssertTrue(old.isCounted(flight))
        SharedKeychain.set(nil as String?, for: .livePass)   // never in a backup
        server.counts = []
        let new = live()
        XCTAssertFalse(new.isCounted(flight))
        XCTAssertTrue(LiveCard.needsPlan(flight, live: new, plan: .none))
        // Nor once it has a pass of its own.
        server.knowsLegs = false
        do { try await new.follow(flight); XCTFail("followed") } catch { XCTAssertEqual(error as? LiveError, .trialUsed) }
        XCTAssertTrue(new.isKnown)
        XCTAssertFalse(new.isCounted(flight))
        XCTAssertFalse(live().isCounted(flight))
    }

    /// The one that was to leave today now has tomorrow's date, like tomorrow's.
    func testTomorrowsFlightIsNotTakenForTodaysThatMovedPastMidnight() async throws {
        let live = live()
        let (_, store) = app(live)
        server.knowsLegs = true
        let today = try flight()
        var tomorrow = today
        tomorrow.id = UUID()
        tomorrow.scheduledDeparture += 86_400; tomorrow.scheduledArrival += 86_400
        server.flight = today
        store.add(today)
        try await live.follow(today)
        server.flight.scheduledDeparture += 86_400 - 3600; server.flight.scheduledArrival += 86_400 - 3600
        clock += 3600
        await store.refresh(store.flights[0])
        XCTAssertNotNil(live.follows[today.id]?.movedTo)

        func askedFor() -> String? { server.asked.last { $0.path == "/v1/follows" }?.body["day"] as? String }
        XCTAssertFalse(live.isCounted(tomorrow), "today's is followed")
        await live.stop(today.id)
        XCTAssertFalse(live.isCounted(tomorrow), "today's is stopped")
        XCTAssertTrue(live.isCounted(store.flights[0]))
        let late = server.flight
        server.flight = tomorrow
        try await live.follow(tomorrow)
        XCTAssertEqual(askedFor(), day(of: tomorrow))
        server.flight = late
        try await live.follow(store.flights[0])
        XCTAssertEqual(askedFor(), day(of: today), "still known by its first day")
        XCTAssertEqual(server.follows.count, 2)
        XCTAssertNotEqual(live.follows[today.id]?.id, live.follows[tomorrow.id]?.id)
    }

    private func day(of flight: Flight) -> String {
        let day = flight.originCalendar.dateComponents([.year, .month, .day], from: flight.scheduledDeparture)
        return String(format: "%04d-%02d-%02d", day.year!, day.month!, day.day!)
    }

    /// The service goes on calling it by the day it was followed for.
    func testAFlightThatMovedPastMidnightIsAskedForByItsOldDay() async throws {
        let live = live()
        let (_, store) = app(live)
        server.knowsLegs = true
        server.freeLeft = 1
        let flight = try flight()
        server.flight = flight
        store.add(flight)
        try await live.follow(flight)
        let day = server.asked.last { $0.path == "/v1/follows" }?.body["day"] as? String
        server.flight.scheduledDeparture += 86_400; server.flight.scheduledArrival += 86_400
        clock += 3600
        await store.refresh(store.flights[0])
        XCTAssertEqual(store.flights[0].scheduledDeparture, server.flight.scheduledDeparture)
        XCTAssertTrue(live.isFollowing(flight))
        await live.stop(flight.id)
        XCTAssertFalse(LiveCard.needsPlan(store.flights[0], live: live, plan: .none))
        try await live.follow(store.flights[0])
        XCTAssertEqual(server.asked.last { $0.path == "/v1/follows" }?.body["day"] as? String, day)
        await live.refresh(flights: store.flights)
        XCTAssertTrue(live.isFollowing(flight))
        clock += 3600
        await store.refresh(store.flights[0])
        XCTAssertTrue(live.hasFreshNews(of: flight.id))
    }

    // MARK: B. Stopped without a connection, and followed again

    func testAFollowTakenUpAgainIsNotEndedByTheOldStop() async throws {
        server.knowsLegs = true
        let live = live()
        let (_, store) = app(live)
        let flight = try flight()
        store.add(flight)
        try await live.follow(flight)
        server.isDown = true
        await live.stop(flight.id)
        XCTAssertFalse(live.isFollowing(flight))
        server.isDown = false
        try await live.follow(flight)
        await live.refresh(flights: store.flights)
        XCTAssertTrue(live.isFollowing(flight))
        XCTAssertEqual(server.follows.count, 1)
        XCTAssertEqual(live.freeLeft, 1)
        let next = self.live()
        await next.refresh(flights: store.flights)
        XCTAssertEqual(server.follows.count, 1, "nor after the next start")
    }

    func testAFlightAddedAgainKeepsItsFollow() async throws {
        server.knowsLegs = true
        let live = live()
        let (_, store) = app(live)
        let first = try flight()
        store.add(first)
        try await live.follow(first)
        // Deleted without a connection, added again and followed again.
        server.isDown = true
        store.remove(first)
        await store.forgetRemoved()
        server.isDown = false
        let second = try flight()
        store.add(second)
        try await live.follow(second)
        await store.syncLive()
        XCTAssertEqual(server.follows.map(\.flight), [second.id.uuidString])
        XCTAssertEqual(Array(live.follows.keys), [second.id])

        // And while the deleted one can still be taken back.
        store.remove(second)
        let third = try flight()
        store.add(third)
        try await live.follow(third)
        await store.forgetRemoved()
        XCTAssertEqual(server.follows.map(\.flight), [third.id.uuidString])
        XCTAssertEqual(Array(live.follows.keys), [third.id])
    }

    /// The stop is on its way when the same flight is followed again.
    func testAStopOnItsWayDoesNotEndTheNewFollow() async throws {
        server.knowsLegs = true
        let live = live()
        let (_, store) = app(live)
        let flight = try flight()
        store.add(flight)
        try await live.follow(flight)
        server.stopTakes = .milliseconds(80)
        async let stopped: Void = live.stop(flight.id)
        try await Task.sleep(for: .milliseconds(20))
        try await live.follow(flight)
        await stopped
        await live.refresh(flights: store.flights)
        XCTAssertTrue(live.isFollowing(flight))
        XCTAssertEqual(server.follows.count, 1)
        XCTAssertEqual(live.freeLeft, 1)
    }

    // MARK: C. Leaving the app right after deleting a flight

    func testLeavingTheAppKeepsUndo() async throws {
        server.knowsLegs = true
        let live = live()
        let (_, store) = app(live)
        var flight = try flight()
        flight.seat = "14A"; flight.note = "Window"; flight.departureTerminal = "5"
        store.add(flight)
        try await live.follow(flight)
        store.remove(flight)
        await store.letGoOfRemoved()
        XCTAssertTrue(server.follows.isEmpty, "no alerts for it while the app is closed")

        let removed = try XCTUnwrap(store.lastRemoved, "it can't be taken back")
        XCTAssertFalse(removed.isLiveData)
        store.restore(removed)
        XCTAssertEqual([store.flights.first?.seat, store.flights.first?.note, store.flights.first?.departureTerminal], ["14A", "Window", "5"])
        for _ in 0..<50 where !live.isFollowing(flight) { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(live.isFollowing(flight), "as it was before")
        XCTAssertEqual(live.freeLeft, 1)
        XCTAssertTrue(store.flights.first?.isLiveData == true)
    }

    func testUndoWithoutAConnectionFollowsItLater() async throws {
        server.knowsLegs = true
        let live = live()
        let (_, store) = app(live)
        let flight = try flight()
        store.add(flight)
        try await live.follow(flight)
        store.remove(flight)
        server.isDown = true
        await store.letGoOfRemoved()
        store.restore(try XCTUnwrap(store.lastRemoved))
        await store.syncLive()
        XCTAssertFalse(live.isFollowing(flight))
        server.isDown = false
        await store.syncLive()
        XCTAssertTrue(live.isFollowing(flight))
        XCTAssertEqual(server.follows.count, 1)
        // Stopping it is still up to the person.
        await live.stop(flight.id)
        await store.syncLive()
        XCTAssertFalse(live.isFollowing(flight))
    }

    // MARK: E. A new iPhone, and the App Store takes its time

    func testFollowingWaitsToHearAboutASubscription() async throws {
        server.knowsPurchases = true
        let live = live()
        let (_, store) = app(live)
        let flight = try flight()
        store.add(flight)
        live.purchasesAreKnown = { [weak live, unowned self] in
            try? await Task.sleep(for: .milliseconds(100))
            await live?.use(self.proof("1"), isActive: true)
        }
        try await live.follow(flight)
        XCTAssertEqual(live.follows[flight.id]?.kind, .paid)
        XCTAssertEqual(server.freeLeft, 2)

        // Known by now, so nobody waits again.
        live.purchasesAreKnown = { XCTFail("asked again") }
        try await live.follow(try self.flight(hoursAhead: 40))
    }

    func testTheAppStoreIsNotWaitedForLong() async throws {
        let plans = LivePlanStore(isOffered: true)
        plans.look = { try? await Task.sleep(for: .seconds(60)) }
        let begun = ContinuousClock.now
        await plans.settled(within: .milliseconds(300))
        XCTAssertLessThan(ContinuousClock.now - begun, .seconds(3))
        XCTAssertFalse(plans.isSettled)
        // It said that there is nothing: that is an answer too.
        plans.look = {}
        await plans.refresh()
        XCTAssertTrue(plans.isSettled)
        await plans.settled(within: .seconds(60))
    }

    /// Cloudflare turns everyone away when its free requests for the day are
    /// used, and a hotel's Wi-Fi does until someone signs in. Neither is a word
    /// from the service about this person.
    func testAnAnswerFromSomethingInBetweenIsNoAnswer() {
        for status in [401, 402, 403, 404, 429, 503, 511] {
            XCTAssertEqual(LiveError(status: status, code: nil), .unavailable, "\(status)")
        }
        XCTAssertEqual(LiveError(status: 429, code: "day_limit"), .limit)
        XCTAssertEqual(LiveError(status: 401, code: "no_pass"), .noPass)
        XCTAssertEqual(LiveError(status: 402, code: "trial_used"), .trialUsed)
    }
}
