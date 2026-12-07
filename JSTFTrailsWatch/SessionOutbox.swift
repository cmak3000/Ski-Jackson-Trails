import Foundation
import WatchConnectivity
import Observation

/// Holds finished sessions until the iPhone has confirmed it received them.
///
/// A session is written to disk first, then queued for transfer. WatchConnectivity delivers
/// queued files in the background, even when the phone is out of range at the time. The file is
/// only deleted once the transfer reports success; after a failure, a relaunch, or the phone
/// becoming reachable, anything still on disk is sent again (the phone ignores duplicates).
@MainActor
@Observable
final class SessionOutbox: NSObject, WCSessionDelegate {
    static let shared = SessionOutbox()

    /// Sessions saved on the Watch that the iPhone hasn't confirmed yet.
    private(set) var pendingCount = 0
    /// When the iPhone started a session that is still running, or nil (kept up to date by the phone).
    private(set) var phoneRecordingSince: Date?
    /// Called when the iPhone asks this Watch to pause, resume, end or discard its session.
    @ObservationIgnored var onCommand: ((PeerCommand) -> Void)?

    @ObservationIgnored private let folder = URL.documentsDirectory
        .appending(path: "Outbox", directoryHint: .isDirectory)

    private override init() {
        super.init()
        pendingCount = pendingFiles().count
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Saves the session to disk and queues it for the phone.
    func enqueue(_ payload: WatchSessionPayload) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "\(payload.id.uuidString).json")
        try JSONEncoder().encode(payload).write(to: url, options: .atomic)
        pendingCount = pendingFiles().count
        sendPending()
    }

    /// Queues every saved session that isn't already being transferred.
    func sendPending() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        let inFlight = Set(WCSession.default.outstandingFileTransfers.map { $0.file.fileURL.lastPathComponent })
        for url in pendingFiles() where !inFlight.contains(url.lastPathComponent) {
            WCSession.default.transferFile(url, metadata: ["kind": "session"])
        }
    }

    private func pendingFiles() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
    }

    private func removeFile(named name: String) {
        try? FileManager.default.removeItem(at: folder.appending(path: name))
        pendingCount = pendingFiles().count
    }

    // MARK: - WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            self.sendPending()
            // A state set before the link was up (e.g. while recovering a workout at launch) was
            // dropped; send the latest one now.
            if let published = self.recordingState { self.publishWatchRecording(since: published) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let since = PeerRecording.recordingSince(in: applicationContext, key: PeerRecording.phoneKey)
        Task { @MainActor in self.phoneRecordingSince = since }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let command = PeerMessage.command(in: message) else { return }
        Task { @MainActor in self.onCommand?(command) }
    }

    /// Asks the iPhone to pause, resume, end or discard its session. Does nothing if the phone isn't
    /// reachable right now.
    func send(_ command: PeerCommand) {
        guard WCSession.isSupported(), WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(PeerMessage.message(for: command), replyHandler: nil, errorHandler: nil)
    }

    /// Shares the running session's numbers with the iPhone so it can show them.
    func sendLive(_ live: PeerLive) {
        guard WCSession.isSupported(), WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(PeerMessage.message(for: live), replyHandler: nil, errorHandler: nil)
    }

    /// The latest recording state handed to `publishWatchRecording` (outer nil: none yet).
    @ObservationIgnored private var recordingState: Date??

    /// Tells the iPhone that the Watch started (or stopped) recording a session.
    func publishWatchRecording(since start: Date?) {
        recordingState = .some(start)
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        try? WCSession.default.updateApplicationContext(
            PeerRecording.context(key: PeerRecording.watchKey, recordingSince: start))
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.sendPending() }
    }

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        // On failure the file stays on disk and is sent again later.
        guard error == nil else { return }
        let name = fileTransfer.file.fileURL.lastPathComponent
        Task { @MainActor in self.removeFile(named: name) }
    }
}
