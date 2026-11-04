import SwiftUI
import SwiftData

/// The season picker, shared by the Season and You tabs (they always show the same season).
struct SeasonPickerMenu: View {
    @Environment(AppRouter.self) private var router
    let seasons: [Season]

    var body: some View {
        Menu {
            ForEach(seasons) { season in
                Button {
                    router.selectedSeason = season
                } label: {
                    if season == router.selectedSeason {
                        Label(season.label, systemImage: "checkmark")
                    } else {
                        Text(season.label)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(router.selectedSeason.label)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .font(.subheadline.weight(.medium))
        }
    }
}

/// Your season at a glance: totals, goals and charts. (The trail checklist and the list of
/// sessions are on the Season tab.)
struct YouView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(sort: \Session.date, order: .reverse) private var allSessions: [Session]
    @Query private var allMarks: [TrailMark]

    @State private var goals = SeasonGoals()
    @State private var editingGoals = false
    @State private var showingAbout = false
    /// Climb per session (meters), worked out in the background the first time it is needed.
    @State private var climbBySession: [UUID: Double] = [:]

    private var season: Season { router.selectedSeason }

    private var seasonSessions: [Session] {
        allSessions.filter { $0.season == season }
    }

    /// Seasons that have sessions, plus the current one — newest first.
    private var availableSeasons: [Season] {
        var seasons = Set(allSessions.map(\.season))
        seasons.insert(.current)
        return seasons.sorted(by: >)
    }

    var body: some View {
        let excluded = SeasonProgress.excludedNames(marks: allMarks, season: season)
        let counts = SeasonProgress.counts(sessions: allSessions, marks: allMarks, season: season)
        let trailCount = counts.filter { !excluded.contains($0.key) && $0.value > 0 }.count
        let distanceKm = seasonSessions.reduce(0) { $0 + $1.distanceKm }
        let daysSkied = SeasonStats.daysSkied(seasonSessions.map(\.date))
        let topSpeedMph = seasonSessions.map(\.maxSpeedMph).max() ?? 0
        let climbMeters = seasonSessions.reduce(0) { $0 + (climbBySession[$1.id] ?? 0) }
        let stats = seasonSessions.map { session in
            SessionStat(
                date: session.date, distanceKm: session.distanceKm,
                climbMeters: climbBySession[session.id] ?? 0,
                trailNames: Set(TrailDataService.shared.namedTrails(forSegmentIDs: session.trailIDs).map(\.name))
                    .subtracting(excluded))
        }

        NavigationStack {
            List {
                statsSection(trailCount: trailCount, distanceKm: distanceKm, days: daysSkied,
                             topSpeedMph: topSpeedMph, climbMeters: climbMeters)
                SeasonGoalsSection(
                    progress: GoalProgress.all(
                        goals: goals, trails: trailCount, distanceKm: distanceKm,
                        climbMeters: climbMeters, sessions: daysSkied),
                    onEdit: { editingGoals = true })
                SeasonChartsSection(
                    weeks: SeasonStats.weeklyTotals(
                        stats, through: season == .current ? Date() : (stats.map(\.date).max() ?? Date())),
                    trailPoints: SeasonStats.trailsOverTime(stats),
                    trailTotal: TrailDataService.shared.namedTrails.count - excluded.count)
            }
            .listStyle(.insetGrouped)
            .navigationTitle("You")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingAbout = true } label: { Image(systemName: "info.circle") }
                        .accessibilityLabel("About and settings")
                }
                ToolbarItem(placement: .topBarTrailing) { SeasonPickerMenu(seasons: availableSeasons) }
            }
            .sheet(isPresented: $showingAbout) { AboutView() }
            .sheet(isPresented: $editingGoals) {
                GoalsEditorSheet(season: season, goals: goals) { newGoals in
                    goals = newGoals
                    newGoals.save(for: season)
                }
            }
            .onAppear { goals = SeasonGoals.load(for: season) }
            .onChange(of: router.selectedSeason) { _, newSeason in goals = SeasonGoals.load(for: newSeason) }
            .task(id: seasonSessions.map(\.id)) { await loadClimbs() }
        }
    }

    // MARK: - Totals

    private func statsSection(trailCount: Int, distanceKm: Double, days: Int, topSpeedMph: Double,
                              climbMeters: Double) -> some View {
        Section(season == .current ? "This Season" : "Season \(season.label)") {
            let units = UnitSettings.shared.system
            let tiles = [
                miniStat(value: "\(days)", label: "Days Skied"),
                miniStat(value: "\(seasonSessions.count)", label: "Sessions"),
                miniStat(value: units.distanceText(km: distanceKm, decimals: 1), label: "Distance"),
                miniStat(value: units.elevationText(meters: climbMeters), label: "Climb"),
                miniStat(value: units.speedText(mph: topSpeedMph), label: "Top Speed"),
                miniStat(value: "\(trailCount)", label: "Trails Skied"),
            ]
            // Six tiles: two rows of three (or one column at large text sizes).
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()),
                                     count: dynamicTypeSize.isAccessibilitySize ? 1 : 3),
                      spacing: 16) {
                ForEach(tiles.indices, id: \.self) { tiles[$0] }
            }
            .padding(.vertical, 4)
        }
    }

    private func miniStat(value: String, label: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.title3.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Climb

    /// Works out the climb of any session in the season that isn't known yet, off the main thread
    /// (it decodes the route and looks up the ground height at every point).
    private func loadClimbs() async {
        let missing = seasonSessions
            .filter { climbBySession[$0.id] == nil }
            .map { ($0.id, $0.trackPointsData) }
        guard !missing.isEmpty else { return }
        let computed = await Task.detached(priority: .utility) {
            missing.map { id, data -> (UUID, Double) in
                let points = (try? JSONDecoder().decode([TrackPoint].self, from: data)) ?? []
                return (id, ElevationGain.compute(from: points).gainMeters)
            }
        }.value
        for (id, climb) in computed { climbBySession[id] = climb }
    }
}
