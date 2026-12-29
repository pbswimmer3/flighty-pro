import SwiftUI
import WidgetKit

@main
struct FlightDashWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NextFlightWidget()
        FlightLiveActivity()
    }
}
