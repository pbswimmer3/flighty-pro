import Foundation

/// "DL 482" split into its airline code and number.
struct FlightDesignator: Hashable {
    /// Two characters for an IATA code ("DL", "B6"), three for ICAO ("DAL").
    var airlineCode: String
    /// Digits with any leading zeros removed, plus the rare suffix letter.
    var number: String

    var display: String { "\(airlineCode) \(number)" }

    /// Accepts what people type and what airlines print: "DL482", "dl 0482",
    /// "B6 123", "BAW117", "U2-8001".
    ///
    /// IATA codes may contain a digit, so "letters, then digits" is the wrong
    /// rule: it turned away every JetBlue (B6), Frontier (F9), Allegiant (G4)
    /// and easyJet (U2) flight.
    init?(_ raw: String) {
        let text = raw.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        guard text.count >= 3 else { return nil }

        // Three letters followed by a digit is an ICAO callsign. Anything else
        // starts with a two-character IATA code holding at least one letter.
        let isICAO = text.prefix(3).allSatisfy(\.isLetter) && text.dropFirst(3).first?.isNumber == true
        let code = text.prefix(isICAO ? 3 : 2)
        guard code.contains(where: \.isLetter) else { return nil }

        var digits = text.dropFirst(code.count)
        var suffix = ""
        if let last = digits.last, last.isLetter {
            suffix = String(last)
            digits = digits.dropLast()
        }
        guard (1...4).contains(digits.count), digits.allSatisfy(\.isNumber) else { return nil }
        let trimmed = digits.drop { $0 == "0" }
        guard !trimmed.isEmpty else { return nil }

        airlineCode = String(code)
        number = trimmed + suffix
    }
}
