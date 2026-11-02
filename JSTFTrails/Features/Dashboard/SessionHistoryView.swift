import SwiftUI
import SwiftData

/// Every recorded session, newest first, grouped by season.
struct SessionHistoryView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Session.date, order: .reverse) private var sessions: [Session]
    @State private var selectedSession: Session?
    @State private var confirmingRedetect = false
    @State private var isRedetecting = false
    @State private var redetectMessage: String?

    /// Sessions grouped by season, newest season first (each group is already newest-first).
    private var groups: [(season: Season, sessions: [Session])] {
        Dictionary(grouping: sessions, by: \.season)
            .map { (season: $0.key, sessions: $0.value) }
            .sorted { $0.season > $1.season }
    }

    var body: some View {
        List {
            ForEach(groups, id: \.season) { group in
                Section(header: Text(group.season.label), footer: footer(for: group.sessions)) {
                    ForEach(group.sessions) { session in
                        Button {
                            selectedSession = session
                        } label: {
                            SessionRowView(session: session)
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
                }
            }
        }
        .navigationTitle("All Sessions")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        confirmingRedetect = true
                    } label: {
                        Label("Re-detect Trails…", systemImage: "arrow.triangle.2.circlepath")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .disabled(sessions.isEmpty || isRedetecting)
                .accessibilityLabel("More")
            }
        }
        .confirmationDialog("Re-detect trails?", isPresented: $confirmingRedetect, titleVisibility: .visible) {
            Button("Re-detect \(sessions.count) Session\(sessions.count == 1 ? "" : "s")") {
                isRedetecting = true
                Task {
                    let result = await TrailRedetection.run(on: sessions, context: modelContext)
                    isRedetecting = false
                    redetectMessage = result.summary
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Recomputes which trails each saved session covered, from its recorded GPS track, using the current rules. Your manual adjustments aren't changed, and sessions without a track are skipped.")
        }
        .alert("Re-detect Trails", isPresented: Binding(
            get: { redetectMessage != nil },
            set: { if !$0 { redetectMessage = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(redetectMessage ?? "")
        }
        .overlay {
            if isRedetecting {
                ProgressView("Re-detecting…")
                    .padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .overlay {
            if sessions.isEmpty {
                ContentUnavailableView(
                    "No Sessions Yet",
                    systemImage: "figure.skiing.crosscountry",
                    description: Text("Sessions you record will show up here.")
                )
            }
        }
        .sheet(item: $selectedSession) { session in
            SessionSummaryView(session: session)
        }
    }

    private func footer(for sessions: [Session]) -> some View {
        let km = sessions.reduce(0) { $0 + $1.distanceKm }
        return Text("\(sessions.count) session\(sessions.count == 1 ? "" : "s") · \(UnitSettings.shared.system.distanceText(km: km, decimals: 1))")
    }
}
