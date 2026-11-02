import Foundation

/// Total climb and descent from a series of altitudes.
///
/// GPS altitude is noisy (several meters of jitter even when standing still), so adding up every
/// small rise would invent climbing. Instead a change only counts once it has moved at least
/// `threshold` meters away from the last counted level.
///
/// Where the bundled terrain grid covers the track (all the JSTF trails), the ground's real height
/// from the grid is used instead of GPS altitude, which is far steadier; then a smaller threshold
/// is enough.
struct ElevationGain: Equatable {
    /// Meters of change needed before a climb or descent is counted: GPS altitude (noisy)…
    static let gpsThreshold = 5.0
    /// …and terrain-grid altitude (steady; only GPS position error moves it).
    static let terrainThreshold = 3.0

    /// The threshold to use when the terrain grid is (or is not) available.
    static func threshold(usingTerrain: Bool) -> Double { usingTerrain ? terrainThreshold : gpsThreshold }

    let threshold: Double

    init(threshold: Double = ElevationGain.gpsThreshold) {
        self.threshold = threshold
    }

    private(set) var gainMeters = 0.0
    private(set) var lossMeters = 0.0
    private var reference: Double?

    mutating func add(altitude: Double) {
        guard let level = reference else {
            reference = altitude
            return
        }
        if altitude - level >= threshold {
            gainMeters += altitude - level
            reference = altitude
        } else if level - altitude >= threshold {
            lossMeters += level - altitude
            reference = altitude
        }
    }

    /// The height to use for a fix: the terrain grid's, falling back to the GPS altitude (when it is
    /// valid; a fix with no valid altitude is stored as exactly 0).
    static func altitude(latitude: Double, longitude: Double, gps: Double?,
                         terrain: TerrainElevation?) -> Double? {
        if let ground = terrain?.elevation(latitude: latitude, longitude: longitude) { return ground }
        guard let gps, gps != 0 else { return nil }
        return gps
    }

    /// The climb and descent of a whole track.
    static func compute(from points: [TrackPoint],
                        terrain: TerrainElevation? = .bundled) -> ElevationGain {
        var result = ElevationGain(threshold: threshold(usingTerrain: terrain != nil))
        for point in points {
            if let altitude = altitude(latitude: point.latitude, longitude: point.longitude,
                                       gps: point.altitude, terrain: terrain) {
                result.add(altitude: altitude)
            }
        }
        return result
    }
}
