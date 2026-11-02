import SwiftUI

@main
struct JSTFTrailsWatchApp: App {
    @State private var manager = WorkoutManager()

    var body: some Scene {
        WindowGroup {
            ActiveSessionWatchView(manager: manager, outbox: SessionOutbox.shared)
                // Starts the phone link, and re-sends any session the iPhone hasn't confirmed yet.
                .task { SessionOutbox.shared.activate() }
        }
    }
}
