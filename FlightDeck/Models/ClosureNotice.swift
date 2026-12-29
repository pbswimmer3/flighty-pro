import Foundation

/// What the FAA's notice about a closed airport says: whom it keeps out, and when.
///
/// Many only keep out visitors in small planes, or one type of aircraft, at an airport that is
/// open: "!LAX 05/277 LAX AD AP CLSD TO NON SKED TRANSIENT GA ACFT EXC 24HR PPR … 2605271826-2705281600".
/// Others hold at certain hours: "… CLSD MON-FRI 0330-1430 2612010330-2612311430".
/// Whatever can't be read counts as closed to everyone, all the time, and isn't told as a fact.
struct ClosureNotice: Hashable {
    /// Whether airlines are kept out too.
    private(set) var stopsAirlines = true
    /// The days and hours in the FAA's words, in UTC. `nil` if it holds all the time.
    private(set) var schedule: String?
    /// Whether all of its times could be read.
    private(set) var isClear = false

    private var dates: Range<Date>?
    /// An estimated end is no end: the notice holds until it is taken back.
    private var endIsEstimated = false
    /// What `schedule` means. Empty if it holds all the time, or can't be read.
    private var times: [Times] = []

    /// Minutes after midnight, on days counted from Monday, 0. From 22:00 to 04:00 ends the day after.
    private struct Times: Hashable {
        var days: Set<Int>
        var from = 0
        var to = 24 * 60
    }

    init(_ reason: String?) {
        // The feed breaks lines in the middle of a notice.
        let text = (reason ?? "").split { $0.isWhitespace || $0 == "," }.joined(separator: " ").uppercased()
            .replacingOccurrences(of: " - ", with: "-")
        if let who = text.firstMatch(of: #/\bCLSD TO (.+)/#)?.1 {
            stopsAirlines = who.prefixMatch(of: #/(ALL (ACFT|OPS|TFC)|(ALL )?(SKED )?(AIR CARRIER|ACR))\b/#) != nil
        }
        if text.contains(#/\bEXC (SKED|AIR CARRIER|ACR)\b/#) { stopsAirlines = false }

        // The feed's own Start and Reopen name no year: LAX's look a day apart, and are a year and a day.
        guard let when = text.matches(of: #/\b(\d{10})-(\d{10}|PERM)(EST)?\b/#).last,
              let start = Self.date(when.1),
              let end = when.2 == "PERM" ? Date.distantFuture : Self.date(when.2), start < end else { return }
        dates = start..<end
        endIsEstimated = when.3 != nil

        // Not before "CLSD": SAT is San Antonio, and SUN is in Idaho.
        guard let closed = text.range(of: "CLSD "), closed.upperBound <= when.range.lowerBound else { return }
        let words = text[closed.upperBound..<when.range.lowerBound].split(separator: " ")
        guard var first = words.firstIndex(where: Self.isAboutTime) else { isClear = true; return }
        // "EXC SAT SUN" is the other way round, and not read.
        if first > 0, words[first - 1] == "EXC" { first -= 1 }
        schedule = words[first...].joined(separator: " ")
        guard let times = Self.times(words[first...]) else { return }
        self.times = times
        isClear = true
    }

    func holds(at time: Date, now: Date = .now) -> Bool {
        if let dates, !dates.contains(time) {
            guard endIsEstimated, dates.upperBound <= now, time >= dates.lowerBound else { return false }
        }
        let minutes = Int(time.timeIntervalSince1970 / 60), minute = minutes % (24 * 60)
        // 1 January 1970 was a Thursday.
        let today = (minutes / (24 * 60) + 3) % 7, yesterday = (today + 6) % 7
        return times.isEmpty || times.contains {
            if $0.from < $0.to { return $0.days.contains(today) && minute >= $0.from && minute < $0.to }
            return $0.days.contains(today) && minute >= $0.from || $0.days.contains(yesterday) && minute < $0.to
        }
    }

    // MARK: - Reading

    /// Whether a word may belong to a schedule, readable or not.
    private static func isAboutTime(_ word: Substring) -> Bool {
        let parts = word.split { $0 == "-" || $0 == "/" }
        return !parts.isEmpty && parts.allSatisfy {
            $0.wholeMatch(of: #/\d{4}Z?|SR|SS|SUNRISE|SUNSET|DLY|DAILY|NIGHTLY|NGTLY|WE?E?KLY|WE?E?K(DAY|END)S?|HOL(IDAY)?S?|(MON|TUE|WED|THU|FRI|SAT|SUN)(S|NES|RS?|UR)?(DAYS?)?/#) != nil
        }
    }

    /// "MON WED 0900-1300 SAT-SUN 2200-0400". `nil` for anything put another way.
    private static func times(_ words: ArraySlice<Substring>) -> [Times]? {
        var times: [Times] = [], days: Set<Int> = [], daysAreUsed = false
        for word in words {
            if let hours = word.wholeMatch(of: #/(\d{4})-(\d{4})/#) {
                guard let from = minutes(hours.1), from < 24 * 60, let to = minutes(hours.2) else { return nil }
                times.append(Times(days: days.isEmpty ? Set(0..<7) : days, from: from, to: to))
                daysAreUsed = true
            } else if let more = Self.days(word) {
                // Hours come after their days, or without any.
                if !times.isEmpty, days.isEmpty { return nil }
                days = daysAreUsed ? more : days.union(more)
                daysAreUsed = false
            } else {
                return nil
            }
        }
        if !daysAreUsed {
            guard times.isEmpty else { return nil }
            times = [Times(days: days)]
        }
        return times
    }

    /// "SAT", "DLY" or "FRI-MON", which goes on over the weekend.
    private static func days(_ word: Substring) -> Set<Int>? {
        if word == "DLY" || word == "DAILY" { return Set(0..<7) }
        let names: [Substring] = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]
        let ends = word.split(separator: "-", omittingEmptySubsequences: false)
        guard ends.count <= 2, let first = names.firstIndex(of: ends[0]), let last = names.firstIndex(of: ends[ends.count - 1]) else { return nil }
        return Set((0...(last - first + 7) % 7).map { (first + $0) % 7 })
    }

    private static func minutes(_ text: Substring) -> Int? {
        guard let number = Int(text) else { return nil }
        if number == 2359 || number == 2400 { return 24 * 60 }
        return number / 100 < 24 && number % 100 < 60 ? number / 100 * 60 + number % 100 : nil
    }

    /// "2612251700", in UTC.
    private static func date(_ text: Substring) -> Date? {
        let digits = text.compactMap(\.wholeNumberValue)
        func pair(_ n: Int) -> Int { digits[2 * n] * 10 + digits[2 * n + 1] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = DateComponents(year: 2000 + pair(0), month: pair(1), day: pair(2), hour: pair(3), minute: pair(4))
        return parts.isValidDate(in: calendar) ? calendar.date(from: parts) : nil
    }
}
