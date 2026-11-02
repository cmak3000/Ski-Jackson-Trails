import SwiftUI
import SwiftData
import Charts

struct TrailDetailSheet: View {
    let details: TrailDetails
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var sessions: [Session]
    @Query private var marks: [TrailMark]

    private let season = Season.current

    /// Times this trail was skied this season (recorded sessions + manual adjustment).
    private var timesSkied: Int {
        SeasonProgress.count(for: details.name, sessions: sessions, marks: marks, season: season)
    }

    private var isRemoved: Bool {
        SeasonProgress.excludedNames(marks: marks, season: season).contains(details.name)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    difficultyRow
                    statRow(label: "Length", value: String(format: "%.1f mi (%.1f km)", details.lengthMi, details.lengthKm))
                    if !details.grooming.isEmpty {
                        // OSM joins multiple values with ";" (e.g. "classic;skating").
                        statRow(
                            label: "Grooming",
                            value: details.grooming.split(separator: ";")
                                .map { $0.capitalized }
                                .joined(separator: ", ")
                        )
                    }
                    if details.lit {
                        statRow(label: "Lighting", value: "Lit for night skiing")
                    }
                    if details.segmentCount > 1 {
                        statRow(label: "Segments", value: "\(details.segmentCount)")
                    }
                }

                Section("Season \(season.label)") {
                    if isRemoved {
                        Label("Removed from this season", systemImage: "minus.circle")
                            .foregroundStyle(.secondary)
                    } else {
                        Stepper(
                            value: Binding(
                                get: { timesSkied },
                                set: { newValue in
                                    SeasonProgress.setCount(
                                        details.name, to: newValue, season: season,
                                        sessions: sessions, marks: marks, context: modelContext
                                    )
                                }
                            ),
                            in: 0...99
                        ) {
                            HStack {
                                Label(timesSkied > 0 ? "Skied" : "Not skied yet",
                                      systemImage: timesSkied > 0 ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(timesSkied > 0 ? .green : .secondary)
                                Spacer()
                                if timesSkied > 0 {
                                    Text("×\(timesSkied)").font(.headline.monospacedDigit())
                                }
                            }
                        }
                    }
                }

                if !details.elevationProfile.isEmpty {
                    Section("Elevation") {
                        ElevationProfileView(details: details)
                            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                    }
                }
            }
            .navigationTitle(details.name)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var difficultyRow: some View {
        HStack {
            Text("Difficulty")
                .foregroundStyle(.secondary)
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: details.difficulty.symbol)
                    .foregroundStyle(details.difficulty.color)
                Text(details.difficulty.label)
            }
        }
    }

    private func statRow(label: String, value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value)
        }
    }

}

private struct ElevationProfileView: View {
    let details: TrailDetails

    private var profile: [ElevationSample] { details.elevationProfile }

    private var minFeet: Double { profile.map(\.elevationFeet).min() ?? 0 }
    private var maxFeet: Double { profile.map(\.elevationFeet).max() ?? 0 }
    private var baseline: Double { minFeet - (maxFeet - minFeet) * 0.15 }  // a little headroom below

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Chart {
                ForEach(profile) { sample in
                    AreaMark(
                        x: .value("Distance", sample.distanceMiles),
                        yStart: .value("Base", baseline),
                        yEnd: .value("Elevation", sample.elevationFeet)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.blue.opacity(0.35), .blue.opacity(0.05)],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.catmullRom)

                    LineMark(
                        x: .value("Distance", sample.distanceMiles),
                        y: .value("Elevation", sample.elevationFeet)
                    )
                    .foregroundStyle(.blue)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .interpolationMethod(.catmullRom)
                }

                if let first = profile.first {
                    PointMark(
                        x: .value("Distance", first.distanceMiles),
                        y: .value("Elevation", first.elevationFeet)
                    )
                    .foregroundStyle(.green)
                    .symbolSize(90)
                }
                if let last = profile.last {
                    PointMark(
                        x: .value("Distance", last.distanceMiles),
                        y: .value("Elevation", last.elevationFeet)
                    )
                    .foregroundStyle(.red)
                    .symbol(.square)
                    .symbolSize(80)
                }
            }
            .chartYScale(domain: baseline...(maxFeet + (maxFeet - minFeet) * 0.1))
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let ft = value.as(Double.self) {
                            Text("\(Int(ft)) ft").font(.caption2)
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let mi = value.as(Double.self) {
                            Text(String(format: "%.2f mi", mi)).font(.caption2)
                        }
                    }
                }
            }
            .frame(height: 160)

            HStack(spacing: 0) {
                profileStat(value: String(format: "%.1f mi", details.lengthMi), label: "Distance")
                Divider().frame(height: 32)
                profileStat(value: "\(Int(details.elevationGainFt)) ft", label: "Climb")
                Divider().frame(height: 32)
                profileStat(value: "\(Int(details.elevationLossFt)) ft", label: "Descent")
            }
        }
    }

    private func profileStat(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
