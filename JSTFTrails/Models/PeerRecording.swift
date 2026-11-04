import Foundation

/// Lets the iPhone and the Watch tell each other when one of them is recording a session, so the
/// other can warn before a second recording is started. The state travels as a WatchConnectivity
/// application context: the sender's start time while recording, or 0 when not.
enum PeerRecording {
    static let phoneKey = "phoneRecordingSince"
    static let watchKey = "watchRecordingSince"

    /// A "recording" state older than this is ignored, in case the other device crashed without
    /// saying it had stopped.
    static let staleAfter: TimeInterval = 12 * 3600

    /// The dictionary to send for a device that started recording at `start` (nil: not recording).
    static func context(key: String, recordingSince start: Date?) -> [String: Any] {
        [key: start?.timeIntervalSince1970 ?? 0]
    }

    /// The start time carried by a received context for `key`, if that device is (still) recording.
    static func recordingSince(in context: [String: Any], key: String, now: Date = Date()) -> Date? {
        guard let seconds = context[key] as? Double, seconds > 0 else { return nil }
        let start = Date(timeIntervalSince1970: seconds)
        return now.timeIntervalSince(start) < staleAfter ? start : nil
    }
}
