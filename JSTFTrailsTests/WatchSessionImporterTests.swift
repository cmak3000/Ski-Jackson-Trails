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
        // Hand-written to look like the Watch app's output (both apps compile the same
        // `WatchSessionPayload`); if that definition changes, this is where the change shows up.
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
        let newerStart = Date(timeIntervalSince1970: 1_700_100_000)
        let olderStart = Date(timeIntervalSince1970: 1_700_000_000)
        let (_, newerTrack) = try TestSupport.realTrailAndTrack(startingAt: newerStart)
        let (_, olderTrack) = try TestSupport.realTrailAndTrack(startingAt: olderStart)
        let inbox = try makeInbox()
        defer { try? FileManager.default.removeItem(at: inbox) }
        let container = try TestSupport.makeInMemoryContainer()
        let context = container.mainContext

        let newer = payload(start: newerStart, points: newerTrack)
        let older = payload(start: olderStart, points: olderTrack)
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

@MainActor
@Suite("Merging the same ski recorded twice")
struct SessionMergeTests {
    private func range(_ start: Double, _ end: Double) -> ClosedRange<Date> {
        Date(timeIntervalSince1970: start)...Date(timeIntervalSince1970: end)
    }

    @Test("recordings that cover mostly the same time are the same ski")
    func sameSki() {
        #expect(SessionMerge.isSameSki(range(0, 1000), range(30, 1050)))
        #expect(SessionMerge.isSameSki(range(0, 1000), range(200, 700)))    // one inside the other
    }

    @Test("recordings that barely touch, or don't, are different skis")
    func differentSki() {
        #expect(!SessionMerge.isSameSki(range(0, 1000), range(900, 2000)))
        #expect(!SessionMerge.isSameSki(range(0, 1000), range(5000, 6000)))
    }

    @Test("a Watch session replaces the phone's overlapping one and keeps its name")
    func importReplacesPhoneSession() async throws {
        let (_, track) = try TestSupport.realTrailAndTrack()
        let container = try TestSupport.makeInMemoryContainer()
        let context = container.mainContext
        let phone = Session(date: track.last!.timestamp, durationSeconds: 1100, distanceKm: 2.3,
                            trailIDs: [], trackPoints: track, name: "Morning loop")
        let elsewhere = Session(date: Date(timeIntervalSince1970: 1_600_000_000), durationSeconds: 600,
                                distanceKm: 1, trailIDs: [], trackPoints: TestSupport.eastwardTrack(
                                    toMeter: 100, startingAt: Date(timeIntervalSince1970: 1_600_000_000)))
        context.insert(phone)
        context.insert(elsewhere)
        try context.save()

        let inbox = FileManager.default.temporaryDirectory.appending(path: "inbox-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: inbox) }
        var watch = WatchSessionPayload(
            id: UUID(), startDate: track.first!.timestamp, endDate: track.last!.timestamp,
            elapsedSeconds: 1150, distanceKm: 2.4, maxSpeedMph: 8, points: track)
        watch.avgHeartRate = 140
        try JSONEncoder().encode(watch).write(to: inbox.appending(path: "w.json"))

        let imported = await WatchSessionImporter.importPending(into: context, inbox: inbox)

        let kept = try #require(imported.first)
        let all = try context.fetch(FetchDescriptor<Session>())
        #expect(all.count == 2, "the phone's copy is replaced; the unrelated session stays")
        #expect(all.contains { $0.id == kept.id })
        #expect(!all.contains { $0.id == phone.id })
        #expect(kept.customName == "Morning loop")
        #expect(kept.avgHeartRate == 140)
    }

    @Test("a phone session that overlaps a saved Watch session is not saved a second time")
    func finishKeepsWatchSession() async throws {
        let (_, track) = try TestSupport.realTrailAndTrack()
        let container = try TestSupport.makeInMemoryContainer()
        let context = container.mainContext
        let watch = Session(date: track.first!.timestamp, durationSeconds: 1100, distanceKm: 2.4,
                            trailIDs: [], trackPoints: track, avgHeartRate: 150)
        context.insert(watch)
        try context.save()

        let span = try #require(SessionMerge.span(of: track))
        let found = SessionMerge.sessions(overlapping: span, in: context)
        #expect(found.map(\.id) == [watch.id])
    }
}

@Suite("Finding duplicate recordings")
struct DuplicateGroupsTests {
    private func range(_ start: Double, _ end: Double) -> ClosedRange<Date> {
        Date(timeIntervalSince1970: start)...Date(timeIntervalSince1970: end)
    }

    private func candidate(_ span: ClosedRange<Date>, heartRate: Bool = false, points: Int = 100) -> SessionMerge.Candidate {
        SessionMerge.Candidate(id: UUID(), span: span, hasHeartRate: heartRate, pointCount: points)
    }

    @Test("two recordings of the same ski: the one with heart rate is kept")
    func keepsHeartRate() {
        let phone = candidate(range(0, 1000), points: 900)
        let watch = candidate(range(20, 1010), heartRate: true, points: 400)
        let groups = SessionMerge.duplicateGroups([phone, watch])
        #expect(groups.count == 1)
        #expect(groups[0].keep == watch.id)
        #expect(groups[0].remove == [phone.id])
    }

    @Test("without heart rate, the recording with more points is kept")
    func keepsMorePoints() {
        let sparse = candidate(range(0, 1000), points: 100)
        let dense = candidate(range(0, 1000), points: 500)
        let groups = SessionMerge.duplicateGroups([sparse, dense])
        #expect(groups.first?.keep == dense.id)
    }

    @Test("separate skis are left alone")
    func separate() {
        let morning = candidate(range(0, 1000))
        let afternoon = candidate(range(50_000, 51_000))
        #expect(SessionMerge.duplicateGroups([morning, afternoon]).isEmpty)
    }

    @Test("three recordings of one ski collapse to one")
    func three() {
        let a = candidate(range(0, 1000), heartRate: true)
        let b = candidate(range(10, 1000))
        let c = candidate(range(30, 990))
        let groups = SessionMerge.duplicateGroups([b, a, c])
        #expect(groups.count == 1)
        #expect(groups[0].keep == a.id)
        #expect(Set(groups[0].remove) == [b.id, c.id])
    }
}
