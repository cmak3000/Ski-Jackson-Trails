import SwiftUI

/// One session in a list: date and trail count on the left, distance and duration on the right.
struct SessionRowView: View {
    let session: Session

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(session.date, style: .date).font(.subheadline.bold())
                let trailCount = TrailDataService.shared.namedTrails(forSegmentIDs: session.trailIDs).count
                Text("\(trailCount) trail\(trailCount == 1 ? "" : "s")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(UnitSettings.shared.system.distanceText(km: session.distanceKm, decimals: 1)).font(.subheadline)
                Text(session.formattedDuration).font(.caption).foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }
}
