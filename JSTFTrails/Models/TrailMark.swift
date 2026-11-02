import Foundation
import SwiftData

/// A manual adjustment to a trail's "times skied" count for a given season.
/// The displayed count is auto-detected sessions + this manual delta (which may
/// be negative to cancel out an auto-detected session).
@Model
final class TrailMark {
    var trailName: String
    var seasonStartYear: Int
    var manualCount: Int
    /// Trail removed from this season (e.g. not open to ski that winter).
    var excluded: Bool

    init(trailName: String, seasonStartYear: Int, manualCount: Int = 0, excluded: Bool = false) {
        self.trailName = trailName
        self.seasonStartYear = seasonStartYear
        self.manualCount = manualCount
        self.excluded = excluded
    }
}
