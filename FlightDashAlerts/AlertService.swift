import UserNotifications

/// iOS runs this with every alert from the live service, before showing it and
/// whether or not the app is open. Asking iOS to start the app itself is only a
/// wish: it did so minutes later, when the person had opened it.
///
/// The alert is always delivered as it came. What it changes besides that is
/// `AlertNews`.
final class AlertService: UNNotificationServiceExtension {
    /// iOS would wait for half a minute. An alert about a gate shouldn't.
    private static let longest: TimeInterval = 8

    private var delivery: Delivery?

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        let delivery = Delivery(content: request.content, handler: contentHandler)
        self.delivery = delivery
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.longest) { delivery.now() }
        Task { @MainActor in
            await AlertNews.take(request.content.userInfo) { AirportDatabase.shared.know($0) }
            delivery.now()
        }
    }

    override func serviceExtensionTimeWillExpire() { delivery?.now() }
}

/// Hands the alert back once, whoever is first.
private final class Delivery: @unchecked Sendable {
    private let content: UNNotificationContent
    private var handler: ((UNNotificationContent) -> Void)?
    private let lock = NSLock()

    init(content: UNNotificationContent, handler: @escaping (UNNotificationContent) -> Void) {
        self.content = content
        self.handler = handler
    }

    func now() {
        let first = lock.withLock { () -> ((UNNotificationContent) -> Void)? in
            defer { handler = nil }
            return handler
        }
        first?(content)
    }
}
