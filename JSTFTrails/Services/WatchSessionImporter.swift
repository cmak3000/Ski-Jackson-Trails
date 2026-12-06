import Foundation
import SwiftData

/// Turns sessions recorded on the Watch into saved `Session`s on the phone.
///
/// Received files are first parked in an inbox folder (the system deletes the delivered file as
/// soon as the delegate returns), then imported whenever the app is ready — at launch, when it
/// returns to the foreground, or when a new file arrives. Nothing is deleted until its session
/// is safely saved, and files that can't be read are kept aside rather than thrown away.
enum WatchSessionImporter {
    static var defaultInbox: URL {
        URL.applicationSupportDirectory.appending(path: "WatchInbox", directoryHint: .isDirectory)
    }

    static let unreadableFolderName = "unreadable"

    /// Copies a file delivered by WatchConnectivity into the inbox. Call this synchronously from
    /// the delegate callback — the original is removed when the callback returns.
    static func stash(receivedFile url: URL, inbox: URL = defaultInbox) throws {
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        // A unique name, so two deliveries of the same file can't clobber each other.
        let destination = inbox.appending(path: "\(UUID().uuidString).json")
        try FileManager.default.copyItem(at: url, to: destination)
    }

    /// Imports every pending file. Returns the newly saved sessions, oldest first.
    @MainActor
    static func importPending(into context: ModelContext, inbox: URL = defaultInbox) async -> [Session] {
        let fileManager = FileManager.default
        guard let files = try? fileManager.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil)
            .filter({ $0.pathExtension == "json" })
        else { return [] }

        var payloads: [(file: URL, payload: WatchSessionPayload)] = []
        for file in files {
            if let data = try? Data(contentsOf: file),
               let payload = try? JSONDecoder().decode(WatchSessionPayload.self, from: data) {
                payloads.append((file, payload))
            } else {
                setAside(file, in: inbox)
            }
        }

        var imported: [Session] = []
        for (file, payload) in payloads.sorted(by: { $0.payload.startDate < $1.payload.startDate }) {
            // Nothing to build a session from: drop it.
            guard payload.points.count >= 2 else {
                try? fileManager.removeItem(at: file)
                continue
            }
            // Already imported (the Watch re-sends until it's sure the phone has it).
            if sessionExists(id: payload.id, in: context) {
                try? fileManager.removeItem(at: file)
                continue
            }

            let trailIDs = await TrailDataService.shared.detectSkiedTrails(from: payload.points)
            // The same ski may already be saved from the iPhone running at the same time. The Watch
            // recording is richer (heart rate, barometer), so it replaces the phone's, and keeps
            // any name the user already gave that one (and its Strava link).
            let duplicates = SessionMerge.span(of: payload.points)
                .map { SessionMerge.sessions(overlapping: $0, in: context) } ?? []
            let session = Session(
                id: payload.id,
                date: payload.startDate,
                durationSeconds: payload.elapsedSeconds,
                distanceKm: payload.distanceKm,
                maxSpeedMph: payload.maxSpeedMph,
                trailIDs: trailIDs,
                trackPoints: payload.points,
                name: duplicates.compactMap(\.customName).first,
                avgHeartRate: payload.avgHeartRate,
                maxHeartRate: payload.maxHeartRate
            )
            // If the phone's copy already went to Strava, this one is the same activity.
            session.stravaActivityID = duplicates.compactMap(\.stravaActivityID).first
            context.insert(session)
            duplicates.forEach(context.delete)
            do {
                try context.save()
                try? fileManager.removeItem(at: file)   // only once it's safely stored
                imported.append(session)
            } catch {
                context.rollback()   // leave the file in place (and the old sessions); it will be retried
            }
        }
        return imported
    }

    private static func sessionExists(id: UUID, in context: ModelContext) -> Bool {
        var descriptor = FetchDescriptor<Session>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0
    }

    /// Keeps an unreadable file (in `unreadable/`) so a bad payload is never silently lost.
    private static func setAside(_ file: URL, in inbox: URL) {
        let folder = inbox.appending(path: unreadableFolderName, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? FileManager.default.moveItem(at: file, to: folder.appending(path: file.lastPathComponent))
    }
}
