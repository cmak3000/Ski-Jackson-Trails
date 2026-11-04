import Foundation

/// One session reduced to what the season charts need.
struct SessionStat: Equatable {
    let date: Date
    let distanceKm: Double
    let climbMeters: Double
    /// Named trails credited in the session (already without trails removed from the season).
    let trailNames: Set<String>
}

/// A week of skiing.
struct WeekTotal: Identifiable, Equatable {
    /// The first day of the week.
    let weekStart: Date
    var distanceKm = 0.0
    var climbMeters = 0.0
    var sessions = 0

    var id: Date { weekStart }
}

/// How many different trails had been skied by a given session.
struct TrailCountPoint: Identifiable, Equatable {
    let date: Date
    let count: Int

    var id: Date { date }
}

enum SeasonStats {
    /// How many different calendar days have at least one session (a day with three sessions, or a
    /// phone and a Watch recording of the same ski, is one day).
    static func daysSkied(_ dates: [Date], calendar: Calendar = .current) -> Int {
        Set(dates.map { calendar.startOfDay(for: $0) }).count
    }

    /// Totals for every week from the first session's week through the week of `through`, including
    /// weeks with no skiing (so gaps show as gaps). Empty when there are no sessions.
    static func weeklyTotals(_ sessions: [SessionStat], through: Date,
                             calendar: Calendar = .current) -> [WeekTotal] {
        guard let first = sessions.map(\.date).min() else { return [] }
        func weekStart(_ date: Date) -> Date {
            calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
        }
        let last = max(weekStart(through), weekStart(sessions.map(\.date).max() ?? first))
        var weeks: [Date: WeekTotal] = [:]
        var cursor = weekStart(first)
        while cursor <= last {
            weeks[cursor] = WeekTotal(weekStart: cursor)
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: cursor) else { break }
            cursor = next
        }
        for session in sessions {
            let key = weekStart(session.date)
            weeks[key]?.distanceKm += session.distanceKm
            weeks[key]?.climbMeters += session.climbMeters
            weeks[key]?.sessions += 1
        }
        return weeks.values.sorted { $0.weekStart < $1.weekStart }
    }

    /// The running count of distinct trails skied, one point per session, oldest first.
    static func trailsOverTime(_ sessions: [SessionStat]) -> [TrailCountPoint] {
        var seen = Set<String>()
        return sessions.sorted { $0.date < $1.date }.map { session in
            seen.formUnion(session.trailNames)
            return TrailCountPoint(date: session.date, count: seen.count)
        }
    }
}
