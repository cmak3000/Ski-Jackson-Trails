import SwiftUI

/// The season checklist on the Watch: every JSTF trail, with a check and a count once skied.
struct WatchSeasonView: View {
    let store: WatchSeasonStore

    private let trails = TrailDataService.shared.namedTrails

    var body: some View {
        let counts = store.currentCounts
        let skiedCount = trails.filter { counts[$0.name, default: 0] > 0 }.count
        List {
            Section {
                ForEach(trails) { trail in
                    row(trail, count: counts[trail.name, default: 0])
                }
            } header: {
                Text("\(skiedCount) of \(trails.count) skied")
                    .font(.headline)
                    .textCase(nil)
            }
        }
        .navigationTitle("Season \(Season.current.label)")
    }

    private func row(_ trail: NamedTrail, count: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: trail.difficulty.symbol)
                .font(.caption2)
                .foregroundStyle(trail.difficulty.color)
            Text(trail.name)
                .font(.footnote)
                .lineLimit(2)
            Spacer(minLength: 2)
            if count > 0 {
                Text("\(count)×").font(.footnote.monospacedDigit()).foregroundStyle(.green)
            }
        }
        .opacity(count > 0 ? 1 : 0.55)
        .accessibilityElement(children: .combine)
        .accessibilityValue(count > 0 ? "skied \(count) times" : "not skied yet")
    }
}
