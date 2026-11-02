import Testing
import Foundation
import SwiftData
@testable import JSTFTrails

@MainActor
@Suite("Re-detecting trails")
struct TrailRedetectionTests {
    /// A real single-segment trail and a track along it.
    private func realTrailAndTrack() throws -> (trail: Trail, track: [TrackPoint]) {
        let named = try #require(TrailDataService.shared.namedTrails.first {
            $0.segmentIDs.count == 1 && $0.lengthMi > 0.2
        })
        let trail = try #require(TrailDataService.shared.trailsByID[named.segmentIDs.first!])
        let track = trail.coordinates.enumerated().map { index, c in
            TestSupport.trackPoint(
                latitude: c[1], longitude: c[0],
                at: Date(timeIntervalSince1970: 1_700_000_000 + Double(index) * 5)
            )
        }
        return (trail, track)
    }

    @Test("a stale credit is replaced by what the track actually covers")
    func updatesStaleSessions() async throws {
        let (trail, track) = try realTrailAndTrack()
        let container = try TestSupport.makeInMemoryContainer()   // keep alive while `context` is used
        let context = container.mainContext
        let session = Session(trailIDs: ["no-such-segment"], trackPoints: track)
        context.insert(session)

        let result = await TrailRedetection.run(on: [session], context: context)

        #expect(session.trailIDs.contains(trail.id))
        #expect(!session.trailIDs.contains("no-such-segment"))
        #expect(result.sessionsChecked == 1)
        #expect(result.sessionsChanged == 1)
        #expect(result.trailsAdded == 1)
        #expect(result.trailsRemoved == 0)
    }

    @Test("running it again changes nothing")
    func idempotent() async throws {
        let (_, track) = try realTrailAndTrack()
        let container = try TestSupport.makeInMemoryContainer()
        let context = container.mainContext
        let session = Session(trailIDs: [], trackPoints: track)
        context.insert(session)

        _ = await TrailRedetection.run(on: [session], context: context)
        let second = await TrailRedetection.run(on: [session], context: context)

        #expect(second.sessionsChanged == 0)
        #expect(second.summary.hasPrefix("No changes"))
    }

    @Test("sessions without a usable track are skipped and left alone")
    func skipsSessionsWithoutTrack() async throws {
        let container = try TestSupport.makeInMemoryContainer()
        let context = container.mainContext
        let session = Session(trailIDs: ["kept-as-is"], trackPoints: [])
        context.insert(session)

        let result = await TrailRedetection.run(on: [session], context: context)

        #expect(result.sessionsChecked == 0)
        #expect(session.trailIDs == ["kept-as-is"])
    }

    @Test("the summary reads naturally")
    func summaryText() {
        var result = TrailRedetection.Result(sessionsChecked: 3)
        #expect(result.summary == "No changes. All 3 sessions already match the current rules.")
        result.sessionsChanged = 1
        result.trailsRemoved = 1
        #expect(result.summary == "Updated 1 of 3 sessions: 1 trail credit removed, 0 added.")
    }
}
