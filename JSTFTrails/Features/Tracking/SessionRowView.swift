import SwiftUI

/// One session in a list: date and trail count on the left, distance and duration on the right.
struct SessionRowView: View {
    let session: Session

    var body: some View {
        HStack(spacing: 12) {
            RouteThumbnailView(session: session)
            VStack(alignment: .leading, spacing: 3) {
                if let name = session.customName {
                    Text(name).font(.subheadline.bold()).lineLimit(1)
                } else {
                    Text(session.date, style: .date).font(.subheadline.bold())
                }
                let trailCount = TrailDataService.shared.namedTrails(forSegmentIDs: session.trailIDs).count
                let trails = "\(trailCount) trail\(trailCount == 1 ? "" : "s")"
                // A named session shows its date here, since the name took the title's place.
                Text(session.customName == nil ? trails : "\(session.date.formatted(date: .abbreviated, time: .omitted)) · \(trails)")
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
