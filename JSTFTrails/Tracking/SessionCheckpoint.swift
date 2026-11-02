import Foundation

/// Snapshot of an in-progress session, written to disk periodically so a crash
/// or force-quit mid-ski doesn't lose the recording.
struct SessionCheckpoint: Codable {
    let startDate: Date
    let elapsedSeconds: Double
    let distanceKm: Double
    let maxSpeedMph: Double
    let trackPoints: [TrackPoint]

    private static var url: URL {
        URL.applicationSupportDirectory.appending(path: "session-checkpoint.json")
    }

    /// Writes atomically; failures are non-fatal (the next checkpoint will retry).
    func write() {
        do {
            try FileManager.default.createDirectory(
                at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(self).write(to: Self.url, options: .atomic)
        } catch {
            print("Checkpoint write failed: \(error)")
        }
    }

    static func load() -> SessionCheckpoint? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SessionCheckpoint.self, from: data)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}
