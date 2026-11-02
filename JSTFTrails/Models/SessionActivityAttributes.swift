import ActivityKit
import Foundation

/// What the lock-screen / Dynamic Island Live Activity shows while a session is recording.
/// This file is compiled into both the app and the Live Activity extension.
struct SessionActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var isPaused: Bool
        /// While running: the moment the clock would have read 0:00, so the system can count up
        /// on its own with `Text(timerStart, style: .timer)` and no per-second updates.
        var timerStart: Date
        /// The frozen time, shown while paused ("34:12").
        var elapsedText: String
        /// Already formatted in the user's units, e.g. "3.42 mi" and "6.8 mph".
        var distanceText: String
        var speedText: String
        /// Total climb so far, e.g. "120 ft".
        var climbText: String
    }

    var startDate: Date
}
