import Testing
import Foundation
import SwiftData
@testable import JSTFTrails

@MainActor
@Suite("Season progress")
struct SeasonProgressTests {
    private let season = Season(startYear: 2026)
    private let otherSeason = Season(startYear: 2025)

    /// A real multi-segment trail and the IDs of its segments.
    private func trailWithSegments() throws -> (name: String, segmentIDs: [String]) {
        let named = try #require(TrailDataService.shared.namedTrails.first { $0.segmentIDs.count >= 2 })
        return (named.name, Array(named.segmentIDs))
    }

    private func session(on date: Date, segments: [String]) -> Session {
        Session(date: date, trailIDs: segments)
    }

    @Test("each session that touched the trail counts once")
    func countsSessions() throws {
        let trail = try trailWithSegments()
        let sessions = [
            session(on: TestSupport.date(2026, 11, 1), segments: [trail.segmentIDs[0]]),
            // Touches two segments of the same trail — still one session.
            session(on: TestSupport.date(2026, 12, 5), segments: trail.segmentIDs),
        ]
        let counts = SeasonProgress.counts(sessions: sessions, marks: [], season: season)
        #expect(counts[trail.name] == 2)
    }

    @Test("sessions from another season don't count")
    func otherSeasonIgnored() throws {
        let trail = try trailWithSegments()
        let sessions = [session(on: TestSupport.date(2025, 12, 1), segments: [trail.segmentIDs[0]])]
        let counts = SeasonProgress.counts(sessions: sessions, marks: [], season: season)
        #expect(counts[trail.name] == 0)
        #expect(SeasonProgress.counts(sessions: sessions, marks: [], season: otherSeason)[trail.name] == 1)
    }

    @Test("a manual adjustment adds to the recorded count, and never goes below zero")
    func manualAdjustment() throws {
        let trail = try trailWithSegments()
        let sessions = [session(on: TestSupport.date(2026, 11, 1), segments: [trail.segmentIDs[0]])]

        let plusTwo = [TrailMark(trailName: trail.name, seasonStartYear: 2026, manualCount: 2)]
        #expect(SeasonProgress.counts(sessions: sessions, marks: plusTwo, season: season)[trail.name] == 3)

        let tooNegative = [TrailMark(trailName: trail.name, seasonStartYear: 2026, manualCount: -5)]
        #expect(SeasonProgress.counts(sessions: sessions, marks: tooNegative, season: season)[trail.name] == 0)
    }

    @Test("setCount stores the difference from the recorded sessions")
    func setCountStoresDelta() throws {
        let trail = try trailWithSegments()
        let container = try TestSupport.makeInMemoryContainer()   // keep alive while `context` is used
        let context = container.mainContext
        let sessions = [
            session(on: TestSupport.date(2026, 11, 1), segments: [trail.segmentIDs[0]]),
            session(on: TestSupport.date(2026, 11, 8), segments: [trail.segmentIDs[0]]),
        ]   // recorded: 2

        SeasonProgress.setCount(trail.name, to: 5, season: season, sessions: sessions, marks: [], context: context)
        var marks = try context.fetch(FetchDescriptor<TrailMark>())
        #expect(marks.count == 1)
        #expect(marks.first?.manualCount == 3)
        #expect(SeasonProgress.count(for: trail.name, sessions: sessions, marks: marks, season: season) == 5)

        // Setting it again updates the same mark instead of adding another.
        SeasonProgress.setCount(trail.name, to: 0, season: season, sessions: sessions, marks: marks, context: context)
        marks = try context.fetch(FetchDescriptor<TrailMark>())
        #expect(marks.count == 1)
        #expect(marks.first?.manualCount == -2)
        #expect(SeasonProgress.count(for: trail.name, sessions: sessions, marks: marks, season: season) == 0)
    }

    @Test("removed trails are excluded from the skied set")
    func excludedTrails() throws {
        let trail = try trailWithSegments()
        let sessions = [session(on: TestSupport.date(2026, 11, 1), segments: [trail.segmentIDs[0]])]

        #expect(SeasonProgress.skiedNames(sessions: sessions, marks: [], season: season) == [trail.name])

        let removed = TrailMark(trailName: trail.name, seasonStartYear: 2026, excluded: true)
        #expect(SeasonProgress.excludedNames(marks: [removed], season: season) == [trail.name])
        #expect(SeasonProgress.skiedNames(sessions: sessions, marks: [removed], season: season).isEmpty)

        // Removal is per season.
        #expect(SeasonProgress.excludedNames(marks: [removed], season: otherSeason).isEmpty)
    }

    @Test("a trail only marked skied by hand counts as skied")
    func manuallyMarkedOnly() throws {
        let trail = try trailWithSegments()
        let mark = TrailMark(trailName: trail.name, seasonStartYear: 2026, manualCount: 1)
        #expect(SeasonProgress.skiedNames(sessions: [], marks: [mark], season: season) == [trail.name])
    }
}
