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

        var results: [Candidate] = []
        for (index, found) in numbers.enumerated() {
            // A flight's details run from its number to the next one. What
            // comes before the first number (a heading, "Tue 5 Jan") belongs to
            // whichever flight has no date of its own.
            let start = found.range.lowerBound
            let end = index + 1 < numbers.count ? numbers[index + 1].range.lowerBound : text.endIndex
            let after = String(text[start..<end])
            let previousEnd = index == 0 ? text.startIndex : numbers[index - 1].range.upperBound
            let before = String(text[previousEnd..<start].suffix(160))

            var candidate = Candidate(airlineCode: found.code, flightNumber: found.number)
            let detail = String(text[found.range.upperBound..<end])
            var route = airports(in: detail)
            if route.count < 2 { route = airports(in: before) + route }
            if route.count >= 2 {
                candidate.originIATA = route[0]
                candidate.destinationIATA = route[1]
            }

            candidate.day = day(in: after, now: now) ?? lastDay(in: before, now: now) ?? results.last?.day

            var clocks = times(in: detail)
            if clocks.count < 2 { clocks = Array(times(in: before).suffix(2 - clocks.count)) + clocks }
            candidate.departure = clocks.first
            candidate.arrival = clocks.count > 1 ? clocks[1] : nil
            candidate.seat = firstMatch(#"\bseats?:?\s*(\d{1,2}[A-K])\b"#, in: detail)?.uppercased()

            if !results.contains(where: { $0.id == candidate.id }) {
                results.append(candidate)
            } else if let same = results.firstIndex(where: { $0.id == candidate.id }), !results[same].isComplete,
                      candidate.isComplete {
                results[same] = candidate
            }
        }
        return merged(results)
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
        for match in matches(#"\b([A-Z][A-Z0-9]|[0-9][A-Z])\s?-?0{0,3}([1-9]\d{0,3})\b"#, in: text, caseSensitive: true) {
            let code = match.groups[0]
            guard AirlineDirectory.airline(iata: code) != nil,
                  !isClockSuffix(code: code, at: match.range, in: text) else { continue }
            found.append(Found(code: code, number: match.groups[1], range: match.range))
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

    // MARK: - Airports

    /// Capitalised three-letter words that are also airport codes somewhere.
    private static let notAirports: Set<String> = [
        "THE", "AND", "FOR", "YOU", "ALL", "ANY", "ARE", "NOT", "BUT", "OUR", "OUT", "NEW", "NOW", "ONE", "TWO",
        "MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN",
        "JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC",
        "EST", "EDT", "CST", "CDT", "MST", "MDT", "PST", "PDT", "GMT", "UTC", "BST", "CET",
        "DEP", "ARR", "ETA", "ETD", "PNR", "TBA", "TBD", "BAG", "USD", "EUR", "GBP", "CAD", "AUD", "FLT", "VIA",
        "INC", "LLC", "TAX", "FEE", "MRS", "REF", "SMS", "APP", "FAQ", "TSA", "PRE", "AIR",
    ]

    private static func airports(in text: String) -> [String] {
        // Codes in brackets are deliberate: "San Francisco (SFO)".
        let bracketed = matches(#"\(\s*([A-Z]{3})(?:\s*[-,][^)]{0,30})?\s*\)"#, in: text, caseSensitive: true)
            .map(\.groups[0]).filter(isAirport)
        if uniqued(bracketed).count >= 2 { return uniqued(bracketed) }
        let bare = matches(#"\b([A-Z]{3})\b"#, in: text, caseSensitive: true)
            .map(\.groups[0]).filter { !notAirports.contains($0) && isAirport($0) }
        return uniqued(bare)
    }

    private static func isAirport(_ code: String) -> Bool { AirportDatabase.shared.airport(iata: code) != nil }

    private static func uniqued(_ codes: [String]) -> [String] {
        codes.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    // MARK: - Dates

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let monthPattern = #"(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?"#

    private struct DatedMatch { var day: DateComponents; var position: String.Index }

    private static func dates(in text: String, now: Date) -> [DatedMatch] {
        var found: [DatedMatch] = []
        func add(_ match: Match, year: String?, month: Int?, day: String) {
            guard let month, let dayNumber = Int(day), (1...31).contains(dayNumber) else { return }
            let explicit = year.flatMap(Int.init).map { $0 < 100 ? 2000 + $0 : $0 }
            let components = DateComponents(year: explicit ?? likelyYear(month: month, day: dayNumber, now: now),
                                            month: month, day: dayNumber)
            found.append(DatedMatch(day: components, position: match.range.lowerBound))
        }
        func month(_ name: String) -> Int? {
            months.firstIndex(of: String(name.lowercased().prefix(3))).map { $0 + 1 }
        }
        // "Dec 28, 2026", "December 28"
        for m in matches(#"\b"# + monthPattern + #"\s+(\d{1,2})(?:st|nd|rd|th)?\b(?:,?\s+(20\d{2}))?(?!:)"#, in: text) {
            add(m, year: m.optional(2), month: month(m.groups[0]), day: m.groups[1])
        }
        // "28 Dec 2026", "28DEC", "28-Dec-26"
        for m in matches(#"\b(\d{1,2})(?:st|nd|rd|th)?[\s-]*"# + monthPattern + #"(?:[\s,-]*(20\d{2}|\d{2}(?![:\d])))?\b"#, in: text) {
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
        return found.filter { (1...12).contains($0.day.month ?? 0) }.sorted { $0.position < $1.position }
    }

    private static func day(in text: String, now: Date) -> DateComponents? { dates(in: text, now: now).first?.day }
    private static func lastDay(in text: String, now: Date) -> DateComponents? { dates(in: text, now: now).last?.day }

    /// Confirmations are about the future: take the next such date, allowing a
    /// couple of months back for people logging a trip they've just taken.
    private static func likelyYear(month: Int, day: Int, now: Date) -> Int {
        let calendar = Calendar(identifier: .gregorian)
        let year = calendar.component(.year, from: now)
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return year }
        return date < now.addingTimeInterval(-60 * 86_400) ? year + 1 : year
    }

    // MARK: - Times

    private static func times(in text: String) -> [Candidate.Clock] {
        matches(#"(?<![\d:])(\d{1,2})[:.](\d{2})(?::\d{2})?\s*([ap])?\.?(?:m\b\.?)?(?![\d%])"#, in: text).compactMap { match in
            guard var hour = Int(match.groups[0]), let minute = Int(match.groups[1]), minute < 60 else { return nil }
            if let half = match.optional(2)?.lowercased() {
                guard (1...12).contains(hour) else { return nil }
                hour = hour % 12 + (half == "p" ? 12 : 0)
            }
            return hour < 24 ? Candidate.Clock(hour: hour, minute: minute) : nil
        }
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

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        matches(pattern, in: text).first?.groups.first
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
