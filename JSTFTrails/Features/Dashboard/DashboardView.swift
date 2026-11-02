import SwiftUI
import SwiftData

struct DashboardView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppRouter.self) private var router
    @Query(sort: \Session.date, order: .reverse) private var allSessions: [Session]
    @Query private var allMarks: [TrailMark]
    @State private var selectedSeason: Season = .current

    private var seasonSessions: [Session] {
        allSessions.filter { $0.season == selectedSeason }
    }

    /// Seasons that have sessions, plus the current one — newest first.
    private var availableSeasons: [Season] {
        var seasons = Set(allSessions.map(\.season))
        seasons.insert(.current)
        return seasons.sorted(by: >)
    }

    @State private var editTarget: EditTarget?
    @State private var selectedSession: Session?
    @State private var searchText = ""
    @State private var showingAbout = false
    @State private var goals = SeasonGoals()
    @State private var editingGoals = false
    /// Climb per session (meters), worked out in the background the first time it is needed.
    @State private var climbBySession: [UUID: Double] = [:]

    /// Displayed "times skied" = auto-detected sessions + manual adjustment (≥ 0).
    private func displayedCount(_ name: String) -> Int {
        SeasonProgress.count(for: name, sessions: allSessions, marks: allMarks, season: selectedSeason)
    }

    /// Per-trail displayed counts for the list (computed once per render).
    private var counts: [String: Int] {
        SeasonProgress.counts(sessions: allSessions, marks: allMarks, season: selectedSeason)
    }

    /// Trails removed from the selected season.
    private var excludedNames: Set<String> {
        SeasonProgress.excludedNames(marks: allMarks, season: selectedSeason)
    }

    private var totalDistanceKm: Double {
        seasonSessions.reduce(0) { $0 + $1.distanceKm }
    }

    private var maxSpeedMph: Double {
        seasonSessions.map(\.maxSpeedMph).max() ?? 0
    }

    var body: some View {
        // Computed once per render and shared by the stats and the list.
        let counts = self.counts
        let excludedNames = self.excludedNames
        let seasonTrailCount = counts.filter { !excludedNames.contains($0.key) && $0.value > 0 }.count

        let climbMeters = seasonSessions.reduce(0) { $0 + (climbBySession[$1.id] ?? 0) }
        let stats = seasonSessions.map { session in
            SessionStat(
                date: session.date, distanceKm: session.distanceKm,
                climbMeters: climbBySession[session.id] ?? 0,
                trailNames: Set(TrailDataService.shared.namedTrails(forSegmentIDs: session.trailIDs).map(\.name))
                    .subtracting(excludedNames))
        }
        let isCurrentSeason = selectedSeason == .current

        NavigationStack {
            List {
                statsSection(trailCount: seasonTrailCount)
                SeasonGoalsSection(
                    progress: GoalProgress.all(
                        goals: goals, trails: seasonTrailCount, distanceKm: totalDistanceKm,
                        climbMeters: climbMeters, sessions: seasonSessions.count),
                    onEdit: { editingGoals = true })
                SeasonChartsSection(
                    weeks: SeasonStats.weeklyTotals(stats, through: isCurrentSeason ? Date() : (stats.map(\.date).max() ?? Date())),
                    trailPoints: SeasonStats.trailsOverTime(stats),
                    trailTotal: TrailDataService.shared.namedTrails.count - excludedNames.count)
                TrailProgressList(
                    counts: counts,
                    excludedNames: excludedNames,
                    searchText: searchText,
                    onAdjust: adjust,
                    onSetExcluded: setExcluded,
                    onEdit: { name in
                        editTarget = EditTarget(
                            name: name,
                            count: displayedCount(name),
                            excluded: excludedNames.contains(name)
                        )
                    }
                )
                if !seasonSessions.isEmpty {
                    recentSessionsSection
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $searchText, prompt: "Search trails")
            .sheet(item: $selectedSession) { session in
                SessionSummaryView(session: session)
            }
            .navigationTitle("Season Dashboard")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingAbout = true } label: { Image(systemName: "info.circle") }
                        .accessibilityLabel("About")
                }
                ToolbarItem(placement: .topBarTrailing) { seasonPicker }
            }
            .sheet(isPresented: $showingAbout) { AboutView() }
            .sheet(isPresented: $editingGoals) {
                GoalsEditorSheet(season: selectedSeason, goals: goals) { newGoals in
                    goals = newGoals
                    newGoals.save(for: selectedSeason)
                }
            }
            .onAppear { goals = SeasonGoals.load(for: selectedSeason) }
            .onChange(of: selectedSeason) { _, season in goals = SeasonGoals.load(for: season) }
            .task(id: seasonSessions.map(\.id)) { await loadClimbs() }
            .sheet(item: $editTarget) { target in
                TrailActionSheet(
                    name: target.name,
                    initialCount: target.count,
                    excluded: target.excluded,
                    onSave: { setCount(target.name, to: $0) },
                    onSeeOnMap: {
                        router.focusTrailName = target.name
                        router.selectedTab = 0
                    },
                    onSetExcluded: { setExcluded(target.name, $0) }
                )
            }
        }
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

    // MARK: - Marking

    /// Sets the absolute displayed count by storing the manual delta over auto-detection.
    private func setCount(_ name: String, to newCount: Int) {
        SeasonProgress.setCount(
            name, to: newCount, season: selectedSeason,
            sessions: allSessions, marks: allMarks, context: modelContext
        )
    }

    /// Bumps the displayed count up or down by `delta` (never below 0).
    private func adjust(_ name: String, by delta: Int) {
        setCount(name, to: displayedCount(name) + delta)
    }

    /// Removes/restores a trail for the selected season.
    private func setExcluded(_ name: String, _ value: Bool) {
        mark(for: name).excluded = value
        try? modelContext.save()
    }

    /// Existing mark for (trail, selected season), creating one if needed.
    private func mark(for name: String) -> TrailMark {
        if let existing = allMarks.first(where: {
            $0.trailName == name && $0.seasonStartYear == selectedSeason.startYear
        }) {
            return existing
        }
        let new = TrailMark(trailName: name, seasonStartYear: selectedSeason.startYear)
        modelContext.insert(new)
        return new
    }

    // MARK: - Sections

    private var seasonPicker: some View {
        Menu {
            ForEach(availableSeasons) { season in
                Button {
                    selectedSeason = season
                } label: {
                    if season == selectedSeason {
                        Label(season.label, systemImage: "checkmark")
                    } else {
                        Text(season.label)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(selectedSeason.label)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .font(.subheadline.weight(.medium))
        }
    }

    private func statsSection(trailCount: Int) -> some View {
        Section(selectedSeason == .current ? "This Season" : "Season \(selectedSeason.label)") {
            let sessions = miniStat(value: "\(seasonSessions.count)", label: "Sessions")
            let units = UnitSettings.shared.system
            let distance = miniStat(value: units.distanceText(km: totalDistanceKm, decimals: 1), label: "Distance")
            let topSpeed = miniStat(value: units.speedText(mph: maxSpeedMph), label: "Top Speed")
            let trailsSkied = miniStat(value: "\(trailCount)", label: "Trails Skied")

            if dynamicTypeSize.isAccessibilitySize {
                // Four columns can't fit large text; stack the stats 2 × 2 instead.
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                    sessions
                    distance
                    topSpeed
                    trailsSkied
                }
            } else {
                HStack(spacing: 0) {
                    sessions
                    Divider().frame(height: 40)
                    distance
                    Divider().frame(height: 40)
                    topSpeed
                    Divider().frame(height: 40)
                    trailsSkied
                }
            }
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
    }

    private var recentSessionsSection: some View {
        Section("Recent Sessions") {
            ForEach(seasonSessions.prefix(5)) { session in
                Button {
                    selectedSession = session
                } label: {
                    SessionRowView(session: session)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        modelContext.delete(session)
                        try? modelContext.save()
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
            NavigationLink {
                SessionHistoryView()
            } label: {
                Label("All Sessions", systemImage: "clock.arrow.circlepath")
            }
        }
    }
}

struct EditTarget: Identifiable {
    let id = UUID()
    let name: String
    let count: Int
    let excluded: Bool
}

/// Actions for one trail in the selected season: log times skied, view on the
/// map, and remove/restore it from the season.
private struct TrailActionSheet: View {
    let name: String
    @State private var count: Int
    let excluded: Bool
    let onSave: (Int) -> Void
    let onSeeOnMap: () -> Void
    let onSetExcluded: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss

    init(
        name: String,
        initialCount: Int,
        excluded: Bool,
        onSave: @escaping (Int) -> Void,
        onSeeOnMap: @escaping () -> Void,
        onSetExcluded: @escaping (Bool) -> Void
    ) {
        self.name = name
        self._count = State(initialValue: initialCount)
        self.excluded = excluded
        self.onSave = onSave
        self.onSeeOnMap = onSeeOnMap
        self.onSetExcluded = onSetExcluded
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text(name).font(.headline).multilineTextAlignment(.center)

                if excluded {
                    Label("Removed from this season", systemImage: "minus.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Stepper(value: $count, in: 0...99) {
                        HStack {
                            Text("Times skied")
                            Spacer()
                            Text("\(count)")
                                .font(.title2.bold().monospacedDigit())
                                .foregroundStyle(count > 0 ? .green : .secondary)
                        }
                    }
                    Text("Adjust if a session wasn’t tracked automatically.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                Button {
                    if !excluded { onSave(count) }
                    onSeeOnMap()
                    dismiss()
                } label: {
                    Label("See on Map", systemImage: "map").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                if excluded {
                    Button {
                        onSetExcluded(false)
                        dismiss()
                    } label: {
                        Label("Restore to Season", systemImage: "arrow.uturn.backward")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.green)
                } else {
                    Button(role: .destructive) {
                        onSetExcluded(true)
                        dismiss()
                    } label: {
                        Label("Remove from Season", systemImage: "minus.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                Spacer()
            }
            .padding()
            .navigationTitle("Trail Options")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if !excluded {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { onSave(count); dismiss() }
                    }
                }
            }
        }
        .presentationDetents([.height(excluded ? 300 : 380)])
    }
}
