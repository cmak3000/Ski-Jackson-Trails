import Foundation

/// A control sent from one device to the other while both are recording the same ski.
enum PeerCommand: String {
    case pause, resume
    /// End and save.
    case end
    /// End and throw the recording away.
    case discard
}

/// A snapshot of a running session, sent from the Watch so the iPhone can show it.
struct PeerLive: Equatable {
    var isPaused: Bool
    var elapsedSeconds: Double
    var distanceKm: Double
    /// When the snapshot was taken, to carry the clock forward between updates.
    var sent: Date

    /// Elapsed time as of `now`: a running session keeps counting since the snapshot.
    func elapsed(at now: Date) -> Double {
        isPaused ? elapsedSeconds : elapsedSeconds + max(0, now.timeIntervalSince(sent))
    }
}

/// How commands and live snapshots are packed into WatchConnectivity messages (which may only hold
/// simple property-list values).
enum PeerMessage {
    private static let commandKey = "command"
    private static let liveKey = "live"

    /// Snapshots older than this are treated as "the other device went quiet".
    static let liveStaleAfter: TimeInterval = 30

    static func message(for command: PeerCommand) -> [String: Any] {
        [commandKey: command.rawValue]
    }

    static func command(in message: [String: Any]) -> PeerCommand? {
        (message[commandKey] as? String).flatMap(PeerCommand.init)
    }

    static func message(for live: PeerLive) -> [String: Any] {
        [liveKey: [
            "paused": live.isPaused,
            "elapsed": live.elapsedSeconds,
            "distanceKm": live.distanceKm,
            "sent": live.sent.timeIntervalSince1970,
        ] as [String: Any]]
    }

    static func live(in message: [String: Any]) -> PeerLive? {
        guard let dict = message[liveKey] as? [String: Any],
              let paused = dict["paused"] as? Bool,
              let elapsed = dict["elapsed"] as? Double,
              let distance = dict["distanceKm"] as? Double,
              let sent = dict["sent"] as? Double else { return nil }
        return PeerLive(isPaused: paused, elapsedSeconds: elapsed, distanceKm: distance,
                        sent: Date(timeIntervalSince1970: sent))
    }
}
