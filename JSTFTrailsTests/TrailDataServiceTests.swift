import Testing
import Foundation
@testable import JSTFTrails

@Suite("Trail data")
struct TrailDataServiceTests {
    private let service = TrailDataService.shared

    @Test("the bundled trail data loads")
    func loads() {
        #expect(!service.trails.isEmpty)
        #expect(!service.namedTrails.isEmpty)
    }

    @Test("segments are consolidated into fewer named trails")
    func consolidation() {
        #expect(service.namedTrails.count < service.trails.count)
        let segmentTotal = service.namedTrails.reduce(0) { $0 + $1.segmentIDs.count }
        #expect(segmentTotal == service.trails.count)
    }

    @Test("named trails are in JSTF trail-number order")
    func ordering() {
        let keys = service.namedTrails.map(\.sortKey)
        // Each key is no smaller than the one before it.
        #expect(zip(keys, keys.dropFirst()).allSatisfy { !($1 < $0) })
    }

    @Test("sort keys parse the number and letter suffix",
          arguments: [
            ("17a. North Ellis River Trail", 17, "a"),
            ("5. Boggy Brook Trail", 5, ""),
            ("1a. Bald Land Spur", 1, "a"),
            ("Unnumbered Trail", Int.max, ""),
          ])
    func sortKeyParsing(name: String, number: Int, suffix: String) {
        let trail = NamedTrail(id: name, name: name, difficulty: .easy, lengthMi: 1, segmentIDs: [])
        #expect(trail.sortKey.0 == number)
        #expect(trail.sortKey.1 == suffix)
    }

    @Test("all of a trail's segments collapse to one named trail")
    func segmentsCollapse() throws {
        let multi = try #require(service.namedTrails.max { $0.segmentIDs.count < $1.segmentIDs.count })
        #expect(multi.segmentIDs.count > 1)
        let result = service.namedTrails(forSegmentIDs: Array(multi.segmentIDs))
        #expect(result.map(\.name) == [multi.name])
    }

    @Test("unknown segment IDs match nothing")
    func unknownIDs() {
        #expect(service.namedTrails(forSegmentIDs: ["no-such-segment"]).isEmpty)
        #expect(service.skiedTrails(forSegmentIDs: []).isEmpty)
    }

    @Test("skiing one segment is a partial trail; skiing all of them is the full trail")
    func skiedPortion() throws {
        // A trail with several segments, none of them tiny, so "partial" is unambiguous.
        let named = try #require(service.namedTrails.first { named in
            let segments = named.segmentIDs.compactMap { service.trailsByID[$0] }
            return segments.count >= 2 && segments.allSatisfy { $0.lengthMi >= 0.1 }
        })
        let firstID = try #require(named.segmentIDs.first)
        let first = try #require(service.trailsByID[firstID])

        let partial = try #require(service.skiedTrails(forSegmentIDs: [firstID]).first)
        #expect(partial.isPartial)
        #expect(abs(partial.skiedMi - first.lengthMi) < 0.0001)
        #expect(abs(partial.totalMi - named.lengthMi) < 0.0001)
        #expect(partial.difficulty == first.difficulty)

        let full = try #require(service.skiedTrails(forSegmentIDs: Array(named.segmentIDs)).first)
        #expect(!full.isPartial)
        #expect(abs(full.skiedMi - full.totalMi) < 0.0001)
    }

    @Test("combined details sum the segments and chain a single elevation profile")
    func combinedDetails() throws {
        let named = try #require(service.namedTrails.first { $0.segmentIDs.count >= 2 })
        let details = service.combinedDetails(forName: named.name)
        #expect(details.segmentCount == named.segmentIDs.count)
        #expect(abs(details.lengthMi - named.lengthMi) < 0.0001)
        #expect(details.difficulty == named.difficulty)
        #expect(details.elevationGainFt >= 0)
        #expect(details.elevationLossFt <= 0)
    }
}
