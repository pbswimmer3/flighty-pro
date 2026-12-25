import DeviceCheck
import Foundation

/// The hosted live data service in `server/`. Without an address, which is how
/// every build so far ships, nothing that depends on it is shown or run.
enum LiveService {
    /// How far ahead the service's source has a record of a flight.
    static let reachDays = 2

    static let address: URL? = {
        #if DEBUG
        // The server on this Mac: `-FDLiveService http://127.0.0.1:8787`, or
        // `-FDLiveService none` for a build as if it had no address.
        if let text = UserDefaults.standard.string(forKey: "FDLiveService") {
            return text == "none" ? nil : URL(string: text)
        }
        #endif
        return address(from: Bundle.main.object(forInfoDictionaryKey: "FDLiveServiceURL") as? String)
    }()

    static func address(from text: String?) -> URL? {
        guard let text, let url = URL(string: text), url.scheme == "https", url.host()?.isEmpty == false else { return nil }
        return url
    }

    /// Apple's word that this is a real iPhone with this app. It says nothing
    /// about whose it is.
    static func deviceProof() async -> String? {
        #if DEBUG && targetEnvironment(simulator)
        return "simulator:\(ProcessInfo.processInfo.environment["SIMULATOR_UDID"] ?? "unknown")"
        #else
        guard DCDevice.current.isSupported else { return nil }
        return try? await DCDevice.current.generateToken().base64EncodedString()
        #endif
    }
}

/// Why the service didn't give an answer. Everything but `trialUsed` leads
/// back to what the phone finds out by itself.
enum LiveError: Error, Equatable {
    case noPass, noProof
    case trialUsed
    case notFound, outOfReach
    /// This person has asked for a lot today.
    case limit
    /// The subscription's flights for the month this one leaves in are used.
    case monthLimit
    /// The subscription's look-ups for this month are, until `again`: "2027-02-01".
    case searchesUsed(limit: Int, again: String)
    /// As many at one time as the service keeps for one person.
    case tooMany
    /// The network this iPhone is on has: a hotel's Wi-Fi, for example.
    case networkLimit
    /// Everyone together has. `guestsFull`: everyone without a subscription.
    case budgetUsed, guestsFull
    /// Down, slow, switched off, or no connection.
    case unavailable

    init(status: Int, code: String?, limit: Int? = nil, again: String? = nil) {
        if status == 429, code == "searches_used", let limit, let again {
            self = .searchesUsed(limit: limit, again: again)
            return
        }
        self = switch (status, code) {
        // Not from the service, which always gives its reason: Cloudflare has
        // used up its requests for the day, or a hotel's Wi-Fi wants a room number.
        case (_, nil): .unavailable
        case (401, "no_proof"): .noProof
        case (401, _): .noPass
        case (402, _): .trialUsed
        case (404, "out_of_reach"): .outOfReach
        case (404, "not_found"): .notFound
        case (429, "month_limit"): .monthLimit
        case (429, "too_many"): .tooMany
        case (429, "network_limit"): .networkLimit
        case (429, _): .limit
        case (503, "budget_used"): .budgetUsed
        case (503, "guests_full"): .guestsFull
        default: .unavailable
        }
    }

    static let tooManyFromHere = "Too many look-ups have come from this network today. Try again tomorrow, or on another network, such as cellular data instead of Wi-Fi."

    static func searchesUsed(_ limit: Int, _ again: String) -> String {
        // The service's day, whatever the time zone here.
        let day = (try? Date.ISO8601FormatStyle().year().month().day().parse(again)).map {
            var style = Date.FormatStyle.dateTime.month(.wide).day()
            style.timeZone = .gmt
            return $0.formatted(style)
        } ?? again
        return "The \(limit) look-ups your subscription includes for this month are used. There are \(limit) more from \(day)."
    }

    /// For a search that met a limit, so that nobody tries again for nothing.
    var whyNoSearch: String? {
        switch self {
        case .limit: "That's the most look-ups for one day. Try again tomorrow."
        case .networkLimit: Self.tooManyFromHere
        case let .searchesUsed(limit, again): Self.searchesUsed(limit, again)
        case .guestsFull: "The live service's free look-ups are used up for everyone right now."
        case .budgetUsed: "The live service's look-ups are used up for everyone right now."
        default: nil
        }
    }
}

/// The requests in `server/README.md`, and nothing else about them.
struct LiveClient {
    typealias Load = (URLRequest) async throws -> (Data, URLResponse)

    let address: URL
    var load: Load = { try await LiveClient.session.data(for: $0) }

    /// Slow counts as down, because the phone has its own answer.
    static let patience: TimeInterval = 8
    /// Following is worth waiting for: someone tapped for it, and the service
    /// asks both Apple and its source before it answers.
    static let patienceToFollow: TimeInterval = 25

    /// No cookies and no cache: the only thing that identifies this phone is
    /// the pass.
    private static let session: URLSession = {
        let setup = URLSessionConfiguration.ephemeral
        setup.timeoutIntervalForResource = 30
        setup.httpShouldSetCookies = false
        setup.urlCache = nil
        #if DEBUG
        BadNetwork.spoil(setup)
        #endif
        return URLSession(configuration: setup)
    }()

    struct Session: Decodable { var pass: String }

    struct Status: Decodable {
        struct Free: Decodable { var limit: Int; var left: Int }
        /// `months`: live flights so far, by the month they leave in ("2027-01").
        struct Subscription: Decodable { var active: Bool; var months: [String: Int]? }
        /// What a subscription includes.
        struct Plan: Decodable { var flightsPerMonth: Int }
        /// A newer service may use words this version doesn't know. `nil` for
        /// those, so that one of them can't make the whole answer unreadable.
        struct Follow: Decodable {
            var id: String
            var flight: String?
            var kind: LiveFollow.Kind?
            var state: LiveFollow.State?

            private enum CodingKeys: String, CodingKey { case id, flight, kind, state }

            init(from decoder: Decoder) throws {
                let answer = try decoder.container(keyedBy: CodingKeys.self)
                id = try answer.decode(String.self, forKey: .id)
                flight = try? answer.decode(String.self, forKey: .flight)
                kind = try? answer.decode(LiveFollow.Kind.self, forKey: .kind)
                state = try? answer.decode(LiveFollow.State.self, forKey: .state)
            }
        }
        /// A flight as it was asked for.
        struct Leg: Decodable { var number: String; var day: String; var from: String; var to: String }
        var service: String
        var free: Free
        var plan: Plan?
        var subscription: Subscription?
        /// Flights that stay counted after they are stopped.
        var counted: [Leg]?
        var follows: [Lenient<Follow>]
    }

    /// What anyone may know before using it: whether it takes on flights, and
    /// what a subscription includes.
    struct About: Decodable {
        var service: String
        var plan: Status.Plan
    }

    struct Followed: Decodable {
        var id: String
        var kind: Lenient<LiveFollow.Kind>?
        var state: Lenient<LiveFollow.State>?
        var flight: AeroDataBoxProvider.ADBFlight?
    }

    struct FollowRequest: Encodable {
        var number, day, from, to, flight: String
        var departure, arrival: Date
        var device: String?
    }

    func session(device: String?, purchase: String?, pass: String?) async throws -> Session {
        try await decode(send("POST", "v1/session", body: ["device": device, "purchase": purchase, "pass": pass]))
    }

    /// Sends nothing about the phone or the person.
    func about() async throws -> About { try await decode(send("GET", "v1/service")) }

    func status(pass: String) async throws -> Status { try await decode(send("GET", "v1/status", pass: pass)) }

    func follow(_ request: FollowRequest, pass: String) async throws -> Followed {
        try await decode(send("POST", "v1/follows", pass: pass, body: request, patience: Self.patienceToFollow))
    }

    func stop(_ id: String, pass: String) async throws { _ = try await send("DELETE", "v1/follows/\(id)", pass: pass) }

    /// Where alerts go, and which. An empty `token` stops them.
    struct AlertSetup: Encodable, Equatable { var token, env: String; var off: [String]; var is24h: Bool }
    struct AlertAnswer: Decodable { var on: Bool }

    func setAlerts(_ setup: AlertSetup, pass: String) async throws -> AlertAnswer {
        try await decode(send("PUT", "v1/push", pass: pass, body: setup))
    }

    func forget(pass: String) async throws { _ = try await send("DELETE", "v1/me", pass: pass) }

    /// - Parameter route: asks for one leg, with live details if it is followed.
    func flights(number: String, day: String, route: (from: String, to: String)?, pass: String) async throws -> [AeroDataBoxProvider.ADBFlight] {
        let query = route.map { [URLQueryItem(name: "from", value: $0.from), URLQueryItem(name: "to", value: $0.to)] } ?? []
        let data = try await send("GET", "flights/number/\(number)/\(day)", query: query, pass: pass)
        guard let found = AeroDataBoxProvider.decodeFlights(from: data) else { throw LiveError.unavailable }
        return found
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw LiveError.unavailable }
    }

    func send(_ method: String, _ path: String, query: [URLQueryItem] = [], pass: String? = nil, body: (any Encodable)? = nil,
              patience: TimeInterval = LiveClient.patience) async throws -> Data {
        var url = address.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = patience
        if let pass { request.setValue("Bearer \(pass)", forHTTPHeaderField: "Authorization") }
        if let body {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            request.httpBody = try? encoder.encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let answer: (Data, URLResponse)
        do { answer = try await load(request) } catch { throw LiveError.unavailable }
        guard let status = (answer.1 as? HTTPURLResponse)?.statusCode else { throw LiveError.unavailable }
        if (200..<300).contains(status) { return answer.0 }
        struct Refusal: Decodable { struct Reason: Decodable { var code: String; var limit: Int?; var again: String? }; var error: Reason }
        let reason = (try? JSONDecoder().decode(Refusal.self, from: answer.0))?.error
        throw LiveError(status: status, code: reason?.code, limit: reason?.limit, again: reason?.again)
    }
}
