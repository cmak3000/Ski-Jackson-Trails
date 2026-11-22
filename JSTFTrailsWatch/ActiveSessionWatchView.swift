import SwiftUI
import WatchKit

struct ActiveSessionWatchView: View {
    let manager: WorkoutManager
    let outbox: SessionOutbox

    @State private var confirmingEnd = false
    @State private var confirmingDiscard = false
    @State private var confirmingStartWhilePhoneRecords = false
    /// True while the wrist is down and the display is dimmed (always-on).
    @Environment(\.isLuminanceReduced) private var dimmed
    /// While locked the Pause/End buttons are hidden, so a sleeve or a glove can't press them. It
    /// locks when the wrist goes down and after a few idle seconds; press and hold to unlock.
    @State private var locked = false
    @State private var lastTouch = Date()

    var body: some View {
        if manager.isActive || manager.phase == .ending {
            activeView
        } else {
            NavigationStack { idleView }
        }
    }

    // MARK: - Recording

    private var activeView: some View {
        ScrollView {
            VStack(spacing: 6) {
                // Speed — the dominant stat
                VStack(spacing: 0) {
                    Text(UnitSettings.shared.system.speedText(mph: manager.currentSpeedMph, withUnit: false))
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    Text(UnitSettings.shared.system.speedUnit).font(.caption2).foregroundStyle(.secondary)
                }

                // Heart rate — second most important while skiing, so it's nearly as large as speed.
                // Always shown (as "--" until the first reading) so the layout doesn't jump.
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(manager.heartRate > 0 ? .red : .gray)
                    Text(manager.heartRate > 0 ? "\(Int(manager.heartRate))" : "--")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundStyle(manager.heartRate > 0 ? .red : .gray)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text("bpm").font(.caption2).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Heart rate")
                .accessibilityValue(manager.heartRate > 0 ? "\(Int(manager.heartRate)) beats per minute" : "not available yet")

                HStack {
                    stat(UnitSettings.shared.system.distanceText(km: manager.distanceKm, withUnit: false),
                         UnitSettings.shared.system.distanceUnit)
                    stat(clock(manager.elapsedSeconds), "time")
                }

                if manager.locationDenied {
                    Label("Location is off", systemImage: "location.slash.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                }

                if manager.phase == .paused {
                    Text("PAUSED").font(.caption2.weight(.semibold)).foregroundStyle(.orange)
                }
                if manager.recoveredNotice {
                    Text("Recovered after a restart")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if locked || dimmed {
                    if !dimmed {
                        Label("Hold to unlock", systemImage: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.top, 6)
                    }
                } else {
                    Button {
                        touched()
                        if manager.phase == .paused { manager.resume() } else { manager.pause() }
                    } label: {
                        Label(manager.phase == .paused ? "Resume" : "Pause",
                              systemImage: manager.phase == .paused ? "play.fill" : "pause.fill")
                    }
                    .disabled(manager.phase == .ending)

                    Button(role: .destructive) {
                        touched()
                        confirmingEnd = true
                    } label: {
                        Text("End")
                    }
                    .disabled(manager.phase == .ending)

                    Button {
                        locked = true
                    } label: {
                        Label("Lock", systemImage: "lock.fill")
                    }
                }
            }
            .padding(.horizontal, 4)
            // Dim everything (and drop the red) while the wrist is down: fewer lit pixels, less power.
            .opacity(dimmed ? 0.65 : 1)
            .contentShape(Rectangle())
            // A long press anywhere on the locked screen unlocks it.
            .onLongPressGesture(minimumDuration: 0.8) {
                guard locked || dimmed else { return }
                locked = false
                touched()
                WKInterfaceDevice.current().play(.click)
            }
        }
        // Lock as soon as the wrist goes down, and after 15 idle seconds with it up.
        .onChange(of: dimmed) { _, isDim in
            if isDim { locked = true }
        }
        .task(id: lastTouch) {
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled, !confirmingEnd, !confirmingDiscard { locked = true }
        }
        .confirmationDialog("End session?", isPresented: $confirmingEnd, titleVisibility: .visible) {
            if manager.hasMovement {
                Button("Save & End") { Task { await manager.end(save: true) } }
                Button("Discard", role: .destructive) { confirmingDiscard = true }
            } else {
                Button("End", role: .destructive) { Task { await manager.end(save: false) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if !manager.hasMovement { Text("No movement was recorded, so nothing will be saved.") }
        }
        .alert("Discard this session?", isPresented: $confirmingDiscard) {
            Button("Discard", role: .destructive) { Task { await manager.end(save: false) } }
            Button("Keep", role: .cancel) {}
        } message: {
            Text("\(clock(manager.elapsedSeconds)) and \(UnitSettings.shared.system.distanceText(km: manager.distanceKm)) will be lost.")
        }
    }

    private func touched() { lastTouch = Date() }

    // MARK: - Idle

    private var idleView: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "figure.skiing.crosscountry")
                    .font(.title2)
                    .foregroundStyle(.green)
                Text("Ski Jackson Trails").font(.headline).multilineTextAlignment(.center)

                Button {
                    // Two recordings of the same ski are merged afterwards, but ask first.
                    if outbox.phoneRecordingSince != nil {
                        confirmingStartWhilePhoneRecords = true
                    } else {
                        Task { await manager.start() }
                    }
                } label: {
                    Label("Start", systemImage: "play.fill").font(.body.bold())
                }
                .tint(.green)
                .disabled(manager.phase == .starting || manager.recoverable != nil)
                .confirmationDialog("iPhone is recording", isPresented: $confirmingStartWhilePhoneRecords,
                                    titleVisibility: .visible) {
                    Button("Start on Watch Too") { Task { await manager.start() } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("The two are merged into one session afterwards.")
                }
                if outbox.phoneRecordingSince != nil {
                    Label("iPhone is recording", systemImage: "iphone")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }

                if let unfinished = manager.recoverable {
                    // The app stopped mid-session and the workout couldn't be resumed.
                    VStack(spacing: 6) {
                        Text("Unfinished session")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                        Text("\(UnitSettings.shared.system.distanceText(km: unfinished.distanceKm)) · \(clock(unfinished.accumulatedSeconds))")
                            .font(.caption2)
                        Button("Save") { Task { await manager.saveRecovered() } }
                            .tint(.green)
                        Button("Discard", role: .destructive) { manager.discardRecovered() }
                    }
                }
                if let result = manager.lastResult {
                    Text(result).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                if !manager.lastSkiedTrails.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(manager.lastSkiedTrails, id: \.self) { name in
                            Label(name, systemImage: "checkmark")
                                .font(.caption2)
                                .foregroundStyle(.green)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                NavigationLink {
                    WatchSeasonView(store: WatchSeasonStore.shared)
                } label: {
                    Label("Season", systemImage: "checklist")
                }

                // Switch between miles/mph/feet and km/km/h/meters.
                Button {
                    let units = UnitSettings.shared
                    units.system = units.system == .imperial ? .metric : .imperial
                } label: {
                    Label(UnitSettings.shared.system == .imperial ? "Units: miles" : "Units: km",
                          systemImage: "ruler")
                }

                if outbox.pendingCount > 0 {
                    Label("\(outbox.pendingCount) waiting for iPhone", systemImage: "iphone.and.arrow.forward")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                if let error = manager.errorMessage {
                    Text(error).font(.caption2).foregroundStyle(.red).multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: - Pieces

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: 17, weight: .semibold, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
            Text(label).font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func clock(_ seconds: Double) -> String {
        let h = Int(seconds) / 3600
        let m = (Int(seconds) % 3600) / 60
        let s = Int(seconds) % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
