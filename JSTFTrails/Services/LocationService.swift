import Foundation
import CoreLocation
import Observation

@Observable
final class LocationService: NSObject, CLLocationManagerDelegate {
    static let shared = LocationService()

    var currentLocation: CLLocation?
    var authorizationStatus: CLAuthorizationStatus = .notDetermined
    var isTracking = false

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var continuation: AsyncStream<CLLocation>.Continuation?

    override private init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 5
        manager.activityType = .fitness
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false
        authorizationStatus = manager.authorizationStatus
    }

    func requestPermission() {
        manager.requestAlwaysAuthorization()
    }

    /// Starts location updates and returns them as a stream. The stream ends when
    /// `stopTracking()` is called; starting again replaces any previous stream.
    func startTracking() -> AsyncStream<CLLocation> {
        continuation?.finish()
        let (stream, continuation) = AsyncStream.makeStream(of: CLLocation.self)
        self.continuation = continuation
        manager.startUpdatingLocation()
        isTracking = true
        return stream
    }

    func stopTracking() {
        manager.stopUpdatingLocation()
        continuation?.finish()
        continuation = nil
        isTracking = false
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last, loc.horizontalAccuracy < 20 else { return }
        currentLocation = loc
        continuation?.yield(loc)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
    }
}
