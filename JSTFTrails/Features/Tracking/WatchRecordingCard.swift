import SwiftUI

/// Shown on the Map tab while the Apple Watch is recording a session and this phone is not: the Watch's
/// clock and distance, with Pause/Resume and End so the session can be controlled from the phone.
struct WatchRecordingCard: View {
    let bridge: WatchBridge
    @State private var confirmingEnd = false
    /// True after a command couldn't be delivered because the Watch wasn't reachable.
    @State private var sendFailed = false

    var body: some View {
        // Redraw every second so the clock keeps moving between the Watch's updates.
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let live = bridge.watchLiveIsFresh ? bridge.watchLive : nil
            HStack(spacing: 12) {
                Image(systemName: "applewatch.radiowaves.left.and.right")
                    .font(.title3)
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text(live?.isPaused == true ? "Apple Watch paused" : "Apple Watch is recording")
                        .font(.subheadline.weight(.semibold))
                    if let live {
                        Text("\(Session.clockString(live.elapsed(at: timeline.date))) · \(UnitSettings.shared.system.distanceText(km: live.distanceKm))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Waiting for the Watch…").font(.caption).foregroundStyle(.secondary)
                    }
                    if sendFailed {
                        Text("Couldn't reach the Watch. End the session on the Watch.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                Spacer(minLength: 4)
                if let live {
                    Button {
                        sendFailed = !bridge.send(live.isPaused ? .resume : .pause)
                    } label: {
                        Image(systemName: live.isPaused ? "play.fill" : "pause.fill")
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(live.isPaused ? "Resume Watch session" : "Pause Watch session")
                }
                // End is offered even before the Watch's numbers arrive, so the session can always be stopped.
                Button(role: .destructive) {
                    confirmingEnd = true
                } label: {
                    Image(systemName: "stop.fill")
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("End Watch session")
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 16)
        }
        .confirmationDialog("End the Watch session?", isPresented: $confirmingEnd, titleVisibility: .visible) {
            Button("Save & End") { sendFailed = !bridge.send(.end) }
            Button("Discard", role: .destructive) { sendFailed = !bridge.send(.discard) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The session is saved on the Watch and then appears here.")
        }
    }
}
