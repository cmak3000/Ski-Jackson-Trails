import Foundation
import CoreLocation

struct TrackPoint: Codable {
    let latitude: Double
    let longitude: Double
    let altitude: Double
    let speed: Double       // m/s, negative means invalid
    let timestamp: Date
    /// Heart rate in beats per minute when this fix was taken (from the Watch; nil otherwise, and
    /// absent in sessions saved before it was recorded).
    var heartRate: Double? = nil

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var speedMph: Double { max(0, speed) * 2.23694 }

    /// Splits a track into continuous stretches. A new stretch starts where the recording was
    /// paused (or lost) and the position jumped: a gap of more than `maxGap` seconds *and* more than
    /// `minJump` meters. Standing still for a while leaves no jump, so it doesn't split the line.
    static func segments(_ points: [TrackPoint], maxGap: TimeInterval = 20,
                         minJump: CLLocationDistance = 50) -> [[TrackPoint]] {
        var result: [[TrackPoint]] = []
        var current: [TrackPoint] = []
        for point in points {
            if let last = current.last,
               point.timestamp.timeIntervalSince(last.timestamp) > maxGap,
               CLLocation(latitude: last.latitude, longitude: last.longitude)
                .distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude)) > minJump {
                result.append(current)
                current = []
            }
            current.append(point)
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    init(latitude: Double, longitude: Double, altitude: Double, speed: Double, timestamp: Date,
         heartRate: Double? = nil) {
        self.latitude = latitude
        self.longitude = longitude
        self.altitude = altitude
        self.speed = speed
        self.timestamp = timestamp
        self.heartRate = heartRate
    }

    init(location: CLLocation) {
        self.latitude = location.coordinate.latitude
        self.longitude = location.coordinate.longitude
        self.altitude = location.altitude
        self.speed = location.speed
        self.timestamp = location.timestamp
    }
}
