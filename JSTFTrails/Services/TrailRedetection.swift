import Foundation
import SwiftData

/// Recomputes which trails saved sessions covered, from their stored GPS tracks, using the
/// current detection rules. Only ever run on request (it rewrites saved data).
@MainActor
enum TrailRedetection {
    struct Result: Equatable {
        var sessionsChecked = 0
        var sessionsChanged = 0
        /// Counted in whole named trails, summed across sessions.
        var trailsAdded = 0
        var trailsRemoved = 0

        var summary: String {
            guard sessionsChanged > 0 else {
                return sessionsChecked == 1
                    ? "No changes. The session already matches the current rules."
                    : "No changes. All \(sessionsChecked) sessions already match the current rules."
            }
            return "Updated \(sessionsChanged) of \(sessionsChecked) session\(sessionsChecked == 1 ? "" : "s"): "
                + "\(trailsRemoved) trail credit\(trailsRemoved == 1 ? "" : "s") removed, "
                + "\(trailsAdded) added."
        }
    }

    /// Sessions with fewer than two recorded fixes are skipped (nothing to recompute from).
    /// Manual trail adjustments (`TrailMark`) are not touched.
    static func run(on sessions: [Session], context: ModelContext) async -> Result {
        var result = Result()
        for session in sessions {
            let points = session.trackPoints
            guard points.count >= 2 else { continue }
            result.sessionsChecked += 1

            let updated = await TrailDataService.shared.detectSkiedTrails(from: points)
            guard Set(updated) != Set(session.trailIDs) else { continue }

            let oldNames = Set(TrailDataService.shared.namedTrails(forSegmentIDs: session.trailIDs).map(\.name))
            let newNames = Set(TrailDataService.shared.namedTrails(forSegmentIDs: updated).map(\.name))
            result.trailsRemoved += oldNames.subtracting(newNames).count
            result.trailsAdded += newNames.subtracting(oldNames).count
            result.sessionsChanged += 1
            session.trailIDs = updated
        }
        try? context.save()
        return result
    }
}
