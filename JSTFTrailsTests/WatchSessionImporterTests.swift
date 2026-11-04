import Testing
import Foundation
import SwiftData
@testable import JSTFTrails

/// The phone side of "the Watch records the session itself": a payload file arrives, is parked
/// in an inbox, and is imported into a saved `Session`.
@MainActor
@Suite("Watch session import")
struct WatchSessionImporterTests {
    /// A fresh, empty inbox folder (removed after the test by the caller).
    private func makeInbox() throws -> URL {
        let inbox = FileManager.default.temporaryDirectory.appending(path: "inbox-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        return inbox
    }

    private func write(_ payload: WatchSessionPayload, to inbox: URL, name: String = UUID().uuidString) throws {
        try JSONEncoder().encode(payload).write(to: inbox.appending(path: "\(name).json"))
    }

    private func payload(
        id: UUID = UUID(),
        start: Date = Date(timeIntervalSince1970: 1_700_000_000),
        points: [TrackPoint]
    ) -> WatchSessionPayload {
        WatchSessionPayload(
            id: id, startDate: start, endDate: start.addingTimeInterval(1200),
            elapsedSeconds: 1180, distanceKm: 2.4, maxSpeedMph: 9.5, points: points
        )
    }

    private func files(in inbox: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: inbox.path())) ?? []).sorted()
    }

    // MARK: - The file format the Watch sends

    @Test("the JSON the Watch sends decodes (this pins the format both apps share)")
    func decodesWatchFormat() throws {
        // Hand-written to look exactly like the Watch app's output; if the Watch's
        // `WatchSessionPayload` changes, this is where the mismatch shows up.
        let json = """
        {
          "id": "6F1C0D9E-5B1A-4B6E-9C57-0A4F1C3D2E10",
          "startDate": 815239215.0,
          "endDate": 815241270.0,
          "elapsedSeconds": 2055.0,
          "distanceKm": 2.278,
          "maxSpeedMph": 4.01,
          "points": [
            {"latitude": 44.16037, "longitude": -71.17594, "altitude": 322.5, "speed": 0.04, "timestamp": 815239215.0},
            {"latitude": 44.16040, "longitude": -71.17600, "altitude": 322.9, "speed": 1.10, "timestamp": 815239220.0}
          ]
        }
        """
        let decoded = try JSONDecoder().decode(WatchSessionPayload.self, from: Data(json.utf8))
        #expect(decoded.id == UUID(uuidString: "6F1C0D9E-5B1A-4B6E-9C57-0A4F1C3D2E10"))
        #expect(decoded.elapsedSeconds == 2055)
        #expect(decoded.distanceKm == 2.278)
        #expect(decoded.maxSpeedMph == 4.01)
        #expect(decoded.points.count == 2)
        #expect(decoded.points[1].speed == 1.10)
        #expect(decoded.points[1].timestamp == Date(timeIntervalSinceReferenceDate: 815239220))
    }

    @Test("a payload survives an encode/decode round trip")
    func roundTrip() throws {
        let original = payload(points: TestSupport.eastwardTrack(toMeter: 100))
        let decoded = try JSONDecoder().decode(WatchSessionPayload.self, from: JSONEncoder().encode(original))
        #expect(decoded == original)
    }

    // MARK: - Importing

    @Test("a received session becomes a saved session with its trails detected")
    func importsAndDetectsTrails() async throws {
        let (trail, track) = try TestSupport.realTrailAndTrack()
        let inbox = try makeInbox()
        defer { try? FileManager.default.removeItem(at: inbox) }
        let container = try TestSupport.makeInMemoryContainer()   // keep alive while the context is used
        let context = container.mainContext
        let incoming = payload(points: track)
        try write(incoming, to: inbox)

        let imported = await WatchSessionImporter.importPending(into: context, inbox: inbox)

        let session = try #require(imported.first)
        #expect(imported.count == 1)
        #expect(session.id == incoming.id)
        #expect(session.date == incoming.startDate)
        #expect(session.durationSeconds == 1180)
        #expect(session.distanceKm == 2.4)
        #expect(session.maxSpeedMph == 9.5)
        #expect(session.trailIDs.contains(trail.id))
        #expect(session.trackPoints.count == track.count)
        #expect(try context.fetchCount(FetchDescriptor<Session>()) == 1)
        #expect(files(in: inbox).isEmpty, "the file is removed once its session is saved")
    }

    @Test("receiving the same session twice saves it once")
    func duplicatesAreIgnored() async throws {
        let (_, track) = try TestSupport.realTrailAndTrack()
        let inbox = try makeInbox()
        defer { try? FileManager.default.removeItem(at: inbox) }
        let container = try TestSupport.makeInMemoryContainer()
        let context = container.mainContext
        let incoming = payload(points: track)

        // The Watch re-sends until it's sure the phone has the file, so two copies can arrive.
        try write(incoming, to: inbox, name: "first")
        try write(incoming, to: inbox, name: "second")
        let first = await WatchSessionImporter.importPending(into: context, inbox: inbox)
        #expect(first.count == 1)

        try write(incoming, to: inbox, name: "third")
        let later = await WatchSessionImporter.importPending(into: context, inbox: inbox)
        #expect(later.isEmpty)
        #expect(try context.fetchCount(FetchDescriptor<Session>()) == 1)
        #expect(files(in: inbox).isEmpty)
    }

    @Test("sessions are imported oldest first")
    func oldestFirst() async throws {
        let (_, track) = try TestSupport.realTrailAndTrack()
        let inbox = try makeInbox()
        defer { try? FileManager.default.removeItem(at: inbox) }
        let container = try TestSupport.makeInMemoryContainer()
        let context = container.mainContext

        let newer = payload(start: Date(timeIntervalSince1970: 1_700_100_000), points: track)
        let older = payload(start: Date(timeIntervalSince1970: 1_700_000_000), points: track)
        try write(newer, to: inbox, name: "a")
        try write(older, to: inbox, name: "b")

        let imported = await WatchSessionImporter.importPending(into: context, inbox: inbox)
        #expect(imported.map(\.id) == [older.id, newer.id])
    }

    @Test("an unreadable file is kept aside, not deleted, and doesn't block good ones")
    func unreadableFileKept() async throws {
        let (_, track) = try TestSupport.realTrailAndTrack()
        let inbox = try makeInbox()
        defer { try? FileManager.default.removeItem(at: inbox) }
        let container = try TestSupport.makeInMemoryContainer()
        let context = container.mainContext

        try Data("this is not json".utf8).write(to: inbox.appending(path: "broken.json"))
        try write(payload(points: track), to: inbox)

        let imported = await WatchSessionImporter.importPending(into: context, inbox: inbox)

        #expect(imported.count == 1)
        let kept = try FileManager.default.contentsOfDirectory(
            atPath: inbox.appending(path: WatchSessionImporter.unreadableFolderName).path()
        )
        #expect(kept == ["broken.json"])
    }

    @Test("a session with no usable track is dropped")
    func tooFewPoints() async throws {
        let inbox = try makeInbox()
        defer { try? FileManager.default.removeItem(at: inbox) }
        let container = try TestSupport.makeInMemoryContainer()
        let context = container.mainContext
        try write(payload(points: Array(TestSupport.eastwardTrack(toMeter: 100).prefix(1))), to: inbox)

        let imported = await WatchSessionImporter.importPending(into: context, inbox: inbox)

        #expect(imported.isEmpty)
        #expect(try context.fetchCount(FetchDescriptor<Session>()) == 0)
        #expect(files(in: inbox).isEmpty)
    }

    @Test("an empty or missing inbox is fine")
    func emptyInbox() async throws {
        let container = try TestSupport.makeInMemoryContainer()
        let missing = FileManager.default.temporaryDirectory.appending(path: "nope-\(UUID().uuidString)")
        let imported = await WatchSessionImporter.importPending(into: container.mainContext, inbox: missing)
        #expect(imported.isEmpty)
    }

    // MARK: - Receiving

    @Test("a delivered file is copied into the inbox (the original is deleted by the system)")
    func stashCopiesFile() throws {
        let inbox = try makeInbox()
        defer { try? FileManager.default.removeItem(at: inbox) }
        let source = FileManager.default.temporaryDirectory.appending(path: "delivered-\(UUID().uuidString).json")
        try Data("{}".utf8).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }

        try WatchSessionImporter.stash(receivedFile: source, inbox: inbox)
        try WatchSessionImporter.stash(receivedFile: source, inbox: inbox)

        #expect(files(in: inbox).count == 2, "two deliveries never overwrite each other")
        #expect(FileManager.default.fileExists(atPath: source.path()), "the original is left alone")
    }
}


struct WatchHeartRateTests {
    @Test("heart rate sent by the Watch is kept on the session; an older payload without it still decodes")
    func heartRateOptional() throws {
        var payload = WatchSessionPayload(
            id: UUID(), startDate: Date(timeIntervalSince1970: 1_700_000_000),
            endDate: Date(timeIntervalSince1970: 1_700_000_600), elapsedSeconds: 600,
            distanceKm: 1, maxSpeedMph: 5, points: [])
        payload.avgHeartRate = 142
        payload.maxHeartRate = 171
        let decoded = try JSONDecoder().decode(WatchSessionPayload.self, from: JSONEncoder().encode(payload))
        #expect(decoded.avgHeartRate == 142)
        #expect(decoded.maxHeartRate == 171)

        // The JSON an older Watch app would send has no heart-rate keys at all.
        let old = #"{"id":"6E1F5E2A-0C7A-4D58-9C0E-3A6B2D5F1A11","startDate":0,"endDate":600,"elapsedSeconds":600,"distanceKm":1,"maxSpeedMph":5,"points":[]}"#
        let decodedOld = try JSONDecoder().decode(WatchSessionPayload.self, from: Data(old.utf8))
        #expect(decodedOld.avgHeartRate == nil)
    }
}
