import SwiftUI
import SwiftData

struct ActiveSessionView: View {
    @Environment(\.modelContext) private var modelContext
    let tracker: SessionTracker
    @Binding var isPresented: Bool
    /// Set to the saved session so the presenter can show its summary.
    @Binding var completedSession: Session?

    @State private var showStopConfirm = false
    @State private var confirmingDiscard = false
    @State private var showMap = false
    @State private var isSaving = false

    // Scale with Dynamic Type; the large readouts scale relative to a large text style.
    @ScaledMetric(relativeTo: .largeTitle) private var timerSize: CGFloat = 56
    @ScaledMetric(relativeTo: .title) private var statSize: CGFloat = 42

    private var hasRecordedMovement: Bool { tracker.hasRecordedMovement }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                // Top: elapsed time
                Text(Session.clockString(tracker.elapsedSeconds))
                    .font(.system(size: timerSize, weight: .thin, design: .monospaced))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .foregroundStyle(.white)
                    .opacity(tracker.isPaused ? 0.5 : 1)
                    .padding(.top, 20)
                    .accessibilityLabel("Elapsed time")
                    .accessibilityValue(
                        Duration.seconds(Int(tracker.elapsedSeconds))
                            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
                    )

                // Always laid out so pausing doesn't shift the screen.
                Text("PAUSED")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                    .opacity(tracker.isPaused ? 1 : 0)

                Divider().background(.white.opacity(0.2)).padding(.vertical, 16)

                // Main stats grid
                HStack(spacing: 0) {
                    statCell(
                        value: UnitSettings.shared.system.speedText(mph: tracker.currentSpeedMph, withUnit: false),
                        unit: UnitSettings.shared.system.speedUnit,
                        label: "Speed"
                    )
                    Divider().background(.white.opacity(0.2)).frame(height: 80)
                    statCell(
                        value: UnitSettings.shared.system.distanceText(km: tracker.distanceKm, withUnit: false),
                        unit: UnitSettings.shared.system.distanceUnit,
                        label: "Distance"
                    )
                }
                .padding(.horizontal, 8)

                Divider().background(.white.opacity(0.2)).padding(.vertical, 16)

                HStack(spacing: 0) {
                    statCell(
                        value: UnitSettings.shared.system.speedText(mph: tracker.maxSpeedMph, withUnit: false),
                        unit: UnitSettings.shared.system.speedUnit,
                        label: "Max Speed"
                    )
                    Divider().background(.white.opacity(0.2)).frame(height: 80)
                    statCell(
                        value: UnitSettings.shared.system.elevationText(meters: tracker.elevation.gainMeters, withUnit: false),
                        unit: UnitSettings.shared.system.elevationUnit,
                        label: "Climb"
                    )
                }
                .padding(.horizontal, 8)

                Spacer()

                HStack(spacing: 12) {
                    secondaryButton(title: "View Map", systemImage: "map.fill") { showMap = true }
                    secondaryButton(
                        title: tracker.isPaused ? "Resume" : "Pause",
                        systemImage: tracker.isPaused ? "play.fill" : "pause.fill"
                    ) {
                        if tracker.isPaused { tracker.resume() } else { tracker.pause() }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)

                // Stop button
                Button {
                    showStopConfirm = true
                } label: {
                    Text("Stop Session")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.red.opacity(0.9))
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .disabled(isSaving)
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }

            // The trail map, layered over the stats. Recording carries on underneath.
            if showMap {
                SessionMapView(tracker: tracker) { showMap = false }
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showMap)
        .confirmationDialog("End Session?", isPresented: $showStopConfirm, titleVisibility: .visible) {
            if hasRecordedMovement {
                Button("Save & End") { endSession(save: true) }
                // Not discarded yet — asks once more below, since this can't be undone.
                Button("Discard Session", role: .destructive) { confirmingDiscard = true }
            } else {
                Button("End Session", role: .destructive) { endSession(save: false) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if !hasRecordedMovement {
                Text("No movement was recorded, so this session won't be saved.")
            }
        }
        .alert("Discard this session?", isPresented: $confirmingDiscard) {
            Button("Discard Session", role: .destructive) { endSession(save: false) }
            Button("Keep Session", role: .cancel) {}
        } message: {
            Text("\(Session.clockString(tracker.elapsedSeconds)) and \(UnitSettings.shared.system.distanceText(km: tracker.distanceKm)) will be permanently lost. This can't be undone.")
        }
        .statusBarHidden()
        // Keep the screen on while recording so the stats stay glanceable.
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func secondaryButton(title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .padding()
                .background(.white.opacity(0.15))
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .disabled(isSaving)
    }

    private func statCell(value: String, unit: String, label: String) -> some View {
        VStack(spacing: 4) {
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: statSize, weight: .semibold, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .foregroundStyle(.white)
                Text(unit)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
            Text(label)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.5))
                .textCase(.uppercase)
        }
        .frame(maxWidth: .infinity)
        // VoiceOver reads each stat as one item, e.g. "44.7, mph, Speed".
        .accessibilityElement(children: .combine)
    }

    private func endSession(save: Bool) {
        isSaving = true
        Task {
            // Trail detection runs off the main thread; keep the screen up until it finishes.
            completedSession = await tracker.finish(save: save, in: modelContext)
            isPresented = false
        }
    }
}
