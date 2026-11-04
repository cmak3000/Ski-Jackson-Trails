import Foundation
import WatchConnectivity
import Observation

/// Receives sessions recorded on the Apple Watch. The Watch records on its own and sends the
/// finished session here as a file; this just parks it in the importer's inbox and tells the app.
@Observable
final class WatchBridge: NSObject, WCSessionDelegate {
    static let shared = WatchBridge()

    /// When the Watch started a session that is still running, or nil (kept up to date by the Watch).
    private(set) var watchRecordingSince: Date?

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
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        DispatchQueue.main.async { self.apply(applicationContext) }
    }

    private func apply(_ context: [String: Any]) {
        watchRecordingSince = PeerRecording.recordingSince(in: context, key: PeerRecording.watchKey)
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
