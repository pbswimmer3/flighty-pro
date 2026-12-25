import SwiftUI

/// One form for every way a flight's details need a human: typing one in,
/// checking what an import or the timetable came up with, or correcting a
/// flight already in the list.
///
/// Times are entered as the clock at each airport, the way a ticket prints
/// them, and the arrival date is worked out rather than asked for. See
/// `FlightDraft`.
struct FlightFormView: View {
    enum Purpose {
        case add
        case edit(Flight)
    }

    @EnvironmentObject private var store: FlightStore
    @Environment(\.dismiss) private var dismiss

    @State private var draft: FlightDraft
    @State private var hasDeparture: Bool
    @State private var hasArrival: Bool
    /// The number of a flight that turned out to be in the list already.
    @State private var alreadyAdded: String?
    @FocusState private var isTyping: Bool

    private let purpose: Purpose
    /// What the form opened with. The page underneath goes on changing.
    @State private var offered: FlightDraft
    /// Said at the top when the values came from somewhere worth doubting.
    private let hint: String?
    /// Someone else keeps the route and times, and maybe the gate. Stays that way
    /// while the form is open, even if live updates end meanwhile: it opened
    /// without those fields, so it can't save them.
    @State private var keeper: SettingsStore.Keeper?
    /// The service's terminal at the time the gate was typed.
    @State private var gateIn: String?
    /// Handed the finished draft instead of adding it, for the import review.
    private let onSave: ((FlightDraft) -> Void)?
    private let onAdded: () -> Void

    init(draft: FlightDraft, hint: String? = nil, onSave: ((FlightDraft) -> Void)? = nil, onAdded: @escaping () -> Void = {}) {
        var draft = draft
        if draft.day == nil { draft.day = FlightDraft.phoneCalendar.dateComponents([.year, .month, .day], from: .now) }
        _draft = State(initialValue: draft)
        _offered = State(initialValue: draft)
        _hasDeparture = State(initialValue: draft.departure != nil)
        _hasArrival = State(initialValue: draft.arrival != nil)
        purpose = .add
        _keeper = State(initialValue: nil)
        self.hint = hint
        self.onSave = onSave
        self.onAdded = onAdded
    }

    /// - Parameter keeper: whoever would replace a changed route or time with
    ///   the next answer. Those are then left out.
    init(editing flight: Flight, keeper: SettingsStore.Keeper? = nil) {
        _keeper = State(initialValue: keeper)
        var draft = FlightDraft(editing: flight)
        // The service's own aren't this form's to hand back: it may have taken
        // them back by the time this is saved.
        if keeper != nil, flight.isHeard(\.departureTerminal, \.departureTerminal) { draft.terminal = "" }
        if keeper != nil, flight.isHeard(\.departureGate, \.departureGate) { draft.gate = "" }
        _offered = State(initialValue: draft)
        _draft = State(initialValue: draft)
        _hasDeparture = State(initialValue: true)
        _hasArrival = State(initialValue: true)
        purpose = .edit(flight)
        hint = nil
        onSave = nil
        onAdded = {}
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let hint {
                        Section {
                            Label(hint, systemImage: "info.circle")
                                .scaledFont(14)
                                .foregroundStyle(Theme.textPrimary)
                        }
                    }
                    if let keeper {
                        keeperSection(keeper)
                    } else {
                        flightSection
                        timesSection
                    }
                    groundSection
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .scrollDismissesKeyboard(.interactively)
            .alert("\(alreadyAdded ?? "This flight") is already in your list", isPresented: Binding(
                get: { alreadyAdded != nil }, set: { if !$0 { alreadyAdded = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("To change its times, open it and choose Edit Flight.")
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(saveLabel, action: save)
                        .fontWeight(.semibold)
                        .disabled(!isReady)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isTyping = false }
                }
            }
        }
    }

    private var title: String {
        if case .edit(let flight) = purpose { return "Edit \(flight.displayNumber)" }
        return onSave == nil ? "Add Flight" : "Check Flight"
    }

    private var saveLabel: String {
        if case .edit = purpose { return "Save" }
        return onSave == nil ? "Add" : "Done"
    }

    // MARK: - Sections

    private var flightSection: some View {
        Section {
            HStack {
                TextField("DL", text: $draft.airlineCode)
                    .textInputAutocapitalization(.characters)
                    .frame(minWidth: 60)
                    .accessibilityLabel("Airline code")
                    .onChange(of: draft.airlineCode) { _, new in
                        draft.airlineCode = String(new.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(2))
                    }
                Divider()
                TextField("482", text: $draft.flightNumber)
                    .keyboardType(.numberPad)
                    .accessibilityLabel("Flight number")
                    .onChange(of: draft.flightNumber) { _, new in
                        draft.flightNumber = String(new.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(5))
                    }
            }
            .scaledFont(17, weight: .semibold)
            .autocorrectionDisabled()
            .focused($isTyping)
            airportField("From", text: $draft.originIATA)
            airportField("To", text: $draft.destinationIATA)
        } header: {
            Text("Flight").foregroundStyle(Theme.textSecondary)
        } footer: {
            Text(flightFooter).foregroundStyle(Theme.textSecondary)
        }
    }

    private var timesSection: some View {
        Section {
            DatePicker("Date", selection: day, displayedComponents: .date)
            timeRow("Departs", place: draft.originIATA, clock: $draft.departure, isSet: $hasDeparture, suggested: .init(hour: 9, minute: 0))
            timeRow("Arrives", place: draft.destinationIATA, clock: $draft.arrival, isSet: $hasArrival, suggested: .init(hour: 12, minute: 0))
        } header: {
            Text("Times").foregroundStyle(Theme.textSecondary)
        } footer: {
            Text(timesFooter).foregroundStyle(Theme.textSecondary)
        }
    }

    private var groundSection: some View {
        Section {
            if let terminal = heard(\.departureTerminal, \.departureTerminal) { LabeledContent("Terminal", value: terminal) }
            else { field("Terminal", text: $draft.terminal) }
            if let gate = heard(\.departureGate, \.departureGate) { LabeledContent("Gate", value: gate) }
            else { field("Gate", text: $draft.gate).onChange(of: draft.gate) { gateIn = heard(\.departureTerminal, \.departureTerminal) } }
            field("Seat", text: $draft.seat)
        } header: {
            Text(keeper == nil ? "Optional" : "Terminal, gate and seat").foregroundStyle(Theme.textSecondary)
        } footer: {
            if keeper != nil { Text(groundFooter).foregroundStyle(Theme.textSecondary) }
        }
    }

    /// Why the rest of the form isn't here, and how to get it.
    private func keeperSection(_ keeper: SettingsStore.Keeper) -> some View {
        Section {
            Label(Self.explain(keeper, number: draft.airlineCode + " " + draft.flightNumber), systemImage: "info.circle")
                .scaledFont(14)
                .foregroundStyle(Theme.textPrimary)
        }
    }

    static func explain(_ keeper: SettingsStore.Keeper, number: String) -> String {
        switch keeper {
        case .live: "The route and times of \(number) come from live updates. To change them yourself, tap Stop Live Updates on the flight's page first."
        case .ownKey: "The route and times of \(number) come from AeroDataBox. To change them yourself, turn off \u{201c}Use my AeroDataBox key\u{201d} in Settings first."
        }
    }

    /// What the service says right now, which isn't the person's to change.
    private func heard(_ detail: KeyPath<Flight, String?>, _ place: KeyPath<GroundDetails, String?>) -> String? {
        guard keeper != nil, case .edit(let flight) = purpose, flight.isHeard(detail, place) else { return nil }
        return flight[keyPath: detail]
    }

    private var groundFooter: String {
        switch (heard(\.departureTerminal, \.departureTerminal) != nil, heard(\.departureGate, \.departureGate) != nil) {
        case (true, true): "The terminal and gate come from there too, and change by themselves."
        case (true, false): "The terminal comes from there too. Your gate stays until there is word of another one."
        case (false, true): "The gate comes from there too. Your terminal stays until there is word of another one."
        case (false, false): "Your terminal and gate stay until there is word of others."
        }
    }

    private func field(_ label: String, text: Binding<String>) -> some View {
        LabeledContent(label) {
            TextField("Add", text: text)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($isTyping)
                .accessibilityLabel(label)
        }
    }

    private func airportField(_ label: String, text: Binding<String>) -> some View {
        LabeledContent {
            TextField("JFK", text: text)
                .scaledFont(20, weight: .semibold)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .frame(minWidth: 80)
                .focused($isTyping)
                .accessibilityLabel("\(label) airport code")
                .onChange(of: text.wrappedValue) { _, new in
                    text.wrappedValue = String(new.uppercased().filter(\.isLetter).prefix(3))
                }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                if let airport = AirportDatabase.shared.airport(iata: text.wrappedValue) {
                    Text(airport.city).scaledFont(13).foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }

    /// A time nobody has given yet shows as a button, not as a clock: a
    /// pre-filled "9:00 AM" is the value most likely to be left in by accident.
    @ViewBuilder
    private func timeRow(_ label: String, place: String, clock: Binding<FlightDraft.Clock?>,
                         isSet: Binding<Bool>, suggested: FlightDraft.Clock) -> some View {
        let title = place.count == 3 ? "\(label) (\(place) time)" : "\(label) (local time)"
        if isSet.wrappedValue {
            DatePicker(title, selection: Binding(
                get: { Self.date(from: clock.wrappedValue ?? suggested) },
                set: { clock.wrappedValue = Self.clock(from: $0) }), displayedComponents: .hourAndMinute)
        } else {
            LabeledContent(title) {
                Button("Set time") {
                    clock.wrappedValue = suggested
                    isSet.wrappedValue = true
                }
                .accessibilityLabel("Set \(label.lowercased()) time")
            }
        }
    }

    // MARK: - Words

    private var flightFooter: String {
        let unknown = [draft.originIATA, draft.destinationIATA]
            .filter { $0.count == 3 && AirportDatabase.shared.airport(iata: $0) == nil }
        guard unknown.isEmpty else {
            return "\(unknown.joined(separator: " and ")) isn't an airport Flight Dash knows. Its times will use your phone's time zone and the flight won't count toward distance."
        }
        if !draft.originIATA.isEmpty, draft.originIATA == draft.destinationIATA { return "From and To are the same airport." }
        return AirlineDirectory.airline(iata: draft.airlineCode)?.name ?? "The two-letter airline code, then the number on your ticket."
    }

    private var timesFooter: String {
        guard draft.isComplete, let departure = draft.departureDate, let arrival = draft.arrivalDate else {
            return "Use the times on your ticket. Each is the local time at that airport."
        }
        let length = Fmt.duration(arrival.timeIntervalSince(departure))
        let landsLater = FlightDraft.calendar(at: draft.destinationIATA).dateComponents([.year, .month, .day], from: arrival) != draft.day
        return "\(length) gate to gate\(landsLater ? ", landing on a different date." : ".") If that looks wrong, check the times against your ticket."
    }

    // MARK: - Values

    private var isReady: Bool { keeper != nil || draft.isComplete && draft.arrivalDate != nil }

    /// Pickers work in the phone's own time zone. Only the parts matter: the
    /// draft puts them back together at the airport.
    private var day: Binding<Date> {
        Binding(get: { draft.day.flatMap(FlightDraft.phoneCalendar.date(from:)) ?? .now },
                set: { draft.day = FlightDraft.phoneCalendar.dateComponents([.year, .month, .day], from: $0) })
    }

    private static func date(from clock: FlightDraft.Clock) -> Date {
        // A fixed summer day, so a clock change today can't make 2:30 AM vanish.
        FlightDraft.phoneCalendar.date(from: DateComponents(year: 2001, month: 7, day: 1, hour: clock.hour, minute: clock.minute)) ?? .now
    }

    private static func clock(from date: Date) -> FlightDraft.Clock {
        let parts = FlightDraft.phoneCalendar.dateComponents([.hour, .minute], from: date)
        return .init(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }

    private func save() {
        let draft = draft.corrected(from: offered)
        if let onSave {
            onSave(draft)
        } else if case .edit(let original) = purpose {
            // The flight may have moved on while the form was open.
            let current = store.flights.first { $0.id == original.id } ?? original
            guard keeper == nil else {
                store.update(draft.groundDetails(changedFrom: offered, on: current, gateIn: gateIn))
                return dismiss()
            }
            guard let updated = draft.applied(to: current) else { return }
            store.update(updated)
        } else {
            guard let flight = draft.flight() else { return }
            guard store.add([flight]) > 0 else {
                alreadyAdded = flight.displayNumber
                return
            }
            onAdded()
        }
        dismiss()
    }
}
