import Foundation

/// "Where does this flight number go?", from a callsign or a flight number,
/// anywhere in the world.
///
/// ADS-B gives a callsign and a position and says nothing about the route.
/// The Virtual Radar Server project keeps a public callsign → route table,
/// released as CC0, and adsb.lol serves it as one small static file per
/// callsign. Two consequences worth keeping in mind:
///
/// * **It's a schedule table, not an observation.** It says which route that
///   flight number normally flies, not where this airframe is heading today.
///   Everything rendered from it is labelled as a lookup, never as a live
///   fact, the same rule as the extrapolated positions on the map.
/// * **Coverage is uneven.** Airline flights resolve well; private, military
///   and freight callsigns frequently don't. A miss is normal and must render
///   as "route unknown", not as an error.
actor FlightRouteService {
    static let shared = FlightRouteService()

    struct Airport: Sendable, Hashable {
        var iata: String
        var name: String?
        var municipality: String?
        var countryISO: String?
    }

    struct Route: Sendable, Hashable {
        var callsignICAO: String
        /// In the order flown. More than two when one number covers several
        /// legs: "LAX → MCO → LAX" is out and back under the same number.
        var airports: [Airport]

        var origin: Airport { airports[0] }
        var destination: Airport { airports[airports.count - 1] }

        var arrow: String { airports.map(\.iata).joined(separator: " → ") }

        var airline: AirlineDirectory.Airline? {
            AirlineDirectory.airline(icao: String(callsignICAO.prefix(3)))
        }
        var airlineName: String? { airline?.name }

        /// What the user's flight number would look like: "BA 137".
        var displayNumber: String? {
            guard let airline else { return nil }
            let number = callsignICAO.dropFirst(3).drop { $0 == "0" }
            guard !number.isEmpty, number.allSatisfy(\.isNumber) else { return nil }
            return "\(airline.iata) \(number)"
        }

        /// One city pair, with no choice to make.
        var isSingleLeg: Bool { airports.count == 2 }

        init?(callsignICAO: String, airports: [Airport]) {
            guard airports.count >= 2 else { return nil }
            self.callsignICAO = callsignICAO
            self.airports = airports
        }
    }

    private enum Entry {
        case hit(Route)
        case miss(at: Date)
    }

    private var cache: [String: Entry] = [:]
    /// Routes are effectively static, so a hit is cached for the session. A
    /// miss is retried after a while — a callsign the table hasn't learned yet
    /// shouldn't be written off forever.
    private let missRetryAfter: TimeInterval = 15 * 60

    /// Look up a callsign or a flight number. Takes either form, "BAW117" or
    /// "BA 117", because the map has callsigns and the add screen has ticket
    /// numbers.
    func route(for raw: String) async -> Route? {
        guard let key = Self.callsign(from: raw) else { return nil }

        switch cache[key] {
        case .hit(let route):
            return route
        case .miss(let at) where Date.now.timeIntervalSince(at) < missRetryAfter:
            return nil
        default:
            break
        }

        guard let url = URL(string: "https://vrs-standing-data.adsb.lol/routes/\(key.prefix(2))/\(key).json")
        else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12

        // An unknown callsign is a plain 404, which decodes to nothing.
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let wire = try? JSONDecoder().decode(WireRoute.self, from: data),
              let route = wire.route
        else {
            cache[key] = .miss(at: .now)
            return nil
        }
        cache[key] = .hit(route)
        return route
    }

    /// "BA 117" → "BAW117"; "BAW117" stays. `nil` for anything that can't be an
    /// airline flight, such as the registration of a private aircraft.
    static func callsign(from raw: String) -> String? {
        let key = raw.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let prefix = key.prefix(3)
        if prefix.count == 3, prefix.allSatisfy(\.isLetter), key.dropFirst(3).first?.isNumber == true, key.count <= 8 {
            return key
        }
        guard let designator = FlightDesignator(raw) else { return nil }
        return AirlineDirectory.callsign(airlineCode: designator.airlineCode, number: designator.number)
    }

    /// Fire-and-forget warm-up so a tap on the map renders the route
    /// immediately rather than after a round trip.
    func prefetch(_ callsigns: [String]) async {
        for callsign in callsigns.prefix(6) {
            _ = await route(for: callsign)
        }
    }

    // MARK: - Wire format

    private struct WireRoute: Decodable {
        struct WireAirport: Decodable {
            var iata: String?
            var name: String?
            var location: String?
            var countryiso2: String?
        }

        var callsign: String
        var _airports: [WireAirport]?

        var route: Route? {
            // A stop with no IATA code would silently change the city pair.
            let stops = _airports ?? []
            let airports = stops.compactMap { stop -> Airport? in
                guard let iata = stop.iata, iata.count == 3 else { return nil }
                return Airport(iata: iata, name: stop.name, municipality: stop.location, countryISO: stop.countryiso2)
            }
            guard airports.count == stops.count else { return nil }
            return Route(callsignICAO: callsign, airports: airports)
        }
    }
}
