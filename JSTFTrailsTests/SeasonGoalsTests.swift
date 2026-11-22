import Testing
import Foundation
@testable import JSTFTrails

struct SeasonGoalsTests {
    private func defaults() -> UserDefaults {
        let name = "SeasonGoalsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("goals are saved and loaded per season")
    func storage() {
        let store = defaults()
        let goals = SeasonGoals(trails: 30, distanceKm: 300, climbMeters: 3000, sessions: 25)
        goals.save(for: Season(startYear: 2026), defaults: store)
        #expect(SeasonGoals.load(for: Season(startYear: 2026), defaults: store) == goals)
        #expect(SeasonGoals.load(for: Season(startYear: 2025), defaults: store).isEmpty)
    }

    @Test("saving empty goals removes them")
    func clearing() {
        let store = defaults()
        let season = Season(startYear: 2026)
        SeasonGoals(trails: 5).save(for: season, defaults: store)
        SeasonGoals().save(for: season, defaults: store)
        #expect(SeasonGoals.load(for: season, defaults: store).isEmpty)
    }

    @Test("progress covers only the goals that were set, in a stable order")
    func progress() {
        let goals = SeasonGoals(trails: 30, distanceKm: nil, climbMeters: 1000, sessions: nil)
        let all = GoalProgress.all(goals: goals, trails: 12, distanceKm: 50, climbMeters: 250, sessions: 4)
        #expect(all.map(\.kind) == [.trails, .climb])
        #expect(all[0].fraction == 0.4)
        #expect(all[1].fraction == 0.25)
        #expect(!all[0].isMet)
    }

    @Test("a met goal is capped at 100%")
    func met() {
        let goals = SeasonGoals(sessions: 10)
        let progress = GoalProgress.all(goals: goals, trails: 0, distanceKm: 0, climbMeters: 0, sessions: 14)
        #expect(progress.first?.fraction == 1)
        #expect(progress.first?.isMet == true)
    }

    @Test("a zero or missing target gives no progress")
    func zeroTarget() {
        #expect(GoalProgress(kind: .distance, current: 5, target: 0).fraction == 0)
        #expect(GoalProgress.all(goals: SeasonGoals(), trails: 3, distanceKm: 1, climbMeters: 1, sessions: 1).isEmpty)
    }
}

struct SeasonStatsTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2   // weeks start on Monday
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func stat(_ date: Date, km: Double = 5, climb: Double = 50, trails: Set<String> = []) -> SessionStat {
        SessionStat(date: date, distanceKm: km, climbMeters: climb, trailNames: trails)
    }

    @Test("sessions in the same week are added together")
    func sameWeek() {
        // Mon Dec 7 and Wed Dec 9, 2026 are the same week.
        let weeks = SeasonStats.weeklyTotals([stat(date(12, 7)), stat(date(12, 9), km: 3, climb: 20)],
                                             through: date(12, 9), calendar: calendar)
        #expect(weeks.count == 1)
        #expect(weeks[0].distanceKm == 8)
        #expect(weeks[0].climbMeters == 70)
        #expect(weeks[0].sessions == 2)
    }

    @Test("weeks without skiing show as zero, up to the end date")
    func gaps() {
        let weeks = SeasonStats.weeklyTotals([stat(date(12, 7))], through: date(12, 28), calendar: calendar)
        #expect(weeks.count == 4)
        #expect(weeks.map(\.sessions) == [1, 0, 0, 0])
        #expect(weeks == weeks.sorted { $0.weekStart < $1.weekStart })
    }

    @Test("no sessions means no weeks")
    func empty() {
        #expect(SeasonStats.weeklyTotals([], through: date(12, 28), calendar: calendar).isEmpty)
        #expect(SeasonStats.trailsOverTime([]).isEmpty)
    }

    @Test("the trail count only grows when a new trail is skied")
    func trailsGrow() {
        let sessions = [
            stat(date(12, 20), trails: ["B", "C"]),
            stat(date(12, 10), trails: ["A", "B"]),   // out of order on purpose
            stat(date(12, 30), trails: ["A"]),
        ]
        let points = SeasonStats.trailsOverTime(sessions)
        #expect(points.map(\.count) == [2, 3, 3])
        #expect(points.map(\.date) == points.map(\.date).sorted())
    }
}

struct DaysSkiedTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ day: Int, hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    @Test("several sessions on one day are one day")
    func sameDay() {
        let dates = [date(5, hour: 9), date(5, hour: 10), date(5, hour: 14), date(6, hour: 11)]
        #expect(SeasonStats.daysSkied(dates, calendar: calendar) == 2)
    }

    @Test("no sessions is zero days")
    func none() {
        #expect(SeasonStats.daysSkied([], calendar: calendar) == 0)
    }
}

@Suite("iCloud settings and status")
struct CloudSyncTests {
    /// A pretend iCloud key-value store.
    final class FakeStore: SettingsStore {
        var values: [String: String] = [:]
        func string(forKey key: String) -> String? { values[key] }
        func set(_ value: String?, forKey key: String) { values[key] = value }
        func allKeys() -> [String] { Array(values.keys) }
    }

    private func defaults() -> UserDefaults {
        let name = "CloudSyncTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("only the unit choice and the season goals are synced")
    func whatSyncs() {
        #expect(SettingsMirror.isSynced("unitSystem"))
        #expect(SettingsMirror.isSynced("seasonGoals-2026"))
        #expect(!SettingsMirror.isSynced("showTopoMap"))
        #expect(!SettingsMirror.isSynced("alsoRecordOnWatch"))
    }

    @Test("a setting changed here is sent to iCloud, but only if it is a synced one")
    func push() {
        let remote = FakeStore()
        let mirror = SettingsMirror(local: defaults(), remote: remote)
        mirror.push(key: "unitSystem", value: "metric")
        mirror.push(key: "showTopoMap", value: "true")
        #expect(remote.values == ["unitSystem": "metric"])
    }

    @Test("a value from another device replaces the local one and is reported")
    func remoteWins() {
        let local = defaults()
        local.set("imperial", forKey: "unitSystem")
        let remote = FakeStore()
        remote.values["unitSystem"] = "metric"
        let mirror = SettingsMirror(local: local, remote: remote)
        var changed: [String] = []
        mirror.onRemoteChange = { changed.append($0) }
        mirror.reconcile()
        #expect(local.string(forKey: "unitSystem") == "metric")
        #expect(changed == ["unitSystem"])
    }

    @Test("a setting only this device has is uploaded so other devices get it")
    func localUploaded() {
        let local = defaults()
        local.set(#"{"trails":30}"#, forKey: "seasonGoals-2026")
        local.set("x", forKey: "showTopoMap")
        let remote = FakeStore()
        SettingsMirror(local: local, remote: remote).reconcile()
        #expect(remote.values == ["seasonGoals-2026": #"{"trails":30}"#])
    }

    @Test("goals are stored as text, and goals saved the old way (binary) still load")
    func goalsStorage() throws {
        let store = defaults()
        let season = Season(startYear: 2026)
        SeasonGoals(trails: 12).save(for: season, defaults: store)
        #expect(store.string(forKey: "seasonGoals-2026") != nil)
        #expect(SeasonGoals.load(for: season, defaults: store).trails == 12)

        let old = defaults()
        old.set(try JSONEncoder().encode(SeasonGoals(distanceKm: 100)), forKey: "seasonGoals-2026")
        #expect(SeasonGoals.load(for: season, defaults: old).distanceKm == 100)
    }

    @Test("the status line says what is going on")
    func status() {
        #expect(CloudSync.statusText(enabled: false, active: false, error: nil, signedIn: true).hasPrefix("Off"))
        #expect(CloudSync.statusText(enabled: true, active: false, error: nil, signedIn: false).contains("Sign in"))
        #expect(CloudSync.statusText(enabled: true, active: true, error: nil, signedIn: true).hasPrefix("On"))
        #expect(CloudSync.statusText(enabled: true, active: false, error: "no container", signedIn: true).contains("no container"))
        #expect(CloudSync.statusText(enabled: true, active: false, error: nil, signedIn: true).contains("next time"))
    }

    @Test("the models have defaults for every property, which CloudKit requires")
    func defaultsExist() {
        // A no-argument session and mark build without any values supplied.
        let session = Session()
        #expect(session.trailIDs.isEmpty && session.distanceKm == 0)
        let mark = TrailMark(trailName: "x", seasonStartYear: 2026)
        #expect(mark.manualCount == 0 && !mark.excluded)
    }
}
