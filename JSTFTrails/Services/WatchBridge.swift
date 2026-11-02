import Foundation
import WatchConnectivity

/// Receives sessions recorded on the Apple Watch. The Watch records on its own and sends the
/// finished session here as a file; this just parks it in the importer's inbox and tells the app.
final class WatchBridge: NSObject, WCSessionDelegate {
    static let shared = WatchBridge()

    /// Called on the main thread after a new file has been parked in the inbox.
    var onSessionReceived: (() -> Void)?

    private override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    // MARK: - WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}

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
