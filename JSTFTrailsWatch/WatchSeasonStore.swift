import Foundation
import Observation

/// The Watch's own season checklist, for a Watch used without an iPhone (kids' watches).
/// Each finished session is matched against the trail map right on the Watch and logged here.
/// The log lives in Application Support and is written atomically, so a crash can't corrupt it.
@MainActor
@Observable
final class WatchSeasonStore {
    static let shared = WatchSeasonStore()

    private(set) var log: SeasonLog

    @ObservationIgnored private let fileURL: URL

    init(fileURL: URL = WatchSeasonStore.defaultURL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode(SeasonLog.self, from: data) {
            log = saved
        } else {
            log = SeasonLog()
        }
    }

    nonisolated static var defaultURL: URL {
        let dir = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "SeasonLog.json")
    }

    #if DEBUG
    /// Screenshot mode: a season with a few sessions, kept in a throwaway file.
    static func demo() -> WatchSeasonStore {
        let url = URL.temporaryDirectory.appending(path: "demo-season.json")
        try? FileManager.default.removeItem(at: url)
        let store = WatchSeasonStore(fileURL: url)
        let sessions = [
            ["1. Bald Land Trail", "1a. Bald Land Spur", "8. John"],
            ["2. Black Mountain Cabin", "10. Eagle Mountain Fields"],
            ["8. John", "10. Eagle Mountain Fields", "17a. South Ellis River Trail", "17b. North Ellis River Trail"],
            ["15. East Pasture Trail", "13. Wifferdill"],
        ]
        for (index, names) in sessions.enumerated() {
            store.record(SkiRecord(id: UUID(), date: Date().addingTimeInterval(-Double(index + 1) * 86_400 * 3),
                                   distanceKm: 8, trailNames: names))
        }
        return store
    }
    #endif

    /// Times each trail was skied this season.
    var currentCounts: [String: Int] { log.counts(in: .current) }

    /// Logs a session's credited trails. Returns false if that session was already logged.
    @discardableResult
    func record(_ record: SkiRecord) -> Bool {
        guard log.add(record) else { return false }
        if let data = try? JSONEncoder().encode(log) {
            try? data.write(to: fileURL, options: .atomic)
        }
        return true
    }
}
