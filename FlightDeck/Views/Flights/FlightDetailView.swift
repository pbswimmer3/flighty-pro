import SwiftUI

/// Full flight page: live map header that opens into tracking, status banner,
/// arrival forecast, delay-intel signals, event timeline, departure/arrival
/// cards, aircraft, inbound plane, weather.
struct FlightDetailView: View {
    @EnvironmentObject private var store: FlightStore
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var history: DelayHistoryStore
    @EnvironmentObject private var live: LiveStore
    @Environment(\.dynamicTypeSize) private var typeSize
    let flightID: UUID

    @State private var signals: [IntelSignal] = []
    @State private var originMetar: Metar?
    @State private var destinationMetar: Metar?
    @State private var originEvents: [AirportEvent] = []
    @State private var destinationEvents: [AirportEvent] = []
    @State private var forecast: ArrivalForecast?
    @State private var isBuildingForecast = false
    @State private var seatDraft = ""
    @FocusState private var seatIsFocused: Bool
    @State private var refreshNote: String?
    @State private var backups: [UsualFlight] = []
    @State private var confirmRemove = false
    @State private var isEditing = false
    /// Owned here so the map header, the tracking screen and the traffic view
    /// all read the same live track — and so the poll is cancelled when this
    /// page is popped, not when it's merely covered by a pushed view.
    @StateObject private var tracker = AircraftTracker()

    private var flight: Flight? {
        store.flights.first { $0.id == flightID }
    }

    var body: some View {
        Group {
            if let flight {
                content(flight)
            } else {
                ContentUnavailableView("Flight removed",
                                       systemImage: "airplane.circle",
                                       description: Text("It was deleted from your list."))
            }
        }
        .background(Theme.background)
    }

    private func content(_ flight: Flight) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                mapHeader(flight)
                FlightStageBar(flight: flight)
                if let refreshNote {
                    Text(refreshNote)
                        .scaledFont(13, weight: .medium)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                sourceNotice(flight)
                LiveCard(flight: flight)
                projectionNotice(flight)
                LiveActivityButton(flight: flight)
                forecastCard(flight)
                BackupFlightsCard(flight: flight, options: backups, now: store.clock)
                intelCard
                timelineCard(flight)
                endpointCard(flight, isDeparture: true)
                endpointCard(flight, isDeparture: false)
                inboundCard(flight)
                aircraftCard(flight)
                weatherCards(flight)
            }
            .padding(.horizontal)
            .padding(.bottom, 30)
        }
        .navigationTitle("\(flight.displayNumber)")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await refresh(flight) }
        // A database read, so once per route and time, not on every redraw.
        .task(id: [flight.originIATA, flight.destinationIATA, flight.scheduledDeparture.description]) {
            backups = BackupFlightsCard.backups(for: flight, in: OnTimeHistory.shared.flights(
                from: flight.originIATA, to: flight.destinationIATA))
        }
        .task(id: refreshNote) {
            guard refreshNote != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { refreshNote = nil }
        }
        // This page already follows the aircraft every few seconds, so let what
        // it sees move the times too.
        .onAppear {
            tracker.isThisFlight = { [store, flightID] report in
                store.flights.first { $0.id == flightID }.map { LiveStatusEstimator.isAircraft(of: $0, report) } ?? true
            }
        }
        .onChange(of: tracker.lastUpdate) {
            if let report = tracker.track?.report { store.ingest(report, for: flightID) }
        }
        .sheet(isPresented: $isEditing) {
            FlightFormView(editing: flight, keeper: settings.keeper(of: flight))
        }
        .closesForLinks($isEditing)
        .task(id: flight.lastUpdated) {
            await loadIntel(flight)
            await backfillHistory(flight)
            rebuildForecast(flight)
        }
        // Every live estimate updates the flight, so the seat is copied in only
        // when the seat itself changed, never over what is being typed.
        .onChange(of: flight.seat, initial: true) { _, seat in
            if !seatIsFocused { seatDraft = seat ?? "" }
        }
        .onDisappear { commitSeat(flight) }
        // Removing used to be a long-press on the card only — undiscoverable,
        // and the flight page itself had no actions at all.
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        Task { await refresh(flight) }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    if !flight.isSample {
                        Button { isEditing = true } label: {
                            Label("Edit Flight", systemImage: "pencil")
                        }
                    }
                    Button(role: .destructive) {
                        confirmRemove = true
                    } label: {
                        Label("Remove Flight", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .accessibilityLabel("Flight actions")
                }
            }
        }
        .confirmationDialog("Remove \(flight.displayNumber)?",
                            isPresented: $confirmRemove,
                            titleVisibility: .visible) {
            Button("Remove Flight", role: .destructive) { store.remove(flight) }
        } message: {
            Text("It leaves your Logbook too, because every total there is counted from your flights.")
        }
    }

    private func refresh(_ flight: Flight) async {
        // At once, or a dead connection would keep this waiting for each in turn.
        async let intel: Void = loadIntel(flight)
        let found = await store.refresh(flight)
        await intel
        refreshNote = switch found {
        case .updated: "Updated just now."
        case .nothingNew where flight.hasFlown(): "This flight is over."
        case .nothingNew: "Nothing new yet. The aircraft's signal usually shows up around departure."
        case .unreachable: "Couldn't refresh right now. Check your connection, or try again in a minute."
        }
        if let refreshNote { AccessibilityNotification.Announcement(refreshNote).post() }
    }

    // MARK: - Map header → tracking

    /// The map is the entry point to tracking. Tapping the flight gets you to
    /// your aircraft on its route; you never have to go via an airport page.
    private func mapHeader(_ flight: Flight) -> some View {
        NavigationLink {
            FlightTrackingMapView(flight: flight, tracker: tracker)
        } label: {
            ZStack(alignment: .bottomTrailing) {
                FlightMapView(flight: flight, tracker: tracker)
                    .frame(height: 260)
                    .allowsHitTesting(false)   // the whole header is one tap target

                HStack(spacing: 6) {
                    Image(systemName: "dot.radiowaves.up.forward")
                        .scaledFont(11, weight: .bold, design: .default)
                    Text(trackingPrompt(flight))
                        .scaledFont(12, weight: .heavy)
                    Image(systemName: "chevron.right")
                        .scaledFont(11, weight: .bold, design: .default)
                }
                // Accent on near-black, like the map's "Estimated position"
                // badge: white on solid accent was ~3.3:1.
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.black.opacity(0.72), in: Capsule())
                .padding(12)
                // In large type it would reach Apple's legal link, bottom left.
                .padding(.bottom, typeSize.isAccessibilitySize ? 20 : 0)
                .environment(\.colorScheme, .dark)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusCard, style: .continuous))
            // The map underneath can swallow a tap, although it is told not to take any.
            .overlay { Color.clear.contentShape(Rectangle()) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(trackingPrompt(flight))
        .accessibilityHint("Opens the live map")
    }

    /// Names the airport the tracking map will actually open on — the same
    /// `parkedAirport` the map itself uses — so the button can't promise SNA
    /// and deliver SFO.
    private func trackingPrompt(_ flight: Flight) -> String {
        if tracker.track != nil { return "Track live · traffic around you" }
        if flight.effectivePhase.isAirborne { return "Track this flight" }
        guard let parked = FlightTrackingMapView.parkedAirport(for: flight) else { return "Open live map" }
        return "See traffic at \(parked.iata)"
    }

    // MARK: Where these times came from

    /// Says plainly what is known when no service has confirmed the flight:
    /// whose times these are, and what the app can and can't find out.
    @ViewBuilder
    private func sourceNotice(_ flight: Flight) -> some View {
        if flight.isSample {
            notice(icon: "wand.and.stars", color: Theme.sample, title: "Sample flight",
                   text: "Everything on this page is made up except the weather, the airport status and the other aircraft on the map.")
        } else if flight.timesAreGuessed == true, flight.actualDeparture == nil || flight.actualArrival == nil {
            VStack(alignment: .leading, spacing: 10) {
                notice(icon: "questionmark.circle", color: Theme.orange, title: "Times are a guess",
                       text: "The file you imported left out a time. Noon or a typical flight time stands in for what was missing.")
                Button("Add the real times") { isEditing = true }
                    .scaledFont(14, weight: .semibold)
                    .buttonStyle(TextButtonStyle())
            }
            .cardStyle()
        } else if !flight.isLiveData, !flight.hasFlown(), !live.isFollowing(flight) {
            VStack(alignment: .leading, spacing: 10) {
                notice(icon: flight.hasUsualTimes ? "calendar" : "ticket", color: Theme.accent,
                       title: flight.hasUsualTimes ? "Usual times, not confirmed"
                           : flight.source == .liveLookup ? "Times from the schedule" : "Times from your ticket",
                       text: (flight.hasUsualTimes
                              ? "These are the times \(flight.displayNumber) usually keeps. Check them against your ticket. "
                              : "")
                           + "On the day, Flight Dash follows the aircraft's own signal for takeoff, position and landing. "
                           + "It can't see gate changes or cancellations, so keep an eye on the airline for those.")
                Button("Edit times or gate") { isEditing = true }
                    .scaledFont(14, weight: .semibold)
                    .buttonStyle(TextButtonStyle())
            }
            .cardStyle()
        }
    }

    private func notice(icon: String, color: Color, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .scaledFont(15, weight: .bold, design: .default)
                .foregroundStyle(color)
                .frame(minWidth: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).scaledFont(14, weight: .bold)
                Text(text)
                    .scaledFont(13, weight: .regular)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Projected schedule

    /// Times copied from another week must never pass for a confirmed schedule.
    @ViewBuilder
    private func projectionNotice(_ flight: Flight) -> some View {
        if let reference = flight.projectedFrom {
            let zone = flight.originAirport?.timeZone
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "calendar.badge.clock")
                    .scaledFont(15, weight: .bold, design: .default)
                    .foregroundStyle(Theme.orange)
                    .frame(minWidth: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Projected schedule")
                        .scaledFont(14, weight: .bold)
                    Text("The live feed doesn't reach this date yet, so these are \(flight.displayNumber)'s times from \(Fmt.dayAndDate(reference, tz: zone)). \(whenConfirmed(flight, tz: zone))")
                        .scaledFont(12, weight: .medium)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
        }
    }

    /// Who will replace the times of a projected flight, and when.
    private func whenConfirmed(_ flight: Flight, tz zone: TimeZone?) -> String {
        guard let days = settings.confirmsWithinDays else {
            return settings.live?.canFollow(flight) == true
                ? "Follow it live to get the real schedule as soon as there is one, or check it against your ticket."
                : "Check them against your ticket."
        }
        let day = Fmt.dayAndDate(flight.scheduledDeparture.addingTimeInterval(-Double(days) * 86_400), tz: zone)
        return "The real schedule replaces them the first time the app is open from about \(day), with an alert if the times moved."
    }

    // MARK: Arrival forecast

    @ViewBuilder
    private func forecastCard(_ flight: Flight) -> some View {
        if let forecast {
            ArrivalForecastCard(flight: flight, forecast: forecast)
        } else if isBuildingForecast {
            HStack(spacing: 10) {
                ProgressView()
                Text("Building arrival forecast from the last \(DelayObservation.analysisWindowDays) days…")
                    .scaledFont(13, weight: .medium)
                    .foregroundStyle(Theme.textSecondary)
            }
            .cardStyle()
        }
    }

    // MARK: Intel signals

    @ViewBuilder
    private var intelCard: some View {
        if !signals.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "What could slow it down", systemImage: "exclamationmark.triangle")
                ForEach(signals) { signal in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: signal.icon)
                            .scaledFont(15, weight: .bold, design: .default)
                            .foregroundStyle(signal.color)
                            .frame(minWidth: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(signal.title)
                                .scaledFont(14, weight: .bold)
                            Text(signal.detail)
                                .scaledFont(12, weight: .medium)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
            }
            .cardStyle()
        }
    }

    // MARK: Timeline

    private func timelineCard(_ flight: Flight) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Timeline", systemImage: "list.bullet.rectangle")
                .padding(.bottom, 10)
            ForEach(timelineEntries(flight), id: \.title) { entry in
                timelineRow(entry)
            }
            Text("~ worked out from the schedule — boarding, gate-close and bag times aren't published by the airline.")
                .scaledFont(11, weight: .medium)
                .foregroundStyle(Theme.textTertiary)
                .padding(.top, 8)
                .fixedSize(horizontal: false, vertical: true)
        }
        .cardStyle()
    }

    private struct TimelineEntry {
        var title: String
        var time: String
        var done: Bool
        var highlight: Bool
        var isEstimated: Bool
    }

    /// Built from `Flight.milestones`, which is also what the notification
    /// scheduler reads — so the boarding time on this list is by construction
    /// the same instant that fires the boarding alert.
    private func timelineEntries(_ flight: Flight) -> [TimelineEntry] {
        let now = Date.now
        let next = flight.nextMilestone(at: now)
        return flight.milestones.map { milestone in
            let isAtDestination = milestone.kind == .landing || milestone.kind == .bags
            // A tick says it happened. The clock alone can't.
            let isKnown = isAtDestination ? flight.landingIsKnown : milestone.kind != .departure || flight.departureIsKnown
            return TimelineEntry(
                title: title(for: milestone, flight: flight),
                time: Fmt.time(milestone.date, airportIATA: isAtDestination ? flight.destinationIATA : flight.originIATA) + dayMarker(for: milestone, flight: flight),
                done: isKnown && now >= milestone.date,
                highlight: milestone.kind == next?.kind,
                isEstimated: milestone.isEstimated)
        }
    }

    /// A bare time is a lie on any row that isn't on the departure's local
    /// date. Check-in opens a day earlier, so "11:56 PM" sat above an 11:46 PM
    /// boarding and read as though it happened after it; a red-eye's arrival
    /// has the same problem at the other end.
    private func dayMarker(for milestone: FlightMilestone, flight: Flight) -> String {
        let originCalendar = flight.originCalendar
        var milestoneCalendar = originCalendar
        if milestone.kind == .landing || milestone.kind == .bags {
            milestoneCalendar.timeZone = flight.destinationAirport?.timeZone ?? .current
        }

        // Each side's *civil* date in its own zone, then rebuilt in one shared
        // calendar so the subtraction is plain date arithmetic — which is
        // exactly what "+1d" on a ticket means.
        let fields: Set<Calendar.Component> = [.year, .month, .day]
        guard let departureDay = originCalendar.date(
                from: originCalendar.dateComponents(fields, from: flight.bestDeparture)),
              let milestoneDay = originCalendar.date(
                from: milestoneCalendar.dateComponents(fields, from: milestone.date)),
              let days = originCalendar.dateComponents([.day], from: departureDay, to: milestoneDay).day,
              days != 0
        else { return "" }

        return days > 0 ? " +\(days)d" : " \(days)d"
    }

    private func title(for milestone: FlightMilestone, flight: Flight) -> String {
        switch milestone.kind {
        case .checkIn:
            return "Check-in opens"
        case .boarding:
            return "Boarding\(flight.departureGate.map { " · Gate \($0)" } ?? "")"
        case .gateClose:
            return "Gate closes"
        case .departure:
            return "Departure \(flight.originIATA)"
        case .landing:
            return "Arrival \(flight.destinationIATA)\(flight.arrivalGate.map { " · Gate \($0)" } ?? "")"
        case .bags:
            return "Baggage\(flight.baggageClaim.map { " · Claim \($0)" } ?? "")"
        }
    }

    private func timelineRow(_ entry: TimelineEntry) -> some View {
        HStack(spacing: 12) {
            Image(systemName: entry.done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(entry.done ? Theme.green : entry.highlight ? Theme.accent : Theme.textTertiary)
                .accessibilityHidden(true)
            Text(entry.title)
                .scaledFont(14, weight: entry.highlight ? .heavy : .semibold)
                .foregroundStyle(entry.done || entry.highlight ? Theme.textPrimary : Theme.textSecondary)
            Spacer()
            // A tilde is the whole disclosure: boarding, gate-close and bag
            // times are worked out from the schedule, not published by anyone.
            Text(entry.isEstimated ? "~\(entry.time)" : entry.time)
                .scaledFont(13, weight: .semibold, design: .monospaced)
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.vertical, 7)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spokenText(for: entry))
    }

    /// "~" is read aloud as "tilde", so VoiceOver gets "about" instead.
    private func spokenText(for entry: TimelineEntry) -> String {
        let about = entry.isEstimated ? "about " : ""
        let done = entry.done ? ", done" : ""
        return "\(entry.title), \(about)\(entry.time)\(done)"
    }

    // MARK: Departure / arrival cards

    private func endpointCard(_ flight: Flight, isDeparture: Bool) -> some View {
        let iata = isDeparture ? flight.originIATA : flight.destinationIATA
        let airport = AirportDatabase.shared.airport(iata: iata)
        let scheduled = isDeparture ? flight.scheduledDeparture : flight.scheduledArrival
        let best = isDeparture ? flight.bestDeparture : flight.bestArrival
        let changed = abs(best.timeIntervalSince(scheduled)) > 5 * 60

        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: isDeparture ? "Departure" : "Arrival",
                          systemImage: isDeparture ? "airplane.departure" : "airplane.arrival")
            HStack(alignment: .firstTextBaseline) {
                Text(iata).scaledFont(28, weight: .heavy)
                Text(airport?.name ?? "")
                    .scaledFont(13, weight: .medium)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            HStack(spacing: 0) {
                StatBlock(caption: "Terminal",
                          value: (isDeparture ? flight.departureTerminal : flight.arrivalTerminal) ?? "—")
                StatBlock(caption: "Gate",
                          value: (isDeparture ? flight.departureGate : flight.arrivalGate) ?? "—",
                          color: Theme.accent)
                if !isDeparture {
                    StatBlock(caption: "Baggage", value: flight.baggageClaim ?? "—")
                }
                StatBlock(caption: changed ? "New time" : "Scheduled",
                          value: Fmt.time(best, airportIATA: iata),
                          color: changed ? Theme.orange : Theme.textPrimary)
            }
            if changed {
                InfoRow(label: "Originally scheduled",
                        value: Fmt.time(scheduled, airportIATA: iata),
                        valueColor: Theme.textTertiary)
            }
        }
        .cardStyle()
    }

    // MARK: The aircraft's previous flight

    @ViewBuilder
    private func inboundCard(_ flight: Flight) -> some View {
        if let inbound = flight.inbound {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Your aircraft right now", systemImage: "location.viewfinder")
                HStack(spacing: 12) {
                    Image(systemName: "airplane.arrival")
                        .font(.title3)
                        .foregroundStyle(inbound.isDelayed ? Theme.orange : Theme.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(inbound.flightNumber) from \(inbound.originIATA)")
                            .scaledFont(14, weight: .bold)
                        Text(inboundDetail(inbound, flight: flight))
                            .scaledFont(12, weight: .medium)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    if inbound.isDelayed {
                        StatusPill(text: "+\(inbound.delayMinutes) min", color: Theme.orange)
                    } else {
                        StatusPill(text: "On Time", color: Theme.green)
                    }
                }
            }
            .cardStyle()
        }
    }

    private func inboundDetail(_ inbound: InboundFlight, flight: Flight) -> String {
        let eta = inbound.estimatedArrival ?? inbound.scheduledArrival
        if eta > .now {
            return "Your aircraft arrives at \(flight.originIATA) \(Fmt.relative(eta))"
        }
        return "Your aircraft arrived at \(flight.originIATA) \(Fmt.relative(eta))"
    }

    // MARK: Aircraft

    private func aircraftCard(_ flight: Flight) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Aircraft", systemImage: "airplane.circle")
            if let model = flight.aircraftType {
                InfoRow(label: "Type", value: model)
            }
            if let reg = flight.tailNumber {
                InfoRow(label: "Registration", value: reg)
            }
            if let origin = AirportDatabase.shared.airport(iata: flight.originIATA),
               let dest = AirportDatabase.shared.airport(iata: flight.destinationIATA) {
                InfoRow(label: "Route distance",
                        value: "\(Fmt.grouped(GreatCircle.distanceMiles(from: origin.coordinate, to: dest.coordinate))) mi")
            }

            // Seat is the one detail no provider knows, and the Logbook's
            // "top seat" stat is only as good as what gets typed here.
            HStack {
                Text("Seat")
                    .scaledFont(14, weight: .medium)
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                TextField("Add", text: $seatDraft)
                    .scaledFont(15, weight: .bold)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .frame(minWidth: 90, minHeight: 44)
                    .focused($seatIsFocused)
                    .onSubmit { commitSeat(flight) }
            }
            .padding(.vertical, 2)
        }
        .cardStyle()
    }

    private func commitSeat(_ flight: Flight) {
        let trimmed = seatDraft.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard trimmed != (flight.seat ?? "") else { return }
        store.setSeat(trimmed, for: flight)
    }

    // MARK: Weather

    @ViewBuilder
    private func weatherCards(_ flight: Flight) -> some View {
        if originMetar != nil || destinationMetar != nil {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Weather now", systemImage: "cloud.sun.fill")
                if let metar = originMetar {
                    weatherRow(iata: flight.originIATA, metar: metar)
                }
                if originMetar != nil && destinationMetar != nil {
                    Divider().overlay(Theme.separator)
                }
                if let metar = destinationMetar {
                    weatherRow(iata: flight.destinationIATA, metar: metar)
                }
            }
            .cardStyle()
        }
    }

    private func weatherRow(iata: String, metar: Metar) -> some View {
        HStack(spacing: 12) {
            Text(iata).scaledFont(18, weight: .heavy)
            VStack(alignment: .leading, spacing: 2) {
                Text(metar.conditionsSummary ?? "Wind \(metar.windDescription)")
                    .scaledFont(13, weight: .bold)
                Text("Vis \(metar.visibilityDescription) · Ceiling \(metar.ceilingDescription)")
                    .scaledFont(12, weight: .medium)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            if let t = metar.tempF {
                Text("\(t)°F")
                    .scaledFont(20, weight: .heavy)
                    .monospacedDigit()
            }
            if let cat = metar.fltCat {
                StatusPill(text: cat, color: metar.flightCategoryColor)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Data loading

    private func loadIntel(_ flight: Flight) async {
        let origin = AirportDatabase.shared.airport(iata: flight.originIATA)
        let destination = AirportDatabase.shared.airport(iata: flight.destinationIATA)
        async let signals = FlightIntel.signals(for: flight)
        async let originWeather = FlightIntel.weather(at: origin)
        async let destinationWeather = FlightIntel.weather(at: destination)
        async let originEvents = FlightIntel.events(at: origin)
        async let destinationEvents = FlightIntel.events(at: destination)
        let answers = await (signals, originWeather, destinationWeather, originEvents, destinationEvents)
        // The flight changed while this waited: the page has asked again by now,
        // and these are about the old times.
        guard self.flight?.lastUpdated == flight.lastUpdated else { return }
        (self.signals, originMetar, destinationMetar, self.originEvents, self.destinationEvents) = answers
        rebuildForecast(flight)
    }

    /// Pull recent punctuality for this route into the history store so the
    /// forecast has something to work from. Cheap on repeat visits: the store
    /// remembers when a route was last scanned.
    private func backfillHistory(_ flight: Flight) async {
        guard !flight.hasFlown(), flight.phase != .cancelled, !flight.isSample,
              let service = settings.ownService, record(for: flight) == nil else { return }
        guard history.needsBackfill(originIATA: flight.originIATA,
                                    destinationIATA: flight.destinationIATA) else { return }

        isBuildingForecast = true
        defer { isBuildingForecast = false }

        let backfill = DelayHistoryBackfill(provider: service)
        let observations = await backfill.observations(for: flight)
        guard !Task.isCancelled else { return }

        history.ingest(observations)
        history.markBackfilled(originIATA: flight.originIATA,
                               destinationIATA: flight.destinationIATA)
    }

    private func record(for flight: Flight) -> ArrivalForecaster.Record? {
        OnTimeHistory.shared.profile(airline: flight.airlineCode, number: flight.flightNumber,
                                     from: flight.originIATA, to: flight.destinationIATA,
                                     departureHour: flight.departureHourLocal,
                                     month: flight.originCalendar.component(.month, from: flight.scheduledDeparture))
    }

    private func rebuildForecast(_ flight: Flight) {
        let isToday = flight.isShapedByConditions()
        let context = ForecastContext(
            inboundDelayMinutes: flight.inbound?.delayMinutes ?? 0,
            originEvents: isToday ? originEvents : [],
            destinationEvents: isToday ? destinationEvents : [],
            originIsIFR: isToday && isLowVisibility(originMetar),
            destinationIsIFR: isToday && isLowVisibility(destinationMetar))

        forecast = ArrivalForecaster.forecast(for: flight,
                                              history: history.window(),
                                              record: record(for: flight),
                                              context: context)
    }

    private func isLowVisibility(_ metar: Metar?) -> Bool {
        guard let category = metar?.fltCat?.uppercased() else { return false }
        return category == "IFR" || category == "LIFR"
    }
}
