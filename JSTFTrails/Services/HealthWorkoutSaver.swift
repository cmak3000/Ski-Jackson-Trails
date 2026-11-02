import Foundation
import HealthKit
import CoreLocation

/// Saves a session recorded on the iPhone to Apple Health as a cross-country skiing workout, with
/// its route, so it shows up in Fitness and syncs to apps such as Strava through Health.
/// (Sessions recorded on the Watch are saved to Health by the Watch itself.)
enum HealthWorkoutSaver {
    /// Returns true when the workout was saved. Quietly does nothing if Health is unavailable
    /// or the user hasn't allowed writing workouts.
    @discardableResult
    static func save(startDate: Date, endDate: Date, durationSeconds: Double,
                     distanceKm: Double, points: [TrackPoint]) async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        let store = HKHealthStore()

        var share: Set<HKSampleType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute()]
        if #available(iOS 18, *) { share.insert(HKQuantityType(.distanceCrossCountrySkiing)) }
        do {
            try await store.requestAuthorization(toShare: share, read: [])
        } catch {
            return false
        }
        guard store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else { return false }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .crossCountrySkiing
        configuration.locationType = .outdoor

        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: startDate)
            if #available(iOS 18, *) {
                let distance = HKQuantitySample(
                    type: HKQuantityType(.distanceCrossCountrySkiing),
                    quantity: HKQuantity(unit: .meter(), doubleValue: distanceKm * 1000),
                    start: startDate, end: endDate
                )
                try await builder.addSamples([distance])
            }
            try await builder.endCollection(at: endDate)
            guard let workout = try await builder.finishWorkout() else { return false }

            // The route is a nicety: the workout is already saved if this part fails.
            let route = HKWorkoutRouteBuilder(healthStore: store, device: .local())
            let locations = points.map {
                CLLocation(
                    coordinate: $0.coordinate, altitude: $0.altitude,
                    horizontalAccuracy: 10, verticalAccuracy: 10,
                    course: -1, speed: $0.speed, timestamp: $0.timestamp)
            }
            if !locations.isEmpty {
                try await route.insertRouteData(locations)
                _ = try await route.finishRoute(with: workout, metadata: nil)
            }
            return true
        } catch {
            return false
        }
    }
}
