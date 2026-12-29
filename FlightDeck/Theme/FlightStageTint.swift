import SwiftUI

// Not with the stages themselves: the alert extension has those too, and no
// colours.
extension FlightStage {
    var tint: Color {
        switch self {
        case .cancelled, .diverted:            return Theme.red
        case .gateClosing:                     return Theme.orange
        case .boarding:                        return Theme.green
        case .taxiingIn, .atGate, .arrived:    return Theme.green
        default:                               return Theme.accent
        }
    }
}
