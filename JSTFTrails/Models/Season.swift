import Foundation

/// A ski season running September–June, identified by its starting year.
/// e.g. startYear 2026 = the "2026/2027" season (Sep 2026 – Jun 2027).
struct Season: Identifiable, Hashable, Comparable {
    let startYear: Int

    var id: Int { startYear }
    var label: String { "\(startYear)/\(startYear + 1)" }

    /// The season a date belongs to. Sept–Dec → that year; Jan–Aug → previous year
    /// (July/Aug off-season folds into the season that just ended, so nothing is orphaned).
    static func containing(_ date: Date) -> Season {
        let comps = Calendar.current.dateComponents([.year, .month], from: date)
        let year = comps.year ?? 2025
        let month = comps.month ?? 1
        return Season(startYear: month >= 9 ? year : year - 1)
    }

    static var current: Season { containing(Date()) }

    static func < (lhs: Season, rhs: Season) -> Bool { lhs.startYear < rhs.startYear }
}
