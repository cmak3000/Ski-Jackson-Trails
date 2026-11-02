import Testing
import Foundation
@testable import JSTFTrails

@Suite("Seasons")
struct SeasonTests {
    @Test("September starts a new season; the summer folds into the one that just ended",
          arguments: [
            (2026, 8, 31, 2025),   // last day of summer → previous season
            (2026, 9, 1, 2026),    // first day of the new season
            (2026, 12, 31, 2026),
            (2027, 1, 1, 2026),    // the new year is still the same season
            (2027, 6, 30, 2026),
            (2027, 7, 15, 2026),   // off-season, nothing orphaned
          ])
    func seasonBoundaries(year: Int, month: Int, day: Int, expectedStartYear: Int) {
        let season = Season.containing(TestSupport.date(year, month, day))
        #expect(season.startYear == expectedStartYear)
    }

    @Test("the label spans two years")
    func label() {
        #expect(Season(startYear: 2026).label == "2026/2027")
    }

    @Test("seasons sort oldest to newest")
    func ordering() {
        let seasons = [Season(startYear: 2027), Season(startYear: 2025), Season(startYear: 2026)]
        #expect(seasons.sorted().map(\.startYear) == [2025, 2026, 2027])
        #expect(Season(startYear: 2026) < Season(startYear: 2027))
    }

    @Test("a session belongs to the season of its date")
    func sessionSeason() {
        let session = Session(date: TestSupport.date(2027, 2, 14))
        #expect(session.season == Season(startYear: 2026))
    }
}
