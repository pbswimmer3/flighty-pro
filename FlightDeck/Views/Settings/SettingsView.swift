import SwiftUI
import UIKit   // openSettingsURLString, for the notifications-denied case

struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var store: FlightStore
    @EnvironmentObject private var history: DelayHistoryStore
    @EnvironmentObject private var notifications: NotificationService
    @State private var confirmClear = false
    @State private var confirmClearHistory = false
    @State private var didSendTest = false
    @State private var showsPlus = false
    @State private var showsLive = false
    @EnvironmentObject private var plus: PlusStore
    @EnvironmentObject private var live: LiveStore

    private let privacyPolicyURL = URL(string: "https://pbswimmer3.github.io/flight-dash/privacy/")! // hosted from github.com/pbswimmer3/flight-dash (GitHub Pages)

    private let supportURL = URL(string: "https://pbswimmer3.github.io/flight-dash/")!

    private var appVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return "\(short) (\(build))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    notificationSection

                    Section {
                        Button { showsPlus = true } label: {
                            LabeledContent("Flight Dash Plus") { Text(plus.isUnlocked ? "On" : "See what's in it") }
                        }
                    }

                    LiveSettingsSection(showsPlan: $showsLive)

                    // Only for people who set a key up in an earlier version.
                    if settings.hasHadOwnKey {
                        Section {
                            Toggle("Use my AeroDataBox key", isOn: $settings.usesOwnKey)
                            SecureField("Key", text: $settings.aeroDataBoxKey)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        } header: {
                            Text("Your data key").foregroundStyle(Theme.textSecondary)
                        } footer: {
                            Text("Adds gates, delays and cancellations to your flights. Kept in this iPhone's Keychain.").foregroundStyle(Theme.textSecondary)
                        }
                    }

                    Section {
                        LabeledContent("Flights on record") {
                            Text("\(history.observations.count)").monospacedDigit()
                        }
                        LabeledContent("Looks back") {
                            Text("\(DelayObservation.analysisWindowDays) days").monospacedDigit()
                        }
                        Button(role: .destructive) {
                            confirmClearHistory = true
                        } label: {
                            Label("Clear Punctuality History", systemImage: "chart.bar.xaxis").foregroundStyle(Theme.red)
                        }
                        .accessibilityHint("Cannot be undone")
                    } header: {
                        Text("Arrival forecast").foregroundStyle(Theme.textSecondary)
                    } footer: {
                        Text("Flights you've taken are folded into this record automatically. Clearing it doesn't touch your flights or your Logbook.").foregroundStyle(Theme.textSecondary)
                    }

                    Section(header: Text("My data").foregroundStyle(Theme.textSecondary)) {
                        Button(role: .destructive) {
                            confirmClear = true
                        } label: {
                            Label("Remove All Flights", systemImage: "trash").foregroundStyle(Theme.red)
                        }
                        .accessibilityHint("Cannot be undone")
                    }

                    Section {
                        LabeledContent("Flights tracked") {
                            Text("\(store.flights.count)").monospacedDigit()
                        }
                        LabeledContent("Flights flown") {
                            Text("\(store.passport().flightCount)").monospacedDigit()
                        }
                        LabeledContent("Airport database") {
                            Text("\(AirportDatabase.shared.resolvableCount.formatted()) airports").monospacedDigit()
                        }
                        LabeledContent("Version") { Text(appVersion).monospacedDigit() }
                        Link(destination: privacyPolicyURL) {
                            Label("Privacy Policy", systemImage: "hand.raised.fill")
                        }
                        Link(destination: supportURL) {
                            Label("Help and Support", systemImage: "questionmark.circle")
                        }
                        NavigationLink {
                            AcknowledgementsView()
                        } label: {
                            Label("Acknowledgements", systemImage: "heart.text.square")
                        }
                    } header: {
                        Text("About").foregroundStyle(Theme.textSecondary)
                    } footer: {
                        Text("Flight Dash is an independent flight tracker. It has no account, and your \(live.isAvailable ? "list of flights stays on this device. Only flights you follow live or look up go to Flight Dash's own service" : "flights stay on this device"). Airport status comes from the FAA, weather from NOAA, live aircraft positions from the adsb.lol community network, and usual times and on-time records from the US Bureau of Transportation Statistics. Positions on maps are estimates — this is not an air-traffic-control tool and must never be used for navigation or separation. Not affiliated with any airline or data provider.").foregroundStyle(Theme.textSecondary)
                    }
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Settings")
            .sheet(isPresented: $showsPlus) { PlusView() }
            .closesForLinks($showsPlus)
            // Not on its row: a list builds the page of a row anew each time the
            // row changes, and a tap on Close at that moment is lost.
            .sheet(isPresented: $showsLive) { LivePlanView() }
            .closesForLinks($showsLive)
            .confirmationDialog("Remove all tracked flights?",
                                isPresented: $confirmClear,
                                titleVisibility: .visible) {
                Button("Remove All", role: .destructive) { store.clearAll() }
            } message: {
                Text("This clears your Logbook too, because every total there is counted from your flights.")
            }
            .confirmationDialog("Clear punctuality history?",
                                isPresented: $confirmClearHistory,
                                titleVisibility: .visible) {
                Button("Clear History", role: .destructive) { history.clearAll() }
            } message: {
                Text("Forecasts still use the built-in US records.")
            }
            .task { await notifications.refreshAuthorization() }
        }
    }

    // MARK: - Notifications

    @ViewBuilder
    private var notificationSection: some View {
        Section {
            switch notifications.authorization {
            case .notDetermined:
                Button {
                    Task {
                        await notifications.requestAuthorization()
                        store.refreshNotificationSchedule()
                    }
                } label: {
                    Label("Turn On Flight Alerts", systemImage: "bell.badge.fill")
                }

            case .denied:
                Label("Notifications are off in iOS Settings", systemImage: "bell.slash.fill")
                    .foregroundStyle(Theme.orange)
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link(destination: url) {
                        Label("Open iOS Settings", systemImage: "arrow.up.forward.app")
                    }
                }

            default:
                Toggle("Flight Alerts", isOn: Binding(
                    get: { settings.notifications.isEnabled },
                    set: { newValue in
                        settings.notifications.isEnabled = newValue
                        store.refreshNotificationSchedule()
                    }))

                if settings.notifications.isEnabled {
                    ForEach(FlightAlert.Group.available(withScheduleService: settings.hasScheduleService)) { group in
                        Toggle(isOn: Binding(
                            get: { settings.notifications.allows(group: group) },
                            set: { newValue in
                                settings.notifications.set(group, enabled: newValue)
                                store.refreshNotificationSchedule()
                            })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Label(group.title, systemImage: group.systemImage)
                                    Text(group.detail(withScheduleService: settings.hasScheduleService))
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)
                                }
                            }
                    }

                    LabeledContent("Scheduled alerts") {
                        Text("\(notifications.scheduledCount)").monospacedDigit()
                    }

                    Button {
                        Task {
                            await notifications.sendTestAlert()
                            didSendTest = true
                        }
                    } label: {
                        Label(didSendTest ? "Test alert sent — arrives in 5s" : "Send a Test Alert",
                              systemImage: "paperplane.fill")
                    }
                    .disabled(didSendTest)
                }
            }
        } header: {
            Text("Alerts").foregroundStyle(Theme.textSecondary)
        } footer: {
            Text(notificationFooter).foregroundStyle(Theme.textSecondary)
        }
    }

    /// Deliberately explicit about the limitation. Boarding, gate-close,
    /// departure and landing alerts are handed to iOS in advance, so they fire
    /// with the app closed. Gate changes and new delays are only discovered
    /// when the app refreshes — there's no push server behind this — and
    /// pretending otherwise would be the worst kind of bug to find out about
    /// at an airport.
    private var notificationFooter: String {
        switch notifications.authorization {
        case .denied:
            return "iOS is blocking alerts for Flight Dash. Turn them back on in iOS Settings to get boarding and landing alerts."
        case .notDetermined:
            return "Boarding, gate-close, departure, landing and baggage alerts are scheduled on your device, so they arrive even when Flight Dash isn't open."
        default:
            if live.sendsAlerts {
                return "Timed alerts (boarding, gate close, departure, landing, bags) are scheduled ahead on your device. For flights you follow live, new delays, gate moves and cancellations are sent to this iPhone as they happen. Both arrive with the app closed."
            }
            return "Timed alerts (boarding, gate close, departure, landing, bags) are scheduled ahead on your device and arrive with the app closed. \(settings.hasScheduleService ? "New delays, gate moves and cancellations" : "Delays") are found when the app refreshes. iOS lets it do that now and then in the background, so open Flight Dash when it matters.\(live.isAvailable ? "" : " There's no push server behind this app.")"
        }
    }
}
