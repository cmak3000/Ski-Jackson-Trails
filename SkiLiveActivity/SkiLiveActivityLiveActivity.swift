import ActivityKit
import WidgetKit
import SwiftUI

/// The session on the lock screen and in the Dynamic Island: time, distance and speed.
struct SkiLiveActivityLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionActivityAttributes.self) { context in
            // Lock screen / banner
            HStack(spacing: 16) {
                Image(systemName: "figure.skiing.crosscountry")
                    .font(.title)
                    .foregroundStyle(.green)
                stat(clock(context.state), "Time", large: true)
                stat(context.state.distanceText, "Distance")
                stat(context.state.speedText, "Speed")
            }
            .padding()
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
                        if context.state.isPaused {
                            Spacer()
                            Label("Paused", systemImage: "pause.fill").foregroundStyle(.orange)
                        }
                    }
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
