#if DEBUG
import Foundation
import SwiftData

/// App Store screenshots from the simulator (debug builds only; none of this is in a release build).
///
/// Launch with `-screenshots` and optionally `-screen map|season|you|summary|recording`. The app then runs
/// on a throwaway database (in the temporary folder) filled with demo sessions skied along real JSTF trails, so the real data is
/// never touched, and opens the chosen screen. Settings such as goals can be passed as launch arguments
/// too (they land in UserDefaults' temporary argument domain), e.g. `-seasonGoals-2026 '{"trails":30}'`.
enum ScreenshotMode {
    static var isActive: Bool { CommandLine.arguments.contains("-screenshots") }

    /// The screen to open: map (default), season, you, summary or recording.
    static var screen: String {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "-screen"), index + 1 < args.count else { return "map" }
        return args[index + 1]
    }

    @MainActor
    static func makeContainer() -> ModelContainer {
        // A throwaway store in the temporary folder (not in memory: the routes are large enough to be
        // kept as external files, which an in-memory store can't hold). Recreated on every launch.
        let folder = URL.temporaryDirectory.appending(path: "screenshot-store", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let container = try! ModelContainer(
            for: Session.self, TrailMark.self,
            configurations: ModelConfiguration(url: folder.appending(path: "demo.store"), cloudKitDatabase: .none))
        for session in DemoData.sessions() { container.mainContext.insert(session) }
        // Demo goals (the simulator's own settings; debug builds only).
        DemoData.goals.save(for: .current)
        try? container.mainContext.save()
        return container
    }
}

/// Believable sessions for screenshots: each one skis connected JSTF trails (segment to adjoining segment,
/// like a real loop), with a fix every 10 m at an easy pace and a heart rate.
enum DemoData {
    /// (days ago, name, target distance in km, trail to start on). Starting on the low-numbered trails
    /// puts checked rows at the top of the Season list.
    private static let plan: [(Int, String?, Double, String)] = [
        (1, "Ellis River classic", 10.5, "17a. South Ellis River Trail"),
        (3, nil, 7.0, "1. Bald Land Trail"),
        (6, "Sunny morning loop", 12.0, "2. Black Mountain Cabin"),
        (9, nil, 6.0, "8. John"),
        (13, "First tracks of the season", 9.0, "10. Eagle Mountain Fields"),
        (16, nil, 5.0, "1a. Bald Land Spur"),
    ]

    /// Season goals shown on the You tab in screenshots.
    static let goals = SeasonGoals(trails: 30, distanceKm: 160, climbMeters: 1500, sessions: 20)

    static func sessions() -> [Session] {
        let segments = TrailDataService.shared.trails.filter { $0.coordinates.count >= 2 }
        guard !segments.isEmpty else { return [] }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())

        return plan.enumerated().map { index, entry in
            let (daysAgo, name, targetKm, firstTrail) = entry
            let firstSegment = segments.firstIndex { $0.name == firstTrail } ?? index * 40
            let start = calendar.date(byAdding: .day, value: -daysAgo, to: today)!.addingTimeInterval(9.5 * 3600)
            let (route, ids) = walk(from: firstSegment % segments.count, in: segments, targetMeters: targetKm * 1000)

            var points: [TrackPoint] = []
            var time = start
            var distance = 0.0
            for (step, coordinate) in route.enumerated() {
                if step > 0 {
                    let meters = Self.meters(route[step - 1], coordinate)
                    distance += meters
                    time.addTimeInterval(meters / (2.8 + 0.6 * sin(Double(step) / 40)))   // 6–8 mph
                }
                points.append(TrackPoint(
                    latitude: coordinate[1], longitude: coordinate[0],
                    altitude: coordinate.count > 2 ? coordinate[2] : 300,
                    speed: 2.8 + 0.6 * sin(Double(step) / 40),
                    timestamp: time,
                    heartRate: 140 + 12 * sin(Double(step) / 60 + Double(index))))
            }
            return Session(
                date: start, durationSeconds: max(60, time.timeIntervalSince(start)), distanceKm: distance / 1000,
                maxSpeedMph: 11.8 + Double(index % 3), trailIDs: ids, trackPoints: points,
                name: name, avgHeartRate: 141 + Double(index), maxHeartRate: 162 + Double(index))
        }
    }

    /// Follows the trail network from one segment to a connecting one (ends within 40 m), preferring
    /// segments not yet skied, until about `targetMeters`. Returns the path, densified to a point every 10 m,
    /// and the segments used.
    private static func walk(from first: Int, in segments: [Trail], targetMeters: Double) -> ([[Double]], [String]) {
        var used: [String] = []
        var path: [[Double]] = []
        var current = segments[first].coordinates.filter { $0.count >= 2 }
        var total = 0.0
        while true {
            used.append(segments.first { $0.coordinates.first == current.first || $0.coordinates.last == current.first }?.id ?? "")
            for coordinate in current {
                if let last = path.last {
                    let gap = meters(last, coordinate)
                    let steps = Int(gap / 10)
                    if steps > 1 {
                        for k in 1..<steps {
                            let f = Double(k) / Double(steps)
                            path.append(zip(last, coordinate).map { $0 + ($1 - $0) * f })
                        }
                    }
                    total += gap
                }
                path.append(coordinate)
            }
            guard total < targetMeters, let end = current.last else { break }
            // The next segment: one that starts or ends where this one ends, not used yet if possible.
            let options = segments.compactMap { segment -> (Trail, [[Double]])? in
                let coords = segment.coordinates.filter { $0.count >= 2 }
                guard let a = coords.first, let b = coords.last else { return nil }
                if meters(a, end) < 40 { return (segment, coords) }
                if meters(b, end) < 40 { return (segment, coords.reversed()) }
                return nil
            }
            let fresh = options.filter { !used.contains($0.0.id) }
            guard let next = fresh.first ?? options.first(where: { $0.1 != current.reversed() }) else { break }
            current = next.1
            if used.count > 40 { break }
        }
        return (path, Array(Set(used.filter { !$0.isEmpty })))
    }

    private static func meters(_ a: [Double], _ b: [Double]) -> Double {
        let lat = (a[1] + b[1]) / 2 * .pi / 180
        let dx = (b[0] - a[0]) * 111_320 * cos(lat), dy = (b[1] - a[1]) * 110_540
        return (dx * dx + dy * dy).squareRoot()
    }
}
#endif
