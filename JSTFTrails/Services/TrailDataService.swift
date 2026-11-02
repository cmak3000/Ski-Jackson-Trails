import Foundation
import CoreLocation

final class TrailDataService {
    static let shared = TrailDataService()
    private(set) var trails: [Trail] = []

    private init() {
        trails = loadTrails()
    }

    private func loadTrails() -> [Trail] {
        guard let url = Bundle.main.url(forResource: "jstf_trails", withExtension: "geojson"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let features = json["features"] as? [[String: Any]]
        else { return [] }

        return features.compactMap { feature -> Trail? in
            guard
                let props = feature["properties"] as? [String: Any],
                let id = props["id"] as? String,
                let name = props["name"] as? String,
                let diffStr = props["difficulty"] as? String,
                let difficulty = Difficulty(rawValue: diffStr),
                let lengthKm = props["lengthKm"] as? Double,
                let geo = feature["geometry"] as? [String: Any],
                let coords = geo["coordinates"] as? [[Double]]
            else { return nil }

            return Trail(
                id: id,
                name: name,
                difficulty: difficulty,
                lengthKm: lengthKm,
                grooming: props["grooming"] as? String ?? "",
                lit: props["lit"] as? Bool ?? false,
                coordinates: coords
            )
        }
    }

    /// Named trails, consolidated from segments and sorted by JSTF trail number.
    /// Built once on first use; the trail data never changes at runtime.
    private(set) lazy var namedTrails: [NamedTrail] = {
        Dictionary(grouping: trails, by: \.name)
            .map { name, segments in
                NamedTrail(
                    id: name,
                    name: name,
                    difficulty: segments.map(\.difficulty).max { $0.rank < $1.rank } ?? .easy,
                    lengthMi: segments.reduce(0) { $0 + $1.lengthMi },
                    segmentIDs: Set(segments.map(\.id))
                )
            }
            // Trails sharing a number key (e.g. all the unnumbered ones) fall back to name order,
            // so the list is stable from run to run.
            .sorted { lhs, rhs in
                let (a, b) = (lhs.sortKey, rhs.sortKey)
                return a == b ? lhs.name < rhs.name : a < b
            }
    }()

    /// Segment IDs per trail name, for matching recorded sessions to named trails.
    private(set) lazy var segmentIDsByName: [String: Set<String>] = {
        Dictionary(uniqueKeysWithValues: namedTrails.map { ($0.name, $0.segmentIDs) })
    }()

    /// The named trails touched by a set of segment IDs (e.g. a session's `trailIDs`),
    /// in JSTF trail-number order.
    func namedTrails(forSegmentIDs ids: [String]) -> [NamedTrail] {
        let touched = Set(ids)
        return namedTrails.filter { !$0.segmentIDs.isDisjoint(with: touched) }
    }

    private(set) lazy var trailsByID: [String: Trail] = {
        Dictionary(trails.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }()

    /// The named trails touched by `ids`, each reduced to the segments actually skied
    /// (their combined length and hardest difficulty), in JSTF trail-number order.
    func skiedTrails(forSegmentIDs ids: [String]) -> [SkiedTrail] {
        let touched = Set(ids)
        return namedTrails.compactMap { named in
            let skiedSegments = named.segmentIDs.intersection(touched).compactMap { trailsByID[$0] }
            guard !skiedSegments.isEmpty else { return nil }
            return SkiedTrail(
                id: named.id,
                name: named.name,
                difficulty: skiedSegments.map(\.difficulty).max { $0.rank < $1.rank } ?? named.difficulty,
                skiedMi: skiedSegments.reduce(0) { $0 + $1.lengthMi },
                totalMi: named.lengthMi
            )
        }
    }

    func trail(byID id: String) -> Trail? {
        trails.first { $0.id == id }
    }

    /// IDs of trails the track skied (see `TrailMatcher`). Runs off the main thread.
    func detectSkiedTrails(from track: [TrackPoint]) async -> [String] {
        let trails = self.trails
        return await Task.detached(priority: .userInitiated) {
            TrailMatcher.detect(trails: trails, track: track)
        }.value
    }

    // MARK: - Combined trail details

    private var detailsCache: [String: TrailDetails] = [:]

    /// Aggregates every segment sharing `name` into a single `TrailDetails`:
    /// summed length, hardest difficulty, and one continuous elevation profile.
    func combinedDetails(forName name: String) -> TrailDetails {
        if let cached = detailsCache[name] { return cached }

        let segments = trails.filter { $0.name == name }
        let difficulty = segments.map(\.difficulty).max { $0.rank < $1.rank } ?? .easy
        let lengthKm = segments.reduce(0) { $0 + $1.lengthKm }
        let grooming = segments.compactMap { $0.grooming.isEmpty ? nil : $0.grooming }.first ?? ""

        let ordered = chainedSegments(segments.map(\.coordinates))

        // Walk the chained path once: cumulative distance for the x-axis (includes
        // short connectors between segments) and elevation gain/loss computed
        // per-segment so segment joins don't register as fake climbs.
        var samples: [ElevationSample] = []
        var cumulative = 0.0
        var gainM = 0.0
        var lossM = 0.0
        var previous: CLLocation?

        for segment in ordered {
            let eles = segment.compactMap { $0.count >= 3 ? $0[2] : nil }
            if eles.count >= 2 {
                for i in 1..<eles.count {
                    let d = eles[i] - eles[i - 1]
                    if d > 0 { gainM += d } else { lossM += d }
                }
            }
            for c in segment where c.count >= 3 {
                let loc = CLLocation(latitude: c[1], longitude: c[0])
                if let previous { cumulative += loc.distance(from: previous) }
                samples.append(ElevationSample(distanceMeters: cumulative, elevationMeters: c[2]))
                previous = loc
            }
        }

        let startCoord = ordered.first?.first.map { CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) }
            ?? CLLocationCoordinate2D()
        let endCoord = ordered.last?.last.map { CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) }
            ?? CLLocationCoordinate2D()

        let details = TrailDetails(
            id: name,
            name: name,
            difficulty: difficulty,
            lengthKm: lengthKm,
            grooming: grooming,
            lit: segments.contains { $0.lit },
            elevationGainFt: gainM * 3.28084,
            elevationLossFt: lossM * 3.28084,
            elevationProfile: samples,
            segmentCount: segments.count,
            startCoordinate: startCoord,
            endCoordinate: endCoord
        )
        detailsCache[name] = details
        return details
    }

    /// Greedily orders segments into a single path by repeatedly attaching the
    /// segment whose endpoint is nearest the growing chain's head or tail
    /// (reversing as needed). Handles trails OSM split at intersections.
    private func chainedSegments(_ segments: [[[Double]]]) -> [[[Double]]] {
        let valid = segments.filter { $0.count >= 2 }
        guard valid.count > 1 else { return valid }

        var remaining = valid.sorted { $0.count > $1.count }
        var chain: [[[Double]]] = [remaining.removeFirst()]

        func location(_ coord: [Double]) -> CLLocation {
            CLLocation(latitude: coord[1], longitude: coord[0])
        }

        while !remaining.isEmpty {
            let head = location(chain.first!.first!)
            let tail = location(chain.last!.last!)

            var bestIdx = 0
            var bestDist = Double.greatestFiniteMagnitude
            var attachToTail = true
            var reverse = false

            for (i, seg) in remaining.enumerated() {
                let start = location(seg.first!)
                let end = location(seg.last!)
                // (distance, attach at tail?, reverse segment?)
                let options: [(Double, Bool, Bool)] = [
                    (tail.distance(from: start), true, false),
                    (tail.distance(from: end), true, true),
                    (head.distance(from: end), false, false),
                    (head.distance(from: start), false, true),
                ]
                for (d, atTail, rev) in options where d < bestDist {
                    bestDist = d; bestIdx = i; attachToTail = atTail; reverse = rev
                }
            }

            var seg = remaining.remove(at: bestIdx)
            if reverse { seg.reverse() }
            if attachToTail { chain.append(seg) } else { chain.insert(seg, at: 0) }
        }
        return chain
    }
}
