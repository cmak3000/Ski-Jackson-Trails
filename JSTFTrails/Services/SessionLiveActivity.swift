import ActivityKit
import Foundation

/// Starts, updates and ends the Live Activity for a recording session. Failures are ignored on
/// purpose: Live Activities are a nicety (the user may have turned them off), never required.
@MainActor
final class SessionLiveActivity {
    private var activity: Activity<SessionActivityAttributes>?
    private var lastUpdate = Date.distantPast

    /// Minimum seconds between updates (distance and speed); the clock ticks by itself.
    private static let updateInterval: TimeInterval = 5

    func start(_ state: SessionActivityAttributes.ContentState, startDate: Date) {
        end()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(
            attributes: SessionActivityAttributes(startDate: startDate),
            content: .init(state: state, staleDate: nil),
            pushType: nil
        )
        lastUpdate = Date()
    }

    /// Pass `force` for state changes (pause/resume); routine updates are rate-limited.
    func update(_ state: SessionActivityAttributes.ContentState, force: Bool = false) {
        guard let activity else { return }
        let now = Date()
        guard force || now.timeIntervalSince(lastUpdate) >= Self.updateInterval else { return }
        lastUpdate = now
        Task { await activity.update(.init(state: state, staleDate: nil)) }
    }

    /// Ends Live Activities left on the Lock Screen by a session whose app was closed (swiped away or
    /// crashed). Call at launch, when no session is running: a recording is never resumed after the
    /// app restarts (it is recovered as a saved session instead), so any activity still showing is stale.
    static func endLeftovers() {
        for activity in Activity<SessionActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func end() {
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}
