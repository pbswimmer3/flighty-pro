import EventKit
import Foundation
import PDFKit
import UIKit
import Vision

/// Reads flights out of the things people already have: a boarding pass, a
/// photo of one, a Wallet file, a calendar, an email. Everything happens on the
/// device. Names, confirmation codes and frequent-flyer numbers are in many of
/// these, and none of it is kept.
enum FlightImporter {

    enum Problem: LocalizedError {
        case nothingFound
        case unreadableFile
        case noCalendarAccess

        var errorDescription: String? {
            switch self {
            case .nothingFound:
                return "No flight found in there. Try another way, or type it in."
            case .unreadableFile:
                return "That file couldn't be read. Wallet passes (.pkpass), calendar files (.ics), PDFs and text files work."
            case .noCalendarAccess:
                return "Flight Dash can't see your calendar. You can allow it in iOS Settings, or paste the confirmation instead."
            }
        }
    }

    // MARK: - Boarding pass barcode

    static func drafts(fromBarcode payload: String, now: Date = .now) -> [FlightDraft] {
        BoardingPassParser.legs(from: payload).map { leg in
            var draft = FlightDraft(airlineCode: leg.airlineCode, flightNumber: leg.flightNumber,
                                    originIATA: leg.originIATA, destinationIATA: leg.destinationIATA,
                                    seat: leg.seat ?? "", source: .boardingPass)
            if let dayOfYear = leg.dayOfYear {
                let calendar = FlightDraft.calendar(at: leg.originIATA)
                draft.day = BoardingPassParser.date(dayOfYear: dayOfYear, near: now, calendar: calendar)
                    .map { calendar.dateComponents([.year, .month, .day], from: $0) }
            }
            return draft
        }
    }

    // MARK: - Photo or screenshot

    /// The barcode first, because it is exact. The printed text second, which
    /// also covers a screenshot of a confirmation.
    static func drafts(fromImage image: UIImage) async throws -> [FlightDraft] {
        guard let cgImage = image.cgImage else { throw Problem.unreadableFile }
        return try await Task.detached(priority: .userInitiated) {
            let barcodes = VNDetectBarcodesRequest()
            barcodes.symbologies = [.pdf417, .aztec, .qr, .dataMatrix]
            let text = VNRecognizeTextRequest()
            text.recognitionLevel = .accurate
            text.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation(of: image))
            try handler.perform([barcodes])
            let fromBarcode = (barcodes.results ?? []).compactMap(\.payloadStringValue).flatMap { drafts(fromBarcode: $0) }
            if !fromBarcode.isEmpty { return fromBarcode }
            try handler.perform([text])
            let lines = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return try drafts(fromText: lines.joined(separator: "\n"), source: .pastedText)
        }.value
    }

    private static func orientation(of image: UIImage) -> CGImagePropertyOrientation {
        switch image.imageOrientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }

    // MARK: - Text

    static func drafts(fromText text: String, source: FlightSource, now: Date = .now) throws -> [FlightDraft] {
        let found = ItineraryParser.flights(in: text, now: now).map { FlightDraft($0, source: source) }
        guard !found.isEmpty else { throw Problem.nothingFound }
        return found
    }

    // MARK: - Files

    static func drafts(fromFile url: URL) throws -> [FlightDraft] {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // Nothing that holds a flight is anywhere near this big.
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 25_000_000 { throw Problem.unreadableFile }
        guard let data = try? Data(contentsOf: url) else { throw Problem.unreadableFile }

        switch url.pathExtension.lowercased() {
        case "pkpass": return try drafts(fromPass: data)
        case "ics": return try drafts(fromCalendarFile: String(decoding: data, as: UTF8.self))
        case "pdf":
            guard let text = PDFDocument(data: data)?.string else { throw Problem.unreadableFile }
            return try drafts(fromText: text, source: .pastedText)
        default:
            guard let text = String(data: data, encoding: .utf8) else { throw Problem.unreadableFile }
            return try drafts(fromText: text, source: .pastedText)
        }
    }

    /// A Wallet pass is a ZIP holding `pass.json`. Newer passes spell the
    /// flight out; all of them carry the barcode.
    static func drafts(fromPass data: Data, now: Date = .now) throws -> [FlightDraft] {
        guard let json = ZipReader.entry(named: "pass.json", in: data),
              let pass = try? JSONSerialization.jsonObject(with: json) as? [String: Any]
        else { throw Problem.unreadableFile }

        let codes = (pass["barcodes"] as? [[String: Any]] ?? []) + [pass["barcode"] as? [String: Any]].compactMap { $0 }
        var found = codes.compactMap { $0["message"] as? String }.lazy.map { drafts(fromBarcode: $0, now: now) }
            .first { !$0.isEmpty } ?? []

        let facts = pass["semantics"] as? [String: Any] ?? [:]
        if found.isEmpty, let code = facts["airlineCode"] as? String,
           let number = (facts["flightNumber"] as? NSNumber)?.stringValue ?? facts["flightNumber"] as? String {
            found = [FlightDraft(airlineCode: code, flightNumber: number,
                                 originIATA: facts["departureAirportCode"] as? String ?? "",
                                 destinationIATA: facts["destinationAirportCode"] as? String ?? "",
                                 source: .boardingPass)]
        }
        guard !found.isEmpty else { throw Problem.nothingFound }

        // Times on the pass belong to a pass with one flight on it.
        if found.count == 1 {
            func instant(_ key: String) -> Date? { (facts[key] as? String).flatMap(isoDate) }
            if let leaves = instant("originalDepartureDate") ?? instant("currentDepartureDate") {
                let parts = FlightDraft.calendar(at: found[0].originIATA)
                    .dateComponents([.year, .month, .day, .hour, .minute], from: leaves)
                found[0].day = DateComponents(year: parts.year, month: parts.month, day: parts.day)
                found[0].departure = .init(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
            }
            if let lands = instant("originalArrivalDate") ?? instant("currentArrivalDate") {
                let parts = FlightDraft.calendar(at: found[0].destinationIATA).dateComponents([.hour, .minute], from: lands)
                found[0].arrival = .init(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
            }
            if let gate = facts["departureGate"] as? String { found[0].gate = gate }
            if let terminal = facts["departureTerminal"] as? String { found[0].terminal = terminal }
        }
        return found
    }

    static func isoDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions.insert(.withFractionalSeconds)
        if let date = formatter.date(from: text) { return date }
        // Passes are allowed to leave the seconds out: "2026-12-28T08:15-08:00".
        let short = DateFormatter()
        short.locale = Locale(identifier: "en_US_POSIX")
        short.dateFormat = "yyyy-MM-dd'T'HH:mmXXXXX"
        return short.date(from: text)
    }

    // MARK: - Calendar

    /// One event, from the calendar or from an .ics file.
    struct Event {
        var title: String
        var location: String
        var notes: String
        var start: Date
        var end: Date
        /// An all-day event says nothing about when the flight leaves.
        var isAllDay: Bool
    }

    /// An event's own start and end beat anything read out of its text: they
    /// are real instants, with a time zone.
    static func drafts(from event: Event, now: Date = .now) -> [FlightDraft] {
        let text = [event.title, event.location, event.notes].joined(separator: "\n")
        let found = ItineraryParser.flights(in: text, now: now).map { FlightDraft($0, source: .calendar) }
        guard found.count == 1, !event.isAllDay else {
            // Several flights in one event is a trip summary. Its start is the
            // trip's, not each flight's.
            return found
        }
        var draft = found[0]
        // The event is the flight only if it is about as long as one.
        guard (30 * 60)...(20 * 3600) ~= event.end.timeIntervalSince(event.start) else { return found }
        draft.fillGaps(from: OnTimeHistory.shared.flights(airline: draft.airlineCode, number: draft.flightNumber))
        guard draft.originIATA.count == 3, draft.destinationIATA.count == 3 else { return found }
        let leaves = FlightDraft.calendar(at: draft.originIATA)
            .dateComponents([.year, .month, .day, .hour, .minute], from: event.start)
        let lands = FlightDraft.calendar(at: draft.destinationIATA).dateComponents([.hour, .minute], from: event.end)
        draft.day = DateComponents(year: leaves.year, month: leaves.month, day: leaves.day)
        draft.departure = .init(hour: leaves.hour ?? 0, minute: leaves.minute ?? 0)
        draft.arrival = .init(hour: lands.hour ?? 0, minute: lands.minute ?? 0)
        return [draft]
    }

    static func draftsFromCalendar(now: Date = .now) async throws -> [FlightDraft] {
        let events = EKEventStore()
        guard (try? await events.requestFullAccessToEvents()) == true else { throw Problem.noCalendarAccess }
        let predicate = events.predicateForEvents(withStart: now.addingTimeInterval(-60 * 86_400),
                                                  end: now.addingTimeInterval(365 * 86_400), calendars: nil)
        let found = events.events(matching: predicate).flatMap { event in
            drafts(from: Event(title: event.title ?? "", location: event.location ?? "", notes: event.notes ?? "",
                               start: event.startDate, end: event.endDate, isAllDay: event.isAllDay), now: now)
        }
        guard !found.isEmpty else { throw Problem.nothingFound }
        return unique(found)
    }

    static func drafts(fromCalendarFile text: String, now: Date = .now) throws -> [FlightDraft] {
        let found = CalendarFile.events(in: text).flatMap { drafts(from: $0, now: now) }
        if !found.isEmpty { return unique(found) }
        return try drafts(fromText: text, source: .calendar, now: now)
    }

    /// The same flight is often in two calendars: the airline's and Gmail's.
    static func unique(_ drafts: [FlightDraft]) -> [FlightDraft] {
        drafts.reduce(into: []) { kept, draft in
            let same = kept.firstIndex {
                $0.airlineCode == draft.airlineCode && $0.flightNumber == draft.flightNumber && $0.day == draft.day
                    && ($0.originIATA == draft.originIATA || $0.originIATA.isEmpty || draft.originIATA.isEmpty)
            }
            guard let same else { kept.append(draft); return }
            if !kept[same].isComplete, draft.isComplete { kept[same] = draft }
        }
    }
}

/// Just enough of the iCalendar format to read an airline's .ics attachment.
enum CalendarFile {
    static func events(in text: String) -> [FlightImporter.Event] {
        // Long lines are folded: a line break followed by a space continues.
        let unfolded = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n ", with: "").replacingOccurrences(of: "\n\t", with: "")
        var events: [FlightImporter.Event] = []
        var fields: [String: (parameters: String, value: String)]?
        for line in unfolded.split(separator: "\n") {
            if line == "BEGIN:VEVENT" { fields = [:]; continue }
            if line == "END:VEVENT" {
                if let fields, let event = event(from: fields) { events.append(event) }
                fields = nil
                continue
            }
            guard fields != nil, let colon = line.firstIndex(of: ":") else { continue }
            let head = line[..<colon].split(separator: ";", maxSplits: 1)
            guard let name = head.first else { continue }
            fields?[name.uppercased()] = (head.count > 1 ? String(head[1]) : "", String(line[line.index(after: colon)...]))
        }
        return events
    }

    private static func event(from fields: [String: (parameters: String, value: String)]) -> FlightImporter.Event? {
        guard let start = fields["DTSTART"], let startDate = date(start) else { return nil }
        func text(_ name: String) -> String {
            (fields[name]?.value ?? "").replacingOccurrences(of: "\\n", with: "\n")
                .replacingOccurrences(of: "\\,", with: ",").replacingOccurrences(of: "\\;", with: ";")
        }
        return .init(title: text("SUMMARY"), location: text("LOCATION"), notes: text("DESCRIPTION"),
                     start: startDate, end: fields["DTEND"].flatMap(date) ?? startDate,
                     isAllDay: start.value.count == 8)
    }

    /// "20261228T161500Z", or a local time with "TZID=America/New_York".
    private static func date(_ field: (parameters: String, value: String)) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let isUTC = field.value.hasSuffix("Z")
        let zone = field.parameters.components(separatedBy: ";").first { $0.hasPrefix("TZID=") }?
            .dropFirst(5).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        formatter.timeZone = isUTC ? TimeZone(identifier: "UTC") : zone.flatMap(TimeZone.init(identifier:)) ?? .current
        formatter.dateFormat = field.value.count == 8 ? "yyyyMMdd" : isUTC ? "yyyyMMdd'T'HHmmss'Z'" : "yyyyMMdd'T'HHmmss"
        return formatter.date(from: field.value)
    }
}
