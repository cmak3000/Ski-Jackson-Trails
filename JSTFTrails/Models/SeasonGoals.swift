import Foundation

/// What a season goal can be measured in.
enum GoalKind: String, CaseIterable, Identifiable, Codable {
    case trails, distance, climb, sessions

    var id: String { rawValue }

    var title: String {
        switch self {
        case .trails: return "Trails skied"
        case .distance: return "Distance"
        case .climb: return "Climb"
        case .sessions: return "Days skied"
        }
    }

    var symbol: String {
        switch self {
        case .trails: return "checklist"
        case .distance: return "arrow.triangle.swap"
        case .climb: return "arrow.up.right"
        case .sessions: return "calendar"
        }
    }
}

/// The goals set for one season. Distance and climb are stored in km and meters whatever units
/// the screen shows, like everything else.
struct SeasonGoals: Codable, Equatable {
    var trails: Int?
    var distanceKm: Double?
    var climbMeters: Double?
    var sessions: Int?

    var isEmpty: Bool { trails == nil && distanceKm == nil && climbMeters == nil && sessions == nil }

    func target(for kind: GoalKind) -> Double? {
        switch kind {
        case .trails: return trails.map(Double.init)
        case .distance: return distanceKm
        case .climb: return climbMeters
        case .sessions: return sessions.map(Double.init)
        }
    }

    // MARK: Storage (per season, on this device)

    private static func key(_ season: Season) -> String { "seasonGoals-\(season.startYear)" }

    static func load(for season: Season, defaults: UserDefaults = .standard) -> SeasonGoals {
        defaults.data(forKey: key(season)).flatMap { try? JSONDecoder().decode(SeasonGoals.self, from: $0) }
            ?? SeasonGoals()
    }

    func save(for season: Season, defaults: UserDefaults = .standard) {
        if isEmpty {
            defaults.removeObject(forKey: Self.key(season))
        } else if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.key(season))
        }
    }
}

/// How far along one goal is.
struct GoalProgress: Identifiable, Equatable {
    let kind: GoalKind
    let current: Double
    let target: Double

    var id: GoalKind { kind }
    /// 0...1, for a progress bar.
    var fraction: Double { target > 0 ? min(1, max(0, current / target)) : 0 }
    var isMet: Bool { target > 0 && current >= target }

    /// Progress for every goal that has a target, in a stable order.
    static func all(goals: SeasonGoals, trails: Int, distanceKm: Double,
                    climbMeters: Double, sessions: Int) -> [GoalProgress] {
        let current: [GoalKind: Double] = [
            .trails: Double(trails), .distance: distanceKm,
            .climb: climbMeters, .sessions: Double(sessions),
        ]
        return GoalKind.allCases.compactMap { kind in
            goals.target(for: kind).map { GoalProgress(kind: kind, current: current[kind] ?? 0, target: $0) }
        }
    }
}
