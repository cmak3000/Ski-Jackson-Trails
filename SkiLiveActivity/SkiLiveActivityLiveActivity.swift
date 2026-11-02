import ActivityKit
import AppIntents
import WidgetKit
import SwiftUI

/// The session on the lock screen and in the Dynamic Island: time, distance and speed.
struct SkiLiveActivityLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionActivityAttributes.self) { context in
            // Lock screen / banner
            HStack(spacing: 14) {
                stat(clock(context.state), context.state.isPaused ? "Paused" : "Time", large: true)
                stat(context.state.distanceText, "Distance")
                stat(context.state.speedText, "Speed")
                stat(context.state.climbText, "Climb")
            }
            // Generous side padding keeps the first label clear of the rounded corners.
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .activityBackgroundTint(.black.opacity(0.75))
            .activitySystemActionForegroundColor(.white)
            .foregroundStyle(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "figure.skiing.crosscountry").foregroundStyle(.green)
                }
                DynamicIslandExpandedRegion(.center) {
                    clock(context.state)
                        .font(.title2.weight(.bold).monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        stat(context.state.distanceText, "Distance")
                        Spacer()
                        stat(context.state.speedText, "Speed")
                        Spacer()
                        stat(context.state.climbText, "Climb")
                        Spacer()
                        pauseButton(context.state)
                    }
                    // The expanded island's corners are tightly rounded; keep text off them.
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
                }
            } compactLeading: {
                Image(systemName: context.state.isPaused ? "pause.fill" : "figure.skiing.crosscountry")
                    .foregroundStyle(context.state.isPaused ? .orange : .green)
            } compactTrailing: {
                clock(context.state)
                    .font(.caption.monospacedDigit())
                    .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: "figure.skiing.crosscountry").foregroundStyle(.green)
            }
            .keylineTint(.green)
        }
    }

    /// Counts up by itself while running (no updates needed); frozen while paused.
    private func clock(_ state: SessionActivityAttributes.ContentState) -> Text {
        state.isPaused ? Text(state.elapsedText) : Text(state.timerStart, style: .timer)
    }

    /// Pause / Resume without opening the app. The system runs the intent inside the app.
    private func pauseButton(_ state: SessionActivityAttributes.ContentState) -> some View {
        Button(intent: ToggleSessionPauseIntent()) {
            Image(systemName: state.isPaused ? "play.fill" : "pause.fill")
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(state.isPaused ? Color.green : Color.orange, in: Circle())
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(state.isPaused ? "Resume session" : "Pause session")
    }

    private func stat(_ value: String, _ label: String, large: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(large ? .title2.weight(.bold) : .headline).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func stat(_ value: Text, _ label: String, large: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            value.font(large ? .title2.weight(.bold) : .headline).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}
