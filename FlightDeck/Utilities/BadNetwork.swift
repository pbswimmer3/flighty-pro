#if DEBUG
import Foundation

/// A phone without a connection, for tests: `-FDNetwork off`, `refused` or
/// `slow`. Maps are Apple's and load as always. Not in the released app.
final class BadNetwork: URLProtocol {
    private static let kind = UserDefaults.standard.string(forKey: "FDNetwork")

    static func start() { if kind != nil { registerClass(BadNetwork.self) } }

    /// For a session of its own, which doesn't see what `start` does.
    static func spoil(_ setup: URLSessionConfiguration) { if kind != nil { setup.protocolClasses = [BadNetwork.self] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let error: URLError.Code = switch Self.kind { case "refused": .cannotConnectToHost; case "slow": .timedOut; default: .notConnectedToInternet }
        let wait = Self.kind == "slow" ? request.timeoutInterval : 0
        DispatchQueue.global().asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            client?.urlProtocol(self, didFailWithError: URLError(error))
        }
    }
}
#endif
