import Foundation
import Observation

/// Imperial (miles, mph, feet) or metric (kilometers, km/h, meters). Everything is stored in one
/// set of units (km, mph, meters); this only changes how numbers are shown.
enum UnitSystem: String, CaseIterable, Identifiable, Sendable {
    case imperial
    case metric

    var id: String { rawValue }

    var label: String {
        switch self {
        case .imperial: return "Miles & feet"
        case .metric: return "Kilometers & meters"
        }
    }

    var distanceUnit: String { self == .imperial ? "mi" : "km" }
    var speedUnit: String { self == .imperial ? "mph" : "km/h" }
    var elevationUnit: String { self == .imperial ? "ft" : "m" }

    // MARK: Conversions (to the displayed unit)

    static let milesPerKm = 0.621371
    static let kmPerMile = 1.609344
    static let feetPerMeter = 3.28084

    func distance(km: Double) -> Double { self == .imperial ? km * Self.milesPerKm : km }
    func distance(miles: Double) -> Double { self == .imperial ? miles : miles * Self.kmPerMile }
    func speed(mph: Double) -> Double { self == .imperial ? mph : mph * Self.kmPerMile }
    func elevation(meters: Double) -> Double { self == .imperial ? meters * Self.feetPerMeter : meters }
    func elevation(feet: Double) -> Double { self == .imperial ? feet : feet / Self.feetPerMeter }

    // MARK: Text

    /// "1.25 mi" / "2.01 km". Pass `withUnit: false` where the unit is shown separately.
    func distanceText(km: Double, decimals: Int = 2, withUnit: Bool = true) -> String {
        number(distance(km: km), decimals, unit: withUnit ? distanceUnit : nil)
    }

    func distanceText(miles: Double, decimals: Int = 1, withUnit: Bool = true) -> String {
        number(distance(miles: miles), decimals, unit: withUnit ? distanceUnit : nil)
    }

    func speedText(mph: Double, decimals: Int = 1, withUnit: Bool = true) -> String {
        number(speed(mph: mph), decimals, unit: withUnit ? speedUnit : nil)
    }

    func elevationText(meters: Double, withUnit: Bool = true) -> String {
        number(elevation(meters: meters), 0, unit: withUnit ? elevationUnit : nil)
    }

    func elevationText(feet: Double) -> String {
        number(elevation(feet: feet), 0, unit: elevationUnit)
    }

    /// Average pace as "12:34 /mi" or "7:48 /km"; nil when there is too little distance to say.
    func paceText(distanceKm: Double, seconds: Double) -> String? {
        let shown = distance(km: distanceKm)
        guard shown >= 0.05, seconds > 0 else { return nil }
        let perUnit = Int((seconds / shown).rounded())
        return String(format: "%d:%02d /%@", perUnit / 60, perUnit % 60, distanceUnit)
    }

    private func number(_ value: Double, _ decimals: Int, unit: String?) -> String {
        let text = String(format: "%.\(decimals)f", value)
        return unit.map { "\(text) \($0)" } ?? text
    }
}

/// The unit choice, remembered between launches. It is `@Observable`, so any view that reads
/// `UnitSettings.shared.system` while building its body redraws when the choice changes.
@MainActor
@Observable
final class UnitSettings {
    static let shared = UnitSettings()

    private static let key = "unitSystem"

    /// Defaults to imperial: the trails are in the United States.
    var system: UnitSystem {
        didSet {
            UserDefaults.standard.set(system.rawValue, forKey: Self.key)
            #if !os(watchOS)
            CloudSettings.mirror?.push(key: Self.key, value: system.rawValue)   // iCloud settings sync (phone only)
            #endif
        }
    }

    private init() {
        system = UserDefaults.standard.string(forKey: Self.key).flatMap(UnitSystem.init) ?? .imperial
    }
}
