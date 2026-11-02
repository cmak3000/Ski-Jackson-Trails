import SwiftUI

/// Renders as a `List` Section — must be placed inside a `List` so the swipe
/// actions (±1 times skied) work.
struct TrailProgressList: View {
    let counts: [String: Int]
    let excludedNames: Set<String>
    /// Filters rows by trail name (empty shows everything).
    let searchText: String
    let onAdjust: (String, Int) -> Void
    let onSetExcluded: (String, Bool) -> Void
    let onEdit: (String) -> Void
    @State private var filterDifficulty: Difficulty? = nil
    @State private var showRemoved = false

    /// Already consolidated and sorted by JSTF trail number (computed once in the data service).
    private var filteredTrails: [NamedTrail] {
        TrailDataService.shared.namedTrails
            .filter { filterDifficulty == nil || $0.difficulty == filterDifficulty }
            .filter { searchText.isEmpty || $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    /// Active (not removed) trails shown in the main list.
    private var trails: [NamedTrail] {
        filteredTrails.filter { !excludedNames.contains($0.name) }
    }

    private var removedTrails: [NamedTrail] {
        filteredTrails.filter { excludedNames.contains($0.name) }
    }

    private func count(_ trail: NamedTrail) -> Int { counts[trail.name] ?? 0 }

    private var skiedCount: Int { trails.filter { count($0) > 0 }.count }

    var body: some View {
        Section {
            // Progress + filter chips (non-swipeable header rows)
            ProgressView(value: Double(skiedCount), total: Double(max(1, trails.count))) {
                HStack {
                    Text("Trail Progress").font(.subheadline.weight(.medium))
                    Spacer()
                    Text("\(skiedCount)/\(trails.count)").foregroundStyle(.secondary).font(.subheadline)
                }
            }
            .tint(.green)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    FilterChip(label: "All", isSelected: filterDifficulty == nil) {
                        filterDifficulty = nil
                    }
                    ForEach(Difficulty.allCases, id: \.self) { diff in
                        FilterChip(label: diff.label, isSelected: filterDifficulty == diff) {
                            filterDifficulty = filterDifficulty == diff ? nil : diff
                        }
                    }
                }
            }
            .listRowSeparator(.hidden)

            ForEach(trails) { trail in
                TrailProgressRow(trail: trail, count: count(trail))
                    .contentShape(Rectangle())
                    .onTapGesture { onEdit(trail.name) }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button { onAdjust(trail.name, 1) } label: {
                            Label("Skied +1", systemImage: "plus.circle.fill")
                        }
                        .tint(.green)
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button { onAdjust(trail.name, -1) } label: {
                            Label("−1", systemImage: "minus.circle")
                        }
                        .tint(.gray)
                        .disabled(count(trail) == 0)
                    }
            }

            if !removedTrails.isEmpty {
                Button {
                    withAnimation { showRemoved.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: showRemoved ? "chevron.down" : "chevron.right")
                        Text("Removed this season (\(removedTrails.count))")
                        Spacer()
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                if showRemoved {
                    ForEach(removedTrails) { trail in
                        TrailProgressRow(trail: trail, count: count(trail))
                            .opacity(0.5)
                            .contentShape(Rectangle())
                            .onTapGesture { onEdit(trail.name) }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button { onSetExcluded(trail.name, false) } label: {
                                    Label("Restore", systemImage: "arrow.uturn.backward")
                                }
                                .tint(.green)
                            }
                    }
                }
            }
        }
    }
}

private struct TrailProgressRow: View {
    fileprivate let trail: NamedTrail
    let count: Int

    private var isSkied: Bool { count > 0 }

    /// "17a. ◆ South Ellis River Trail" — difficulty symbol inserted after the number.
    private var titleText: Text {
        let (number, rest) = splitNumber(trail.name)
        let symbol = Text(Image(systemName: trail.difficulty.symbol))
            .foregroundColor(trail.difficulty.color)
        if number.isEmpty {
            return symbol + Text(" " + rest)
        }
        return Text(number + " ") + symbol + Text(" " + rest)
    }

    private func splitNumber(_ name: String) -> (String, String) {
        guard let range = name.range(of: ". ") else { return ("", name) }
        let number = String(name[..<range.lowerBound]) + "."   // "17a."
        let rest = String(name[range.upperBound...])
        return (number, rest)
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isSkied ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isSkied ? .green : .secondary)
                .font(.title3)

            VStack(alignment: .leading, spacing: 2) {
                titleText.font(.subheadline)
                Text("\(UnitSettings.shared.system.distanceText(miles: trail.lengthMi)) · \(trail.difficulty.label)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()

            if count > 0 {
                Text("×\(count)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.green.opacity(0.12), in: Capsule())
            }
        }
    }
}

private struct FilterChip: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.caption.bold())
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSelected ? Color.accentColor : Color.secondary.opacity(0.15))
                .foregroundStyle(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
