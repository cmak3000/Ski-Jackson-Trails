import SwiftUI
import Charts

/// Season charts: distance and climb for each week, and how many different trails you have skied.
struct SeasonChartsSection: View {
    let weeks: [WeekTotal]
    let trailPoints: [TrailCountPoint]
    let trailTotal: Int

    private enum Kind: String, CaseIterable, Identifiable {
        case distance = "Distance", climb = "Climb", trails = "Trails"
        var id: String { rawValue }
    }

    @State private var selected: Kind = .distance

    var body: some View {
        Section("Season Charts") {
            if weeks.isEmpty {
                Text("Charts appear after your first session of the season.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Picker("Chart", selection: $selected) {
                    ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                switch selected {
                case .distance: weeklyChart(title: "Distance per week", unit: units.distanceUnit) {
                    units.distance(km: $0.distanceKm)
                }
                case .climb: weeklyChart(title: "Climb per week", unit: units.elevationUnit) {
                    units.elevation(meters: $0.climbMeters)
                }
                case .trails: trailsChart
                }
            }
        }
    }

    private var units: UnitSystem { UnitSettings.shared.system }

    private func weeklyChart(title: String, unit: String, value: @escaping (WeekTotal) -> Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(title) (\(unit))").font(.subheadline.weight(.medium))
            Chart(weeks) { week in
                BarMark(
                    x: .value("Week", week.weekStart, unit: .weekOfYear),
                    y: .value(unit, value(week))
                )
                .foregroundStyle(.blue.gradient)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
            .frame(height: 180)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(weeks.count) weeks, total \(Int(weeks.reduce(0) { $0 + value($1) })) \(unit)")
    }

    private var trailsChart: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Different trails skied").font(.subheadline.weight(.medium))
            Chart(trailPoints) { point in
                LineMark(x: .value("Date", point.date), y: .value("Trails", point.count))
                    .interpolationMethod(.stepEnd)
                    .foregroundStyle(.green)
                PointMark(x: .value("Date", point.date), y: .value("Trails", point.count))
                    .foregroundStyle(.green)
                    .symbolSize(30)
            }
            .chartYScale(domain: 0...max(trailTotal, trailPoints.last?.count ?? 0))
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
            .frame(height: 180)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Different trails skied")
        .accessibilityValue("\(trailPoints.last?.count ?? 0) of \(trailTotal)")
    }
}
