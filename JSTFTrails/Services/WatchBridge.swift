import Foundation
import WatchConnectivity
import Observation
import HealthKit

/// Receives sessions recorded on the Apple Watch. The Watch records on its own and sends the
/// finished session here as a file; this just parks it in the importer's inbox and tells the app.
@Observable
final class WatchBridge: NSObject, WCSessionDelegate {
    static let shared = WatchBridge()

    /// When the Watch started a session that is still running, or nil (kept up to date by the Watch).
    private(set) var watchRecordingSince: Date?
    /// The latest numbers from the Watch's running session (nil if none, or it has gone quiet).
    private(set) var watchLive: PeerLive?
    /// Called on the main thread when the Watch asks this phone to pause, resume, end or discard.
    @ObservationIgnored var onCommand: ((PeerCommand) -> Void)?

    /// Called on the main thread after a new file has been parked in the inbox.
    var onSessionReceived: (() -> Void)?

    private override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    // MARK: - WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        // The Watch's latest state may already be waiting.
        let context = session.receivedApplicationContext
        DispatchQueue.main.async { self.apply(context) }
        // If the app was closed mid-session, the Watch still thinks this phone is recording: correct it.
        Task { @MainActor in
            if !SessionTracker.shared.isActive { self.publishPhoneRecording(since: nil) }
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let command = PeerMessage.command(in: message)
        let live = PeerMessage.live(in: message)
        DispatchQueue.main.async {
            if let live { self.watchLive = live }
            if let command { self.onCommand?(command) }
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        DispatchQueue.main.async { self.apply(applicationContext) }
    }

    private func apply(_ context: [String: Any]) {
        watchRecordingSince = PeerRecording.recordingSince(in: context, key: PeerRecording.watchKey)
        if watchRecordingSince == nil { watchLive = nil }
    }

    /// True when the latest Watch snapshot is recent enough to show.
    var watchLiveIsFresh: Bool {
        guard let watchLive else { return false }
        return Date().timeIntervalSince(watchLive.sent) < PeerMessage.liveStaleAfter
    }

    /// Asks the Watch to pause, resume, end or discard its session. Returns false (and does nothing)
    /// if the Watch isn't reachable right now: the controls then don't act, rather than act late.
    @discardableResult
    func send(_ command: PeerCommand) -> Bool {
        guard WCSession.isSupported(), WCSession.default.isReachable else { return false }
        WCSession.default.sendMessage(PeerMessage.message(for: command), replyHandler: nil, errorHandler: nil)
        return true
    }

    /// Launches the Watch app and starts a cross-country-skiing workout there, so heart rate and the
    /// Watch's own track are recorded too. The two recordings are merged into one afterwards.
    func startWatchWorkout() {
        guard HKHealthStore.isHealthDataAvailable(), WCSession.isSupported(),
              WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else { return }
        let store = HKHealthStore()
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .crossCountrySkiing
        configuration.locationType = .outdoor
        Task {
            // Starting a Watch workout needs permission to write workouts; asking again is a no-op.
            try? await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [])
            try? await store.startWatchApp(toHandle: configuration)
        }
    }

    /// Tells the Watch that the iPhone started (or stopped) recording a session.
    func publishPhoneRecording(since start: Date?) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        try? WCSession.default.updateApplicationContext(
            PeerRecording.context(key: PeerRecording.phoneKey, recordingSince: start))
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // The file is deleted when this returns, so copy it now.
        do {
            try WatchSessionImporter.stash(receivedFile: file.fileURL)
        } catch {
            print("Couldn't store the Watch session file: \(error)")
            return
        }
        DispatchQueue.main.async { self.onSessionReceived?() }
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
    #endif
}
