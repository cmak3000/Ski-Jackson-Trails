import Testing
import Foundation
@testable import JSTFTrails

struct SeasonLogTests {
    private func date(_ year: Int, _ month: Int, _ day: Int = 15) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func record(_ trails: [String], on date: Date, id: UUID = UUID()) -> SkiRecord {
        SkiRecord(id: id, date: date, distanceKm: 3, trailNames: trails)
    }

    @Test("each session counts a trail once, however long the trail appears in it")
    func countsSessions() {
        var log = SeasonLog()
        log.add(record(["A", "B"], on: date(2026, 12)))
        log.add(record(["A", "A"], on: date(2027, 1)))
        let counts = log.counts(in: Season(startYear: 2026))
        #expect(counts == ["A": 2, "B": 1])
    }

    @Test("sessions from another season don't count")
    func otherSeason() {
        var log = SeasonLog()
        log.add(record(["A"], on: date(2025, 12)))
        log.add(record(["B"], on: date(2026, 12)))
        #expect(log.counts(in: Season(startYear: 2026)) == ["B": 1])
        #expect(log.counts(in: Season(startYear: 2025)) == ["A": 1])
    }

    @Test("logging the same session twice counts it once")
    func duplicateIgnored() {
        var log = SeasonLog()
        let id = UUID()
        let first = log.add(record(["A"], on: date(2026, 12), id: id))
        let second = log.add(record(["A"], on: date(2026, 12), id: id))
        #expect(first)
        #expect(!second)
        #expect(log.counts(in: Season(startYear: 2026)) == ["A": 1])
    }

    @Test("the log survives being saved and loaded")
    func roundTrip() throws {
        var log = SeasonLog()
        log.add(record(["A", "B"], on: date(2026, 12)))
        let decoded = try JSONDecoder().decode(SeasonLog.self, from: JSONEncoder().encode(log))
        #expect(decoded == log)
    }

    @Test("an empty log has no counts")
    func empty() {
        #expect(SeasonLog().counts(in: .current).isEmpty)
    }
}
