import Foundation

/// Airline codes and names, bundled with the app.
///
/// The code on a ticket ("DL") is not the code an aircraft broadcasts
/// ("DAL"). Following a flight without a paid data service needs both, so the
/// table ships in the app and works offline. Built from Wikidata (CC0) by
/// `scripts/build_airlines.py`.
enum AirlineDirectory {

    struct Airline: Equatable, Hashable {
        /// Two characters, as on a ticket: "DL".
        var iata: String
        /// Three letters, as broadcast in flight: "DAL".
        var icao: String
        var name: String
    }

    static let all: [Airline] = {
        guard let url = Bundle.main.url(forResource: "airlines", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rows = try? JSONDecoder().decode([[String]].self, from: data)
        else { return [] }
        return rows.compactMap { $0.count == 3 ? Airline(iata: $0[0], icao: $0[1], name: $0[2]) : nil }
    }()

    /// The code stands in for a name nobody knows.
    static func name(for code: String) -> String {
        (code.count == 3 ? airline(icao: code) : airline(iata: code))?.name ?? code
    }

    static func airline(iata code: String) -> Airline? {
        byIATA[code.uppercased()]
    }

    static func airline(icao code: String) -> Airline? {
        byICAO[code.uppercased()]
    }

    /// The airline whose name finishes this text: "Operated by Delta Air
    /// Lines" → Delta. The longest match wins, so "Air China" is not "China".
    static func airline(namedAtEndOf text: String) -> Airline? {
        let tail = simplified(text)
        return names.first { tail == $0.name || tail.hasSuffix(" " + $0.name) }?.airline
    }

    /// What the aircraft is likely to broadcast for this flight: "DL 482" →
    /// "DAL482". Regional partners fly under their own callsign, and some
    /// airlines use letters in place of the number, so this is a first guess
    /// and a miss means nothing.
    static func callsign(airlineCode: String, number: String) -> String? {
        guard let airline = airline(iata: airlineCode) else { return nil }
        return airline.icao + number
    }

    // MARK: - Indexes

    private static let byIATA = Dictionary(all.map { ($0.iata, $0) }, uniquingKeysWith: { first, _ in first })

    /// A few airlines share one ICAO code with a sister brand (Scoot, AJet).
    /// Keep the one people know.
    private static let byICAO = Dictionary(all.map { ($0.icao, $0) }, uniquingKeysWith: { first, second in
        let preferred: Set<String> = ["TK", "TR", "KQ", "OH", "Z2"]
        return preferred.contains(second.iata) ? second : first
    })

    /// Longest first. Everyday short names are added beside the formal ones,
    /// because confirmation emails say "Delta 482", not "Delta Air Lines 482".
    private static let names: [(name: String, airline: Airline)] = {
        var result = all.map { (name: simplified($0.name), airline: $0) }
        let everyday = [
            "american": "AA", "delta": "DL", "united": "UA", "southwest": "WN", "alaska": "AS",
            "jetblue airways": "B6", "frontier": "F9", "spirit": "NK", "allegiant": "G4", "hawaiian": "HA",
            "sun country": "SY", "breeze": "MX", "avelo": "XP", "westjet airlines": "WS", "swiss international air lines": "LX",
            "klm royal dutch airlines": "KL", "turkish": "TK", "aeromexico": "AM", "ana": "NH", "jal": "JL",
            "qantas airways": "QF", "ryanair ltd": "FR", "sas": "SK", "latam": "LA",
        ]
        for (name, code) in everyday {
            if let airline = airline(iata: code) { result.append((name: name, airline: airline)) }
        }
        return result.filter { $0.name.count >= 3 }.sorted { $0.name.count > $1.name.count }
    }()

    private static func simplified(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
