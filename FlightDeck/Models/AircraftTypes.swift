import Foundation

/// The type code an aircraft broadcasts ("B738"), as a name people know.
/// Airliners likely to carry passengers in the US and beyond; an unknown code
/// is shown as it came.
enum AircraftTypes {
    static func name(for code: String?) -> String? {
        guard let code = code?.trimmingCharacters(in: .whitespaces).uppercased(), !code.isEmpty else { return nil }
        return names[code] ?? code
    }

    private static let names: [String: String] = [
        "A19N": "Airbus A319neo", "A20N": "Airbus A320neo", "A21N": "Airbus A321neo",
        "A318": "Airbus A318", "A319": "Airbus A319", "A320": "Airbus A320", "A321": "Airbus A321",
        "A332": "Airbus A330-200", "A333": "Airbus A330-300", "A338": "Airbus A330-800", "A339": "Airbus A330-900",
        "A343": "Airbus A340-300", "A346": "Airbus A340-600",
        "A359": "Airbus A350-900", "A35K": "Airbus A350-1000", "A388": "Airbus A380-800",
        "BCS1": "Airbus A220-100", "BCS3": "Airbus A220-300",
        "B37M": "Boeing 737 MAX 7", "B38M": "Boeing 737 MAX 8", "B39M": "Boeing 737 MAX 9", "B3XM": "Boeing 737 MAX 10",
        "B712": "Boeing 717-200", "B737": "Boeing 737-700", "B738": "Boeing 737-800", "B739": "Boeing 737-900",
        "B744": "Boeing 747-400", "B748": "Boeing 747-8", "B752": "Boeing 757-200", "B753": "Boeing 757-300",
        "B762": "Boeing 767-200", "B763": "Boeing 767-300", "B764": "Boeing 767-400",
        "B772": "Boeing 777-200", "B77L": "Boeing 777-200LR", "B77W": "Boeing 777-300ER",
        "B788": "Boeing 787-8", "B789": "Boeing 787-9", "B78X": "Boeing 787-10",
        "CRJ2": "CRJ-200", "CRJ7": "CRJ-700", "CRJ9": "CRJ-900", "CRJX": "CRJ-1000",
        "E135": "Embraer E135", "E145": "Embraer E145", "E45X": "Embraer E145XR",
        "E170": "Embraer E170", "E75S": "Embraer E175", "E75L": "Embraer E175",
        "E190": "Embraer E190", "E195": "Embraer E195", "E290": "Embraer E190-E2", "E295": "Embraer E195-E2",
        "DH8D": "Dash 8-400", "AT72": "ATR 72", "AT76": "ATR 72-600",
    ]
}
