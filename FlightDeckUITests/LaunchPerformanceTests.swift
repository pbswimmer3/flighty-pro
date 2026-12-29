import XCTest

/// Launch time, measured the same way for any installed build. Run it against
/// an older build by installing that `.app` first and passing its bundle id.
final class LaunchPerformanceTests: XCTestCase {
    func testColdLaunch() {
        let app = XCUIApplication()
        measure(metrics: [XCTApplicationLaunchMetric()]) { app.launch() }
    }
}
