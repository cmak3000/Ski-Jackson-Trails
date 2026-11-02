import Foundation

/// Decides which trails a recorded GPS track skied.
///
/// Two steps. First, each trail *segment* (the map data splits trails into many pieces) counts
/// when enough of its length lies close to the track, regardless of how long the session was.
/// Second, a *named trail* is only credited when the segments covered add up to a meaningful
/// part of it — so brushing past 50 m of a 2.5 km trail doesn't count as skiing it.
///
/// Everything is projected to a local flat plane (meters) and the track is bucketed into a
/// spatial grid so each trail sample is checked against nearby points only.
struct TrailMatcher {
    /// How close (meters) the track must pass to a point on the trail.
    static let thresholdMeters = 20.0
    /// Spacing (meters) between points sampled along each trail.
    static let sampleSpacing = 10.0
    /// Fraction of a segment's samples that must be covered for the segment to count.
    static let minCoverage = 0.6
    /// A named trail needs this share of its total length covered...
    static let minTrailShare = 0.25
    /// ...or this many meters, whichever is smaller (so long trails don't need huge distances).
    static let minTrailMeters = 500.0
    /// Spacing (meters) used when filling gaps between consecutive track points.
    private static let trackSpacing = 5.0
    /// Larger gaps are treated as GPS dropouts and not interpolated.
    private static let maxInterpolatedGap = 100.0

    private struct Cell: Hashable {
        let x: Int
        let y: Int
    }

    static func detect(trails: [Trail], track: [TrackPoint]) -> [String] {
        guard track.count >= 2 else { return [] }

        // Equirectangular projection around the first fix — accurate enough at trail scale.
        let metersPerDegLat = 111_320.0
        let metersPerDegLon = metersPerDegLat * cos(track[0].latitude * .pi / 180)
        func project(lat: Double, lon: Double) -> (x: Double, y: Double) {
            (lon * metersPerDegLon, lat * metersPerDegLat)
        }

        // Densify the track so a trail sample is never far from a track point
        // just because the receiver reported sparse fixes.
        var points: [(x: Double, y: Double)] = []
        for point in track {
            let q = project(lat: point.latitude, lon: point.longitude)
            if let prev = points.last {
                let gap = hypot(q.x - prev.x, q.y - prev.y)
                if gap > trackSpacing && gap <= maxInterpolatedGap {
                    let steps = Int(ceil(gap / trackSpacing))
                    for i in 1..<steps {
                        let t = Double(i) / Double(steps)
                        points.append((prev.x + (q.x - prev.x) * t, prev.y + (q.y - prev.y) * t))
                    }
                }
            }
            points.append(q)
        }

        func cell(_ x: Double, _ y: Double) -> Cell {
            Cell(x: Int((x / thresholdMeters).rounded(.down)), y: Int((y / thresholdMeters).rounded(.down)))
        }

        var grid: [Cell: [(x: Double, y: Double)]] = [:]
        var minX = Double.greatestFiniteMagnitude, maxX = -Double.greatestFiniteMagnitude
        var minY = Double.greatestFiniteMagnitude, maxY = -Double.greatestFiniteMagnitude
        for p in points {
            grid[cell(p.x, p.y), default: []].append(p)
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }

        let limitSquared = thresholdMeters * thresholdMeters
        func isCovered(_ x: Double, _ y: Double) -> Bool {
            let c = cell(x, y)
            for dx in -1...1 {
                for dy in -1...1 {
                    guard let bucket = grid[Cell(x: c.x + dx, y: c.y + dy)] else { continue }
                    for p in bucket {
                        let ddx = p.x - x, ddy = p.y - y
                        if ddx * ddx + ddy * ddy <= limitSquared { return true }
                    }
                }
            }
            return false
        }

        var skied: [String] = []
        for trail in trails {
            let line = trail.coordinates
                .filter { $0.count >= 2 }
                .map { project(lat: $0[1], lon: $0[0]) }
            guard line.count >= 2 else { continue }

            // Skip trails whose bounding box can't touch the track's.
            let lineMinX = line.map(\.x).min()!, lineMaxX = line.map(\.x).max()!
            let lineMinY = line.map(\.y).min()!, lineMaxY = line.map(\.y).max()!
            guard lineMaxX >= minX - thresholdMeters, lineMinX <= maxX + thresholdMeters,
                  lineMaxY >= minY - thresholdMeters, lineMinY <= maxY + thresholdMeters
            else { continue }

            var total = 0
            var covered = 0
            for i in 0..<(line.count - 1) {
                let a = line[i], b = line[i + 1]
                let steps = max(1, Int(ceil(hypot(b.x - a.x, b.y - a.y) / sampleSpacing)))
                for s in 0..<steps {
                    let t = Double(s) / Double(steps)
                    total += 1
                    if isCovered(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t) { covered += 1 }
                }
            }
            // The final vertex isn't produced by the loop above.
            if let last = line.last {
                total += 1
                if isCovered(last.x, last.y) { covered += 1 }
            }

            if Double(covered) / Double(total) >= minCoverage {
                skied.append(trail.id)
            }
        }
        return creditedSegments(skied, in: trails).sorted()
    }

    /// Keeps only the segments of named trails that were covered substantially: the covered
    /// segments must add up to at least `minTrailShare` of the whole trail, or `minTrailMeters`,
    /// whichever is smaller.
    private static func creditedSegments(_ coveredIDs: [String], in trails: [Trail]) -> [String] {
        let covered = Set(coveredIDs)
        var totalMeters: [String: Double] = [:]
        var coveredMeters: [String: Double] = [:]
        for trail in trails {
            totalMeters[trail.name, default: 0] += trail.lengthKm * 1000
            if covered.contains(trail.id) {
                coveredMeters[trail.name, default: 0] += trail.lengthKm * 1000
            }
        }
        let keptNames = Set(coveredMeters.filter { name, meters in
            meters >= min(minTrailShare * (totalMeters[name] ?? 0), minTrailMeters)
        }.keys)
        return trails.filter { covered.contains($0.id) && keptNames.contains($0.name) }.map(\.id)
    }
}
