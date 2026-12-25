import Foundation

/// Reads the barcode printed on every airline boarding pass.
///
/// The barcode is an IATA "BCBP" string (Resolution 792): fixed-width fields
/// that are the same for every airline. It names the flight, both airports, the
/// day of the year, the cabin and the seat. It does **not** carry a departure
/// time or a year, so a scanned flight still needs its time from the timetable
/// or the person holding the ticket.
///
/// The passenger's name, booking reference and frequent flyer number are in
/// there too. They are never read into a value: the app has no use for them, so
/// there is nothing to store or leak.
enum BoardingPassParser {

    struct Leg: Equatable {
        var originIATA: String
        var destinationIATA: String
        /// Operating carrier: whose aircraft it is. A codeshare ticket shows a
        /// different number in print.
        var airlineCode: String
        var flightNumber: String
        /// 1...366. The year isn't in the barcode.
        var dayOfYear: Int?
        var seat: String?
        var cabin: String?
    }

    /// Mandatory header (23 characters) then 37 mandatory characters per leg.
    private static let headerLength = 23
    private static let legLength = 37

    /// All legs on the pass, or an empty array if this isn't a boarding pass.
    static func legs(from barcode: String) -> [Leg] {
        let text = Array(barcode)
        guard text.count >= headerLength + legLength,
              text[0] == "M",                       // format code: "multiple legs"
              let legCount = text[1].wholeNumberValue, (1...4).contains(legCount)
        else { return [] }

        var legs: [Leg] = []
        var cursor = headerLength
        for _ in 0..<legCount {
            guard cursor + legLength <= text.count else { break }
            func field(_ offset: Int, _ length: Int) -> String {
                String(text[(cursor + offset)..<(cursor + offset + length)])
                    .trimmingCharacters(in: .whitespaces)
            }
            // 0 PNR(7) · 7 from(3) · 10 to(3) · 13 carrier(3) · 16 flight(5)
            // 21 day(3) · 24 cabin(1) · 25 seat(4) · 29 sequence(5)
            // 34 status(1) · 35 size of the variable part, hex(2)
            let origin = field(7, 3).uppercased()
            let destination = field(10, 3).uppercased()
            let carrier = field(13, 3).uppercased()
            let number = trimmedFlightNumber(field(16, 5))
            guard isAirport(origin), isAirport(destination), origin != destination,
                  (2...3).contains(carrier.count), !number.isEmpty
            else { break }

            let day = Int(field(21, 3)).flatMap { (1...366).contains($0) ? $0 : nil }
            legs.append(Leg(originIATA: origin,
                            destinationIATA: destination,
                            airlineCode: carrier,
                            flightNumber: number,
                            dayOfYear: day,
                            seat: trimmedSeat(field(25, 4)),
                            cabin: cabinName(field(24, 1))))

            // The variable part differs by airline and by leg; its size is the
            // only way to find the next leg.
            guard let variable = Int(field(35, 2), radix: 16) else { break }
            cursor += legLength + variable
        }
        return legs
    }

    /// The date closest to `now` that falls on this day of the year.
    ///
    /// Passes are scanned around the day of travel, so nearest wins: a pass for
    /// day 3 scanned on 30 December is next week, and one for day 360 scanned
    /// on 4 January was last week. An airline hands out passes days ahead, not
    /// months, so an old one from a drawer belongs to the past.
    static func date(dayOfYear: Int, near now: Date, calendar: Calendar) -> Date? {
        let year = calendar.component(.year, from: now)
        return [year - 1, year, year + 1]
            .compactMap { candidate -> Date? in
                guard let start = calendar.date(from: DateComponents(year: candidate, month: 1, day: 1)),
                      let date = calendar.date(byAdding: .day, value: dayOfYear - 1, to: start),
                      calendar.component(.year, from: date) == candidate   // day 366 of a short year
                else { return nil }
                return date
            }
            .filter { $0.timeIntervalSince(now) < 60 * 86_400 }
            .min { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }
    }

    // MARK: - Fields

    private static func isAirport(_ code: String) -> Bool {
        code.count == 3 && code.allSatisfy { $0.isASCII && $0.isLetter }
    }

    /// "0482 " → "482", "0012A" → "12A".
    private static func trimmedFlightNumber(_ raw: String) -> String {
        let trimmed = String(raw.drop { $0 == "0" })
        return trimmed.first?.isNumber == true ? trimmed : ""
    }

    /// "014C" → "14C". Infants and standby passes carry "INF" or "0000".
    private static func trimmedSeat(_ raw: String) -> String? {
        let trimmed = String(raw.drop { $0 == "0" }).uppercased()
        guard trimmed.first?.isNumber == true, trimmed.last?.isLetter == true else { return nil }
        return trimmed
    }

    /// Only the letters every airline agrees on.
    private static func cabinName(_ code: String) -> String? {
        switch code.uppercased() {
        case "F": return "First"
        case "J", "C": return "Business"
        case "W": return "Premium economy"
        case "Y": return "Economy"
        default: return nil
        }
    }
}
