#if DEBUG
import Foundation

/// A phone without a connection, for tests: `-FDNetwork off`, `refused` or
/// `slow`. With `DL9001` only two things answer: where that aircraft is, and
/// the weather in San Francisco. With `closures` only the FAA answers: Klamath
/// Falls is closed for four more hours, Los Angeles only to small visitors.
/// Maps are Apple's and load as always. Not in the released app.
final class BadNetwork: URLProtocol {
    private static let kind = UserDefaults.standard.string(forKey: "FDNetwork")

    static func start() { if kind != nil { registerClass(BadNetwork.self) } }

    /// For a session of its own, which doesn't see what `start` does.
    static func spoil(_ setup: URLSessionConfiguration) { if kind != nil { setup.protocolClasses = [BadNetwork.self] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    private static func answer(to url: URL) -> String? {
        if kind == "closures", url.host() == "nasstatus.faa.gov" {
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.timeZone = .gmt
            format.dateFormat = "yyMMddHHmm"
            let dates = [-1.0, 4].map { format.string(from: Date(timeIntervalSinceNow: $0 * 3600)) }.joined(separator: "-")
            func airport(_ code: String, _ notice: String) -> String { "<Airport><ARPT>\(code)</ARPT><Reason>!\(code) 12/025 \(code) AD AP CLSD \(notice) \(dates)</Reason></Airport>" }
            return "<AIRPORT_STATUS_INFORMATION><Delay_type><Name>Airport Closures</Name><Airport_Closure_List>" + airport("LMT", "EXC 2HR &#xd;\nPPR 541-555-0100")
                + "</Airport_Closure_List></Delay_type><Delay_type><Name>Airport Closures</Name><Airport_Closure_List>" + airport("LAX", "TO NON SKED TRANSIENT GA ACFT EXC 24HR PPR")
                + airport("LMT", "TO V-22 VTOL") + "</Airport_Closure_List></Delay_type></AIRPORT_STATUS_INFORMATION>"
        }
        guard kind == "DL9001" else { return nil }
        if url.path().hasSuffix("/callsign/DAL9001") {
            return #"{"ac":[{"hex":"a9001f","flight":"DAL9001 ","r":"N9001X","t":"B739","alt_baro":35000,"gs":460,"track":80,"baro_rate":0,"lat":40.9,"lon":-103.0,"seen_pos":1}]}"#
        }
        if url.absoluteString.contains("ids=KSFO") {
            return #"[{"icaoId":"KSFO","temp":37,"wdir":280,"wspd":9,"visib":"10+","fltCat":"VFR"}]"#
        }
        return nil
    }

    override func startLoading() {
        if let url = request.url, let answer = Self.answer(to: url),
           let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(answer.utf8))
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        let error: URLError.Code = switch Self.kind { case "refused": .cannotConnectToHost; case "slow": .timedOut; default: .notConnectedToInternet }
        let wait = Self.kind == "slow" ? request.timeoutInterval : 0
        DispatchQueue.global().asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            client?.urlProtocol(self, didFailWithError: URLError(error))
        }
    }
}
#endif
