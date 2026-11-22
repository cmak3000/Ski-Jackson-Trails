import Testing
import Foundation
@testable import JSTFTrails

struct WatchCheckpointTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func checkpoint(paused: Bool = false, points: Int = 3, distanceKm: Double = 1.2) -> WatchCheckpoint {
        WatchCheckpoint(
            sessionID: UUID(), startDate: start, isPaused: paused,
            accumulatedSeconds: 600, resumeDate: paused ? nil : start.addingTimeInterval(600),
            distanceKm: distanceKm, maxSpeedMph: 9.5,
            heartRateSum: 420, heartRateCount: 3, heartRateMax: 160,
            points: (0..<points).map {
                TrackPoint(latitude: 44.2 + Double($0) * 0.0001, longitude: -71.2, altitude: 500, speed: 3,
                           timestamp: start.addingTimeInterval(Double($0) * 5), heartRate: 140)
            },
            writtenAt: start.addingTimeInterval(630))
    }

    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "checkpoint-\(UUID().uuidString).json")
    }

    @Test("a running session keeps counting from where it resumed, even while the app was gone")
    func runningClock() {
        let cp = checkpoint()
        #expect(cp.elapsedSeconds(at: start.addingTimeInterval(600)) == 600)
        #expect(cp.elapsedSeconds(at: start.addingTimeInterval(700)) == 700)
    }

    @Test("a paused session stands still")
    func pausedClock() {
        let cp = checkpoint(paused: true)
        #expect(cp.elapsedSeconds(at: start.addingTimeInterval(9999)) == 600)
    }

    @Test("heart-rate average and maximum come from the tallies, and are absent without readings")
    func heartRate() {
        var cp = checkpoint()
        #expect(cp.avgHeartRate == 140)
        #expect(cp.maxRecordedHeartRate == 160)
        cp.heartRateCount = 0
        #expect(cp.avgHeartRate == nil && cp.maxRecordedHeartRate == nil)
    }

    @Test("it becomes the session the phone expects, with a stable id")
    func payload() {
        let cp = checkpoint()
        let payload = cp.payload(endDate: start.addingTimeInterval(700))
        #expect(payload.id == cp.sessionID)
        #expect(payload.startDate == start)
        #expect(payload.elapsedSeconds == 700)
        #expect(payload.distanceKm == 1.2)
        #expect(payload.points.count == 3)
        #expect(payload.avgHeartRate == 140)
    }

    @Test("little or no movement isn't worth saving")
    func movement() {
        #expect(checkpoint().hasMovement)
        #expect(!checkpoint(distanceKm: 0.01).hasMovement)
        #expect(!checkpoint(points: 1).hasMovement)
    }

    @Test("it survives being written and read back, and clearing removes it")
    func storage() {
        let url = tempURL()
        defer { WatchCheckpoint.clear(at: url) }
        let cp = checkpoint()
        cp.write(to: url)
        #expect(WatchCheckpoint.load(from: url) == cp)
        WatchCheckpoint.clear(at: url)
        #expect(WatchCheckpoint.load(from: url) == nil)
    }

    @Test("an unreadable file is treated as no checkpoint")
    func garbage() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("not json".utf8).write(to: url)
        #expect(WatchCheckpoint.load(from: url) == nil)
    }
}
