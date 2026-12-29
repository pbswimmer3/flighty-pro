import Foundation

/// Finds flights in ordinary text: a pasted confirmation email, a calendar
/// event, the back of a Wallet pass.
///
/// Every airline writes these differently, so this looks for the few things
/// they all contain (a flight number, two airports, a date, two times) and
/// says which of them it could not find. It never fills a gap with a guess:
/// the add screen shows what's missing and asks.
///
/// Runs entirely on the device, as plain pattern matching. The text is not
/// kept.
enum ItineraryParser {

    struct Candidate: Equatable, Identifiable {
        struct Clock: Equatable, Hashable { var hour: Int; var minute: Int }

        var airlineCode: String
        var flightNumber: String
        var originIATA: String?
        var destinationIATA: String?
        /// Local calendar day at the origin.
        var day: DateComponents?
        var departure: Clock?
        var arrival: Clock?
        var seat: String?

        var id: String { "\(airlineCode)\(flightNumber)-\(day?.month ?? 0)-\(day?.day ?? 0)-\(originIATA ?? "")" }
        var isComplete: Bool {
            originIATA != nil && destinationIATA != nil && day != nil && departure != nil && arrival != nil
        }
    }

    /// - Parameter now: used only to choose a year when the text leaves it out.
    static func flights(in text: String, now: Date = .now) -> [Candidate] {
        let text = normalised(text)
        let numbers = designators(in: text)
        guard !numbers.isEmpty else { return [] }

        let days = place(dates(in: text, now: now), need: 1, around: numbers, in: text)
        let routes = place(airports(in: text), need: 2, ignoringRepeats: true, around: numbers, in: text)
        let clocks = place(times(in: text), need: 2, around: numbers, in: text)
        let seats = place(matches(#"\bseats?:?\s*(\d{1,2}[A-K])\b"#, in: text)
            .map { Spot(value: $0.groups[0].uppercased(), range: $0.range) }, need: 1, around: numbers, in: text)

        var results: [Candidate] = []
        for (index, found) in numbers.enumerated() {
            var candidate = Candidate(airlineCode: found.code, flightNumber: found.number)
            if routes[index].count == 2 {
                candidate.originIATA = routes[index][0]
                candidate.destinationIATA = routes[index][1]
            }
            // Two flights under one date heading.
            candidate.day = days[index].first ?? results.last?.day
            candidate.departure = clocks[index].first
            candidate.arrival = clocks[index].count > 1 ? clocks[index][1] : nil
            candidate.seat = seats[index].first

            if !results.contains(where: { $0.id == candidate.id }) {
                results.append(candidate)
            } else if let same = results.firstIndex(where: { $0.id == candidate.id }), !results[same].isComplete,
                      candidate.isComplete {
                results[same] = candidate
            }
        }
        return merged(results)
    }

    // MARK: - Which detail belongs to which flight

    /// Something found in the text, and where.
    private struct Spot<Value: Equatable> { var value: Value; var range: Range<String.Index> }

    /// Hands each flight number its `need` dates, airports or times.
    ///
    /// Some emails put a detail after the number ("DL 482, 28 Dec"), others
    /// before it ("28 Dec: DL 482"), and one email may do both, with dates
    /// above and airports below. So this is settled once per kind of detail
    /// for the whole text, by whichever side leaves fewer flights without one
    /// and then by which is closer. Taking the nearest one flight by flight
    /// would hand a flight its neighbour's date.
    ///
    /// Repeats are ignored for airports ("SFO, San Francisco (SFO)") but not
    /// for times: a flight can land at the clock time it left.
    private static func place<Value: Equatable>(_ spots: [Spot<Value>], need: Int, ignoringRepeats: Bool = false,
                                                around numbers: [Found], in text: String) -> [[Value]] {
        func usable(_ spots: [Spot<Value>]) -> [Spot<Value>] { ignoringRepeats ? distinct(spots) : spots }
        // What lies before the first number, between each pair, and after the last.
        let gaps: [[Spot<Value>]] = (0...numbers.count).map { index in
            let from = index == 0 ? text.startIndex : numbers[index - 1].range.upperBound
            let to = index == numbers.count ? text.endIndex : numbers[index].range.lowerBound
            return spots.filter { $0.range.lowerBound >= from && $0.range.upperBound <= to }
        }
        func distance(_ a: String.Index, _ b: String.Index) -> Int { b.utf16Offset(in: text) - a.utf16Offset(in: text) }

        let after = numbers.indices.map { Array(usable(gaps[$0 + 1]).prefix(need)) }
        let before = numbers.indices.map { index in
            // A heading sits just above. Further up is some other part of the email.
            let near = gaps[index].filter { distance($0.range.upperBound, numbers[index].range.lowerBound) <= 300 }
            return Array(usable(near.reversed()).prefix(need).reversed())
        }
        func missing(_ side: [[Spot<Value>]]) -> Int { side.filter { $0.count < need }.count }
        let afterCost = numbers.indices.reduce(0) { sum, i in
            after[i].count < need ? sum : sum + distance(numbers[i].range.upperBound, after[i][0].range.lowerBound)
        }
        let beforeCost = numbers.indices.reduce(0) { sum, i in
            before[i].count < need ? sum : sum + distance(before[i][need - 1].range.upperBound, numbers[i].range.lowerBound)
        }

        // Neither side holds a full set: "SFO UA 123 JFK".
        if need > 1, missing(after) == numbers.count, missing(before) == numbers.count {
            return numbers.indices.map { i in
                let split = before[i].suffix(1).map(\.value) + after[i].prefix(1).map(\.value)
                if split.count == need { return split }
                return after[i].isEmpty ? before[i].map(\.value) : after[i].map(\.value)
            }
        }

        let comesAfter: Bool
        if missing(after) != missing(before) { comesAfter = missing(after) < missing(before) }
        // With one flight there is no pattern to go by, and what follows the
        // number is the better bet: what precedes it is often a booking date.
        else { comesAfter = numbers.count == 1 || afterCost <= beforeCost }
        return (comesAfter ? after : before).map { $0.map(\.value) }
    }

    private static func distinct<Value: Equatable>(_ spots: [Spot<Value>]) -> [Spot<Value>] {
        spots.reduce(into: []) { kept, spot in if !kept.contains(where: { $0.value == spot.value }) { kept.append(spot) } }
    }

    /// Emails repeat themselves: a subject line, a summary, then the detail.
    /// Keep the fullest mention of each flight number.
    private static func merged(_ candidates: [Candidate]) -> [Candidate] {
        func score(_ c: Candidate) -> Int {
            [c.originIATA != nil, c.destinationIATA != nil, c.day != nil, c.departure != nil, c.arrival != nil]
                .filter { $0 }.count
        }
        var kept: [Candidate] = []
        for candidate in candidates {
            let sameFlight = kept.firstIndex {
                $0.airlineCode == candidate.airlineCode && $0.flightNumber == candidate.flightNumber
                    && ($0.originIATA == candidate.originIATA || $0.originIATA == nil || candidate.originIATA == nil)
                    && ($0.day == candidate.day || !$0.isComplete || !candidate.isComplete)
            }
            guard let sameFlight else { kept.append(candidate); continue }
            if score(candidate) > score(kept[sameFlight]) { kept[sameFlight] = candidate }
        }
        return kept
    }

    // MARK: - Flight numbers

    private struct Found { var code: String; var number: String; var range: Range<String.Index> }

    private static func designators(in text: String) -> [Found] {
        var found: [Found] = []
        // "DL 482", "UA1613", "B6 23". The code has to be a real airline, or
        // every postcode and confirmation number would be a flight.
        for match in matches(#"\b([A-Z][A-Z0-9]|[0-9][A-Z])(\s?-?)0{0,3}([1-9]\d{0,3})\b(?![:.]\d\d)"#, in: text, caseSensitive: true) {
            let code = match.groups[0]
            guard AirlineDirectory.airline(iata: code) != nil,
                  !isClockSuffix(code: code, at: match.range, in: text),
                  !isAircraftType(match), !isWord(match, in: text) else { continue }
            found.append(Found(code: code, number: match.groups[2], range: match.range))
        }
        // "Delta Air Lines Flight 482", "United flight 1613".
        for match in matches(#"\b([A-Za-z][A-Za-z ]{2,30}?)\s+(?:flight|flt)\.?\s*(?:no\.?|number|#)?\s*0{0,3}([1-9]\d{0,3})\b"#, in: text) {
            guard let airline = AirlineDirectory.airline(namedAtEndOf: match.groups[0]) else { continue }
            guard !found.contains(where: { $0.range.overlaps(match.range) }) else { continue }
            found.append(Found(code: airline.iata, number: match.groups[1], range: match.range))
        }
        return found.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// "10:05 AM 482" must not read as American 482, nor "10:05 PM 1613".
    private static func isClockSuffix(code: String, at range: Range<String.Index>, in text: String) -> Bool {
        guard code == "AM" || code == "PM" else { return false }
        return text[..<range.lowerBound].suffix(3).contains(where: \.isNumber)
    }

    /// "Airbus A320" is not Aegean flight 20, nor "B737" flight 37 of B7.
    private static func isAircraftType(_ match: Match) -> Bool {
        match.groups[1].isEmpty && match.groups[2].count == 2 && ["A2", "A3", "B7", "E1"].contains(match.groups[0])
    }

    /// Airline codes that are also words, in an email written in capitals:
    /// "DEPARTS ON 28 DEC". They count when joined to the number or after the
    /// word "flight".
    private static let words: Set<String> = [
        "AN", "AT", "BE", "BY", "DO", "GO", "HE", "IF", "IN", "IS", "IT", "ME", "MY", "NO", "OF", "ON", "OR", "SO", "TO", "UP", "US", "WE",
    ]

    private static func isWord(_ match: Match, in text: String) -> Bool {
        guard words.contains(match.groups[0]), !match.groups[1].isEmpty else { return false }
        return text[..<match.range.lowerBound].suffix(12)
            .range(of: #"(flight|flt|vol|vuelo)[\s:#]*$"#, options: [.regularExpression, .caseInsensitive]) == nil
    }

    // MARK: - Airports

    /// Capitalised three-letter words that are also airport codes somewhere.
    private static let notAirports: Set<String> = [
        "THE", "AND", "FOR", "YOU", "ALL", "ANY", "ARE", "NOT", "BUT", "OUR", "OUT", "NEW", "NOW", "ONE", "TWO",
        "MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN",
        "JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC",
        "EST", "EDT", "CST", "CDT", "MST", "MDT", "PST", "PDT", "GMT", "UTC", "BST", "CET",
        "DEP", "ARR", "ETA", "ETD", "PNR", "TBA", "TBD", "BAG", "USD", "EUR", "GBP", "CAD", "AUD", "FLT", "VIA",
        "INC", "LLC", "TAX", "FEE", "MRS", "REF", "SMS", "APP", "FAQ", "TSA", "PRE", "AIR", "USA",
    ]

    private static func airports(in text: String) -> [Spot<String>] {
        // Codes in brackets are deliberate: "San Francisco (SFO)".
        let bracketed = matches(#"\(\s*([A-Z]{3})(?:\s*[-,][^)]{0,30})?\s*\)"#, in: text, caseSensitive: true)
            .map { Spot(value: $0.groups[0], range: $0.range) }.filter { isAirport($0.value) }
        if distinct(bracketed).count >= 2 { return bracketed }
        return matches(#"\b([A-Z]{3})\b"#, in: text, caseSensitive: true)
            .map { Spot(value: $0.groups[0], range: $0.range) }
            .filter { !notAirports.contains($0.value) && isAirport($0.value) }
    }

    private static func isAirport(_ code: String) -> Bool { AirportDatabase.shared.airport(iata: code) != nil }

    // MARK: - Dates

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let monthPattern = #"(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?"#

    private static func dates(in text: String, now: Date) -> [Spot<DateComponents>] {
        var found: [(spot: Spot<DateComponents>, hasFullYear: Bool)] = []
        func add(_ match: Match, year: String?, month: Int?, day: String) {
            guard let month, let dayNumber = Int(day), (1...31).contains(dayNumber) else { return }
            let explicit = year.flatMap(Int.init).map { $0 < 100 ? 2000 + $0 : $0 }
            let components = DateComponents(year: explicit ?? likelyYear(month: month, day: dayNumber, now: now),
                                            month: month, day: dayNumber)
            guard !isReceiptDate(match.range, in: text) else { return }
            // The same text can fit two patterns. "Gate 7 Dec 28, 2026" is the
            // 28th because of its year; "28 Dec 26" is too, being read from
            // the left.
            let rivals = found.filter { $0.spot.range.overlaps(match.range) }
            guard !rivals.contains(where: { $0.hasFullYear || $0.spot.range.lowerBound <= match.range.lowerBound }) else { return }
            found.removeAll { $0.spot.range.overlaps(match.range) }
            found.append((Spot(value: components, range: match.range), year?.count == 4))
        }
        func month(_ name: String) -> Int? {
            months.firstIndex(of: String(name.lowercased().prefix(3))).map { $0 + 1 }
        }
        // "Dec 28, 2026", "December 28"
        for m in matches(#"\b"# + monthPattern + #"\s+(\d{1,2})(?:st|nd|rd|th)?\b(?:,?\s+(20\d{2}))?(?!:)"#, in: text) {
            add(m, year: m.optional(2), month: month(m.groups[0]), day: m.groups[1])
        }
        // "28 Dec 2026", "28DEC", "28-Dec-26", but not the end of "7:15 Dec 28".
        for m in matches(#"(?<![:.\d])\b(\d{1,2})(?:st|nd|rd|th)?[\s-]*"# + monthPattern + #"(?:[\s,-]*(20\d{2}|\d{2}(?![:\d])))?\b"#, in: text) {
            add(m, year: m.optional(2), month: month(m.groups[1]), day: m.groups[0])
        }
        // "2026-12-28"
        for m in matches(#"\b(20\d{2})-(\d{2})-(\d{2})"#, in: text) {
            add(m, year: m.groups[0], month: Int(m.groups[1]), day: m.groups[2])
        }
        // "12/28/2026". Day-first where the numbers or the phone's region say so.
        for m in matches(#"\b(\d{1,2})/(\d{1,2})/(20\d{2}|\d{2})\b"#, in: text) {
            guard let a = Int(m.groups[0]), let b = Int(m.groups[1]) else { continue }
            let dayFirst = a > 12 || (b <= 12 && Locale.current.region?.identifier != "US")
            add(m, year: m.groups[2], month: dayFirst ? b : a, day: dayFirst ? m.groups[0] : m.groups[1])
        }
        return found.map(\.spot).filter { (1...12).contains($0.value.month ?? 0) }.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// "Booked on 1 Dec" is not when anyone flies.
    private static func isReceiptDate(_ range: Range<String.Index>, in text: String) -> Bool {
        text[..<range.lowerBound].suffix(24)
            .range(of: #"\b(booked|issued?|purchased?|printed|paid|sent|ordered|created)(\s+(on|date))?[\s:,]*(\w{3,9},?\s+)?$"#,
                   options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The first such date that isn't more than two months gone. Confirmations
    /// are about the future, but people also log a trip they've just taken,
    /// and in January that trip was last year.
    private static func likelyYear(month: Int, day: Int, now: Date) -> Int {
        let calendar = Calendar(identifier: .gregorian)
        let year = calendar.component(.year, from: now)
        return (year - 1...year + 1).first {
            calendar.date(from: DateComponents(year: $0, month: month, day: day))
                .map { $0 >= now.addingTimeInterval(-60 * 86_400) } ?? false
        } ?? year
    }

    // MARK: - Times

    private static func times(in text: String) -> [Spot<Candidate.Clock>] {
        // "8:15 AM", "8:15a.m.", "8:15a", "20:15". Not the "a" of "18:30 at SFO".
        let pattern = #"(?<![\d:])(\d{1,2})[:.](\d{2})(?::\d{2})?(?:\s*([ap])\.?m\b\.?|([ap])\b)?(?![\d%])"#
        return matches(pattern, in: text).compactMap { match in
            guard var hour = Int(match.groups[0]), let minute = Int(match.groups[1]), minute < 60,
                  !isBeforeTheFlight(match.range, in: text) else { return nil }
            if let half = (match.optional(2) ?? match.optional(3))?.lowercased() {
                guard (1...12).contains(hour) else { return nil }
                hour = hour % 12 + (half == "p" ? 12 : 0)
            }
            return hour < 24 ? Spot(value: .init(hour: hour, minute: minute), range: match.range) : nil
        }
    }

    /// "Boarding 7:25" would otherwise be taken for the departure.
    private static func isBeforeTheFlight(_ range: Range<String.Index>, in text: String) -> Bool {
        text[..<range.lowerBound].suffix(28)
            .range(of: #"(boarding|boards|check[\s-]?in|doors?|gate clos\w*|bag drop)(\s+(time|opens?|closes?|begins?|starts?|by|at|from))*[\s:]*$"#,
                   options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: - Text plumbing

    /// Non-breaking spaces and typographic arrows and dashes, which emails are full of.
    private static func normalised(_ text: String) -> String {
        var out = String(text.prefix(40_000))
        for space in ["\u{00A0}", "\u{202F}", "\u{2009}", "\t"] { out = out.replacingOccurrences(of: space, with: " ") }
        for dash in ["\u{2013}", "\u{2014}", "\u{2192}", "\u{2708}"] { out = out.replacingOccurrences(of: dash, with: " - ") }
        return out
    }

    private struct Match {
        var range: Range<String.Index>
        /// Missing optional groups are empty strings.
        var groups: [String]
        func optional(_ index: Int) -> String? { groups[index].isEmpty ? nil : groups[index] }
    }

    private static func matches(_ pattern: String, in text: String, caseSensitive: Bool = false) -> [Match] {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: caseSensitive ? [] : [.caseInsensitive])
        else { return [] }
        return expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { result in
            guard let range = Range(result.range, in: text) else { return nil }
            let groups = (1..<max(result.numberOfRanges, 1)).map { index in
                Range(result.range(at: index), in: text).map { String(text[$0]) } ?? ""
            }
            return Match(range: range, groups: groups)
        }
    }
}
