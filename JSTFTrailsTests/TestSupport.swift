import Foundation
import CoreLocation
import SwiftData
import Testing
@testable import JSTFTrails

/// Shared helpers: synthetic trails and tracks with known geometry, so tests don't depend
/// on the real trail data (or on the weather).
enum TestSupport {
    static let baseLat = 44.2
    static let baseLon = -71.15
    private static let metersPerDegreeLat = 111_320.0

    static func degreesLat(_ meters: Double) -> Double { meters / metersPerDegreeLat }

    static func degreesLon(_ meters: Double, atLat lat: Double = baseLat) -> Double {
        meters / (metersPerDegreeLat * cos(lat * .pi / 180))
    }

    /// An east-west trail starting at `baseLon`, with a vertex every `spacing` meters.
    static func makeTrail(
        id: String,
        name: String = "Test Trail",
        lat: Double = baseLat,
        lengthMeters: Double = 1000,
        spacing: Double = 50,
        difficulty: Difficulty = .easy
    ) -> Trail {
        let steps = Int((lengthMeters / spacing).rounded())
        let coordinates = (0...steps).map { i in
            [baseLon + degreesLon(Double(i) * spacing, atLat: lat), lat, 500.0]
        }
        return Trail(
            id: id, name: name, difficulty: difficulty,
            lengthKm: lengthMeters / 1000, grooming: "", lit: false, coordinates: coordinates
        )
    }

    /// GPS fixes moving east along latitude `lat` from `fromMeter` to `toMeter` (measured from
    /// the trail start), one every `spacing` meters, `northOffset` meters off the trail line.
    static func eastwardTrack(
        lat: Double = baseLat,
        fromMeter: Double = 0,
        toMeter: Double,
        spacing: Double = 10,
        northOffset: Double = 0,
        startingAt start: Date = Date(timeIntervalSince1970: 1_700_000_000),
        secondsPerFix: TimeInterval = 5
    ) -> [TrackPoint] {
        var points: [TrackPoint] = []
        var meter = fromMeter
        var time = start
        while meter <= toMeter + 0.001 {
            points.append(trackPoint(
                latitude: lat + degreesLat(northOffset),
                longitude: baseLon + degreesLon(meter, atLat: lat),
                at: time
            ))
            meter += spacing
            time.addTimeInterval(secondsPerFix)
        }
        return points
    }

    static func trackPoint(
        latitude: Double, longitude: Double, altitude: Double = 500,
        speed: Double = 3, at date: Date
    ) -> TrackPoint {
        TrackPoint(location: CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            altitude: altitude, horizontalAccuracy: 5, verticalAccuracy: 5,
            course: 0, speed: speed, timestamp: date
        ))
    }

    /// A real single-segment trail from the bundled data, and GPS fixes that follow it.
    static func realTrailAndTrack(
        startingAt start: Date = Date(timeIntervalSince1970: 1_700_000_000)
    ) throws -> (trail: Trail, track: [TrackPoint]) {
        let named = try #require(TrailDataService.shared.namedTrails.first {
            $0.segmentIDs.count == 1 && $0.lengthMi > 0.2
        })
        let trail = try #require(TrailDataService.shared.trailsByID[named.segmentIDs.first!])
        let track = trail.coordinates.enumerated().map { index, c in
            trackPoint(latitude: c[1], longitude: c[0], at: start.addingTimeInterval(Double(index) * 5))
        }
        return (trail, track)
    }

    /// A calendar date in the current time zone (the same calendar `Season` uses).
    static func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// An in-memory database. Callers must keep the container alive for as long as they use
    /// its context — SwiftData crashes if a context outlives its container.
    @MainActor
    static func makeInMemoryContainer() throws -> ModelContainer {
        try ModelContainer(
            for: Session.self, TrailMark.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }
}
