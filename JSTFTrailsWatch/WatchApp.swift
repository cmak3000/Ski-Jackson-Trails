import SwiftUI
import WatchKit
import HealthKit

/// Receives the iPhone's request to start a workout (it launches this app in the background).
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    /// Runs on every launch, including when the system relaunches the app in the background to carry
    /// on a workout (no screen is shown then), so the link to the iPhone must be set up here.
    func applicationDidFinishLaunching() {
        Task { @MainActor in
            let manager = WorkoutManager.shared
            SessionOutbox.shared.onCommand = { command in
                // The iPhone's controls act here without echoing the request back.
                switch command {
                case .pause: manager.pause(notifyPeer: false)
                case .resume: manager.resume(notifyPeer: false)
                case .end: Task { await manager.end(save: true, notifyPeer: false) }
                case .discard: Task { await manager.end(save: false, notifyPeer: false) }
                }
            }
            // Starts the phone link, and re-sends any session the iPhone hasn't confirmed yet.
            SessionOutbox.shared.activate()
            // Also on a normal launch: the system doesn't always call the recovery hook.
            await manager.recoverIfNeeded()
        }
    }

    /// The app was relaunched after it stopped unexpectedly during a workout: pick the session back up.
    func handleActiveWorkoutRecovery() {
        Task { @MainActor in await WorkoutManager.shared.recoverIfNeeded() }
    }

    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in
            // Already recording here? Then there is nothing to start.
            if WorkoutManager.shared.phase == .idle { await WorkoutManager.shared.start() }
        }
    }
}

@main
struct JSTFTrailsWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchAppDelegate
    private let manager = WorkoutManager.shared

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let screen = Self.screenshotScreen {
                screenshotRoot(screen)
            } else {
                mainView
            }
            #else
            mainView
            #endif
        }
    }

    #if DEBUG
    /// App Store screenshots: launch with `-screenshots -screen recording|season`.
    private static var screenshotScreen: String? {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-screenshots") else { return nil }
        return UserDefaults.standard.string(forKey: "screen") ?? "recording"
    }

    @ViewBuilder
    private func screenshotRoot(_ screen: String) -> some View {
        if screen == "season" {
            NavigationStack { WatchSeasonView(store: WatchSeasonStore.demo()) }
        } else {
            ActiveSessionWatchView(manager: manager, outbox: SessionOutbox.shared)
                .onAppear { manager.loadDemoRecording() }
        }
    }
    #endif

    // The phone link and crash recovery are set up in `WatchAppDelegate.applicationDidFinishLaunching`.
    private var mainView: some View {
        ActiveSessionWatchView(manager: manager, outbox: SessionOutbox.shared)
    }
}
