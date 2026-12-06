import Foundation
import SwiftData
import WatchConnectivity

/// Sends sessions to Strava: one at a time from a session's summary, or automatically after each ski
/// when that setting is on.
@MainActor
enum StravaSessionUpload {
    static let autoUploadKey = "stravaAutoUpload"
    /// When automatic upload was switched on. Only sessions from then on are sent, not the whole history.
    static let autoUploadSinceKey = "stravaAutoUploadSince"

    /// How long a fresh iPhone recording waits for the Watch's copy of the same ski (with heart rate),
    /// which replaces it when it arrives.
    static let watchCopyWait: TimeInterval = 5 * 60

    /// Sessions being uploaded right now, so two triggers can't send the same one twice.
    private static var inFlight: Set<UUID> = []
    /// Sessions Strava rejected since launch; automatic upload doesn't retry them until the next launch.
    private static var rejected: Set<UUID> = []

    /// Uploads one session and stores the new activity's id on it. A session Strava already has is
    /// linked to the existing activity instead.
    static func upload(_ session: Session, in context: ModelContext, client: StravaClient = .shared) async throws {
        guard session.stravaActivityID == nil, !inFlight.contains(session.id) else { return }
        let points = session.trackPoints
        guard points.count >= 2 else { return }
        inFlight.insert(session.id)
        defer { inFlight.remove(session.id) }

        let trailNames = TrailDataService.shared.skiedTrails(forSegmentIDs: session.trailIDs).map(\.name)
        var description = "Recorded with Ski Jackson Trails."
        if !trailNames.isEmpty { description = "Trails: \(trailNames.joined(separator: ", ")). " + description }
        let gpx = SessionGPXFile(date: session.date, points: points)

        let activityID: Int
        do {
            activityID = try await client.upload(
                gpx: Data(gpx.xml.utf8), name: session.customName ?? "Ski session",
                description: description, externalID: session.id.uuidString)
        } catch StravaError.duplicate(let existing?) {
            activityID = existing
        }
        // The session may have been replaced (by the Watch's copy) while uploading.
        guard !session.isDeleted else { return }
        session.stravaActivityID = activityID
        try? context.save()
    }

    /// With automatic upload on, sends every session since it was switched on that isn't on Strava yet.
    /// Called after a session is saved and whenever the app opens, so a ski that ended without signal
    /// goes up later.
    static func uploadPending(in context: ModelContext, client: StravaClient = .shared) async {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: autoUploadKey), client.isConnected,
              let since = defaults.object(forKey: autoUploadSinceKey) as? Date else { return }
        let descriptor = FetchDescriptor<Session>(
            predicate: #Predicate { $0.date >= since && $0.stravaActivityID == nil },
            sortBy: [SortDescriptor(\.date)])
        guard let pending = try? context.fetch(descriptor) else { return }

        let watchMayRecord = defaults.object(forKey: "alsoRecordOnWatch") as? Bool ?? true
            && WCSession.isSupported() && WCSession.default.isPaired && WCSession.default.isWatchAppInstalled
        for session in pending where !rejected.contains(session.id) {
            if waitsForWatchCopy(lastPointAt: session.trackPoints.last?.timestamp,
                                 hasHeartRate: session.avgHeartRate != nil,
                                 watchMayRecord: watchMayRecord) { continue }
            do {
                try await upload(session, in: context, client: client)
            } catch StravaError.notConnected {
                return
            } catch StravaError.uploadFailed, StravaError.duplicate {
                rejected.insert(session.id)
            } catch {
                continue   // no signal and the like: tried again next time
            }
        }
    }

    /// True for an iPhone recording (no heart rate) that ended moments ago while a Watch may have
    /// recorded the same ski: its copy is better and is about to replace this one.
    nonisolated static func waitsForWatchCopy(lastPointAt: Date?, hasHeartRate: Bool, watchMayRecord: Bool,
                                              now: Date = Date()) -> Bool {
        guard watchMayRecord, !hasHeartRate, let lastPointAt else { return false }
        return now.timeIntervalSince(lastPointAt) < watchCopyWait
    }
}
