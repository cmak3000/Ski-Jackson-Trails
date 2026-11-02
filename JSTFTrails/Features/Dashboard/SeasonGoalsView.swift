import SwiftUI

/// Progress toward the season's goals, one bar per goal, with a button to change them.
struct SeasonGoalsSection: View {
    let progress: [GoalProgress]
    let onEdit: () -> Void

    var body: some View {
        Section("Season Goals") {
            if progress.isEmpty {
                Button {
                    onEdit()
                } label: {
                    Label("Set a season goal", systemImage: "target")
                }
            } else {
                ForEach(progress) { item in
                    row(item)
                }
                Button("Edit Goals", action: onEdit)
                    .font(.subheadline)
            }
        }
    }

    private func row(_ item: GoalProgress) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(item.kind.title, systemImage: item.kind.symbol)
                    .font(.subheadline)
                Spacer()
                if item.isMet {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
                Text("\(GoalFormat.text(item.kind, item.current)) of \(GoalFormat.text(item.kind, item.target))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: item.fraction)
                .tint(item.isMet ? .green : .blue)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(Int(item.fraction * 100)) percent")
    }
}

/// How goal numbers are shown, in the chosen units.
enum GoalFormat {
    @MainActor
    static func text(_ kind: GoalKind, _ value: Double) -> String {
        let units = UnitSettings.shared.system
        switch kind {
        case .trails, .sessions: return "\(Int(value.rounded()))"
        case .distance: return units.distanceText(km: value, decimals: 0)
        case .climb: return units.elevationText(meters: value)
        }
    }
}

/// Choose which goals to track this season and what each one is.
struct GoalsEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let season: Season
    let onSave: (SeasonGoals) -> Void
    @State private var draft: SeasonGoals

    init(season: Season, goals: SeasonGoals, onSave: @escaping (SeasonGoals) -> Void) {
        self.season = season
        self.onSave = onSave
        _draft = State(initialValue: goals)
    }

    private var units: UnitSystem { UnitSettings.shared.system }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(GoalKind.allCases) { kind in
                        goalRow(kind)
                    }
                } footer: {
                    Text("Goals are for the \(season.label) season and stay on this device.")
                }
            }
            .navigationTitle("Season Goals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(draft)
                        dismiss()
                    }
                }
            }
        }
    }

    // MARK: - Rows

    private func goalRow(_ kind: GoalKind) -> some View {
        let isOn = Binding(
            get: { draft.target(for: kind) != nil },
            set: { on in set(kind, to: on ? defaultTarget(kind) : nil) }
        )
        return VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: isOn) {
                Label(kind.title, systemImage: kind.symbol)
            }
            if let target = draft.target(for: kind) {
                valueAdjuster(kind, target: target)
            }
        }
    }

    /// The goal's value between a big minus and plus button, kept well apart so they are easy to hit
    /// and cannot be mistaken for each other.
    private func valueAdjuster(_ kind: GoalKind, target: Double) -> some View {
        let shown = display(kind, stored: target)
        let limits = range(kind)
        func change(by amount: Double) {
            let newValue = min(max(shown + amount, limits.lowerBound), limits.upperBound)
            set(kind, to: stored(kind, display: newValue))
        }
        return HStack(spacing: 0) {
            Button { change(by: -step(kind)) } label: {
                Image(systemName: "minus").font(.title3.weight(.semibold)).frame(width: 52, height: 44)
            }
            .disabled(shown <= limits.lowerBound)
            Spacer(minLength: 12)
            Text(label(kind, stored: target))
                .font(.title3.weight(.semibold).monospacedDigit())
                .multilineTextAlignment(.center)
            Spacer(minLength: 12)
            Button { change(by: step(kind)) } label: {
                Image(systemName: "plus").font(.title3.weight(.semibold)).frame(width: 52, height: 44)
            }
            .disabled(shown >= limits.upperBound)
        }
        // Bordered buttons take only their own taps, not the whole form row's.
        .buttonStyle(.bordered)
        .controlSize(.large)
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.title)
        .accessibilityValue(label(kind, stored: target))
        .accessibilityAdjustableAction { direction in
            change(by: direction == .increment ? step(kind) : -step(kind))
        }
    }

    /// Writes a target (in stored units) into the draft.
    private func set(_ kind: GoalKind, to value: Double?) {
        switch kind {
        case .trails: draft.trails = value.map { Int($0.rounded()) }
        case .distance: draft.distanceKm = value
        case .climb: draft.climbMeters = value
        case .sessions: draft.sessions = value.map { Int($0.rounded()) }
        }
    }

    /// A reasonable starting point when a goal is switched on.
    private func defaultTarget(_ kind: GoalKind) -> Double {
        switch kind {
        case .trails: return 30
        case .distance: return units == .imperial ? 100 / UnitSystem.milesPerKm : 150
        case .climb: return units == .imperial ? 5000 / UnitSystem.feetPerMeter : 1500
        case .sessions: return 20
        }
    }

    // Stored units (km, meters) <-> the units on screen (miles/km, feet/meters).

    private func display(_ kind: GoalKind, stored: Double) -> Double {
        switch kind {
        case .trails, .sessions: return stored
        case .distance: return units.distance(km: stored).rounded()
        case .climb: return units.elevation(meters: stored).rounded()
        }
    }

    private func stored(_ kind: GoalKind, display: Double) -> Double {
        switch kind {
        case .trails, .sessions: return display
        case .distance: return units == .imperial ? display / UnitSystem.milesPerKm : display
        case .climb: return units == .imperial ? display / UnitSystem.feetPerMeter : display
        }
    }

    private func range(_ kind: GoalKind) -> ClosedRange<Double> {
        switch kind {
        case .trails: return 1...Double(TrailDataService.shared.namedTrails.count)
        case .distance: return 10...3000
        case .climb: return units == .imperial ? 500...200_000 : 100...60_000
        case .sessions: return 1...150
        }
    }

    private func step(_ kind: GoalKind) -> Double {
        switch kind {
        case .trails, .sessions: return 1
        case .distance: return 10
        case .climb: return units == .imperial ? 500 : 100
        }
    }

    private func label(_ kind: GoalKind, stored: Double) -> String {
        switch kind {
        case .trails: return "\(Int(stored)) trails"
        case .sessions: return "\(Int(stored)) days"
        case .distance, .climb: return GoalFormat.text(kind, stored)
        }
    }
}
