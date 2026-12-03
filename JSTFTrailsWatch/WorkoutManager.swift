import Foundation
import HealthKit
import CoreLocation
import Observation

/// Records a ski session on the Watch by itself: a HealthKit cross-country-skiing workout (which
/// keeps the app running with the screen off and records heart rate and calories), plus our own
/// GPS track. When it ends, the workout goes to Health and the session goes to the iPhone.
@MainActor
@Observable
final class WorkoutManager: NSObject {
    /// The one workout manager, shared by the screens and the iPhone-started launch path.
    static let shared = WorkoutManager()

    enum Phase { case idle, starting, running, paused, ending }

    private(set) var phase: Phase = .idle
    private(set) var elapsedSeconds = 0.0
    private(set) var distanceKm = 0.0
    private(set) var currentSpeedMph = 0.0
    private(set) var maxSpeedMph = 0.0
    private(set) var heartRate = 0.0
    /// Heart-rate readings taken while running, for the session's average and maximum.
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private var heartRateSum = 0.0
    @ObservationIgnored private var heartRateCount = 0
    @ObservationIgnored private var heartRateMax = 0.0
    /// Shown on the idle screen after a session, e.g. "0.91 mi saved — sending to iPhone".
    private(set) var lastResult: String?
    /// Trails credited in the session that just ended, for the idle screen.
    private(set) var lastSkiedTrails: [String] = []
    private(set) var errorMessage: String?
    /// True when the user has turned off location for this app, so nothing can be recorded.
    private(set) var locationDenied = false
    /// A session the app was recording when it last stopped unexpectedly, which couldn't be resumed
    /// (its Health workout is gone): the idle screen offers to save or discard what was recorded.
    private(set) var recoverable: WatchCheckpoint?
    /// True after a crashed session was picked up again, for a note on the recording screen.
    private(set) var recoveredNotice = false
    @ObservationIgnored private var isRecovering = false
    @ObservationIgnored private var sessionID = UUID()

    /// Where the session in progress is saved to disk (see `WatchCheckpoint`).
    nonisolated static var checkpointURL: URL {
        URL.applicationSupportDirectory.appending(path: "ActiveSession.json")
    }
    /// Writes and clears of the checkpoint go through one queue, so a late write can't undo a clear.
    private static let checkpointQueue = DispatchQueue(label: "checkpoint", qos: .utility)

    var isActive: Bool { phase == .running || phase == .paused }
    /// Sessions with less movement than this aren't worth saving (matches the phone).
    var hasMovement: Bool { distanceKm >= 0.03 }

    @ObservationIgnored private let healthStore = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var routeBuilder: HKWorkoutRouteBuilder?
    @ObservationIgnored private let locationManager = CLLocationManager()
    @ObservationIgnored private var points: [TrackPoint] = []
    @ObservationIgnored private var lastLocation: CLLocation?
    @ObservationIgnored private var startDate: Date?
    /// Moving time banked before `resumeDate`; elapsed = accumulated + time since `resumeDate`.
    @ObservationIgnored private var accumulatedSeconds = 0.0
    @ObservationIgnored private var resumeDate: Date?
    @ObservationIgnored private var timer: Timer?

    /// Below this speed (m/s) a fix is drift only if it also stays within GPS noise.
    /// (Same rule as the phone's `GPSDriftFilter`.)
    private static let stationarySpeedMps = 0.5

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 5
        locationManager.activityType = .fitness
        recoverable = WatchCheckpoint.load(from: Self.checkpointURL)
    }

    // MARK: - Controls

    func start() async {
        guard phase == .idle else { return }
        phase = .starting
        errorMessage = nil
        lastResult = nil
        lastSkiedTrails = []
        recoverable = nil
        recoveredNotice = false
        resetStats()
        sessionID = UUID()

        locationManager.requestWhenInUseAuthorization()
        updateLocationAuthorization()
        await startWorkout()

        let now = Date()
        startDate = now
        resumeDate = now
        phase = .running
        SessionOutbox.shared.publishWatchRecording(since: now)
        locationManager.startUpdatingLocation()
        startTimer()
        writeCheckpoint()
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
    }

    #if DEBUG
    /// Screenshot mode: look like a session in full swing, without a workout or GPS.
    func loadDemoRecording() {
        phase = .running
        elapsedSeconds = 2843
        distanceKm = 8.42
        currentSpeedMph = 7.3
        maxSpeedMph = 14.1
        heartRate = 146
    }
    #endif

    /// `notifyPeer` is false when the iPhone asked for this, so the request isn't echoed back.
    func pause(notifyPeer: Bool = true) {
        guard phase == .running, let resume = resumeDate else { return }
        if notifyPeer { SessionOutbox.shared.send(.pause) }
        accumulatedSeconds += Date().timeIntervalSince(resume)
        elapsedSeconds = accumulatedSeconds
        resumeDate = nil
        phase = .paused
        currentSpeedMph = 0
        session?.pause()
        locationManager.stopUpdatingLocation()
        writeCheckpoint()
    }

    func resume(notifyPeer: Bool = true) {
        guard phase == .paused else { return }
        if notifyPeer { SessionOutbox.shared.send(.resume) }
        resumeDate = Date()
        lastLocation = nil   // don't count the straight line between where we paused and resumed
        phase = .running
        session?.resume()
        locationManager.startUpdatingLocation()
        writeCheckpoint()
    }

    /// Ends the session. When `save` is true and there was movement, the workout is saved to Health
    /// and the session is queued for the iPhone; otherwise everything is discarded.
    func end(save: Bool, notifyPeer: Bool = true) async {
        guard isActive, let startDate else { return }
        // "Save" asks the phone to end and save too (it decides whether it recorded anything worth
        // keeping); only an explicit Discard asks it to throw its recording away.
        if notifyPeer { SessionOutbox.shared.send(save ? .end : .discard) }
        if phase == .running, let resume = resumeDate {
            accumulatedSeconds += Date().timeIntervalSince(resume)
        }
        elapsedSeconds = accumulatedSeconds
        phase = .ending
        SessionOutbox.shared.publishWatchRecording(since: nil)
        timer?.invalidate()
        timer = nil
        locationManager.stopUpdatingLocation()

        let endDate = Date()
        let keep = save && hasMovement && points.count >= 2
        session?.end()
        await finishWorkout(keep: keep, from: startDate, to: endDate)

        if keep {
            // Credit trails right here, so the season checklist works with no iPhone around.
            let trailNames = await creditTrails(for: points)
            lastSkiedTrails = trailNames
            WatchSeasonStore.shared.record(SkiRecord(
                id: sessionID, date: startDate, distanceKm: distanceKm, trailNames: trailNames))

            let payload = WatchSessionPayload(
                id: sessionID, startDate: startDate, endDate: endDate,
                elapsedSeconds: elapsedSeconds, distanceKm: distanceKm,
                maxSpeedMph: maxSpeedMph, points: points,
                avgHeartRate: heartRateCount > 0 ? heartRateSum / Double(heartRateCount) : nil,
                maxHeartRate: heartRateCount > 0 ? heartRateMax : nil
            )
            do {
                try SessionOutbox.shared.enqueue(payload)
                let trailCount = trailNames.count
                lastResult = "\(UnitSettings.shared.system.distanceText(km: distanceKm)) saved"
                    + (trailCount > 0 ? " · \(trailCount) trail\(trailCount == 1 ? "" : "s")" : "")
            } catch {
                errorMessage = "Couldn't queue the session for your iPhone."
            }
        } else {
            lastResult = save ? "No movement recorded — nothing saved" : "Session discarded"
        }
        session = nil
        builder = nil
        routeBuilder = nil
        resetStats()
        recoveredNotice = false
        phase = .idle
        // Only now that the session is safely handed on does the crash-recovery copy go.
        clearCheckpoint()
    }

    // MARK: - Crash recovery

    /// Saves the running session to disk so it can be picked up after a crash.
    private func writeCheckpoint() {
        guard let startDate else { return }
        let checkpoint = WatchCheckpoint(
            sessionID: sessionID, startDate: startDate, isPaused: phase == .paused,
            accumulatedSeconds: accumulatedSeconds, resumeDate: resumeDate,
            distanceKm: distanceKm, maxSpeedMph: maxSpeedMph,
            heartRateSum: heartRateSum, heartRateCount: heartRateCount, heartRateMax: heartRateMax,
            points: points, writtenAt: Date())
        let url = Self.checkpointURL
        Self.checkpointQueue.async { checkpoint.write(to: url) }
    }

    private func clearCheckpoint() {
        let url = Self.checkpointURL
        Self.checkpointQueue.async { WatchCheckpoint.clear(at: url) }
    }

    /// Called when the app starts (and by the system after a crash during a workout): if a session was
    /// in progress, reconnect to its Health workout, restore what was recorded, and carry on. If the
    /// workout is gone, keep what was recorded so the user can save or discard it.
    func recoverIfNeeded() async {
        guard phase == .idle, !isRecovering,
              let checkpoint = WatchCheckpoint.load(from: Self.checkpointURL) else { return }
        isRecovering = true
        defer { isRecovering = false }

        guard HKHealthStore.isHealthDataAvailable(),
              let recovered = try? await healthStore.recoverActiveWorkoutSession(),
              recovered.state == .running || recovered.state == .paused
        else {
            recoverable = checkpoint
            return
        }

        // Reconnect to the workout that carried on while the app was gone.
        let builder = recovered.associatedWorkoutBuilder()
        if builder.dataSource == nil {
            builder.dataSource = HKLiveWorkoutDataSource(
                healthStore: healthStore, workoutConfiguration: recovered.workoutConfiguration)
        }
        recovered.delegate = self
        builder.delegate = self
        session = recovered
        self.builder = builder

        // Restore what the app had recorded.
        sessionID = checkpoint.sessionID
        startDate = checkpoint.startDate
        points = checkpoint.points
        distanceKm = checkpoint.distanceKm
        maxSpeedMph = checkpoint.maxSpeedMph
        heartRateSum = checkpoint.heartRateSum
        heartRateCount = checkpoint.heartRateCount
        heartRateMax = checkpoint.heartRateMax
        accumulatedSeconds = checkpoint.accumulatedSeconds
        resumeDate = checkpoint.isPaused ? nil : checkpoint.resumeDate
        lastLocation = nil   // the gap while the app was gone isn't a straight line
        elapsedSeconds = checkpoint.elapsedSeconds(at: Date())

        // The Health route can't be recovered, so rebuild it from the saved points.
        routeBuilder = HKWorkoutRouteBuilder(healthStore: healthStore, device: nil)
        let locations = checkpoint.points.map {
            CLLocation(coordinate: $0.coordinate, altitude: $0.altitude, horizontalAccuracy: 10,
                       verticalAccuracy: 10, course: -1, speed: $0.speed, timestamp: $0.timestamp)
        }
        if !locations.isEmpty { routeBuilder?.insertRouteData(locations) { _, _ in } }

        recoverable = nil
        recoveredNotice = true
        errorMessage = nil
        phase = checkpoint.isPaused ? .paused : .running
        locationManager.requestWhenInUseAuthorization()
        updateLocationAuthorization()
        if phase == .running { locationManager.startUpdatingLocation() }
        SessionOutbox.shared.publishWatchRecording(since: checkpoint.startDate)
        startTimer()
        writeCheckpoint()
    }

    /// Sends a session that couldn't be resumed to the iPhone (the Health workout is not saved).
    func saveRecovered() async {
        guard let checkpoint = recoverable else { return }
        recoverable = nil
        guard checkpoint.hasMovement else {
            lastResult = "The unfinished session had no movement — discarded"
            clearCheckpoint()
            return
        }
        let trailNames = await creditTrails(for: checkpoint.points)
        lastSkiedTrails = trailNames
        WatchSeasonStore.shared.record(SkiRecord(
            id: checkpoint.sessionID, date: checkpoint.startDate,
            distanceKm: checkpoint.distanceKm, trailNames: trailNames))
        do {
            try SessionOutbox.shared.enqueue(checkpoint.payload(endDate: checkpoint.writtenAt))
            lastResult = "\(UnitSettings.shared.system.distanceText(km: checkpoint.distanceKm)) recovered and saved"
        } catch {
            errorMessage = "Couldn't queue the session for your iPhone."
        }
        clearCheckpoint()
    }

    func discardRecovered() {
        recoverable = nil
        clearCheckpoint()
    }

    /// Names of the trails a track earned credit for.
    private func creditTrails(for points: [TrackPoint]) async -> [String] {
        let segmentIDs = await TrailDataService.shared.detectSkiedTrails(from: points)
        return TrailDataService.shared.namedTrails(forSegmentIDs: segmentIDs).map(\.name)
    }

    // MARK: - HealthKit workout

    /// Starts the workout. If HealthKit isn't available or permission is denied, recording
    /// carries on without a workout so the session itself isn't lost.
    private func startWorkout() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            errorMessage = "Health isn't available — recording without a workout."
            return
        }
        do {
            var share: Set<HKSampleType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute()]
            if #available(watchOS 11, *) { share.insert(HKQuantityType(.distanceCrossCountrySkiing)) }
            let read: Set<HKObjectType> = [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
            try await healthStore.requestAuthorization(toShare: share, read: read)

            let configuration = HKWorkoutConfiguration()
            configuration.activityType = .crossCountrySkiing
            configuration.locationType = .outdoor

            let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
            session.delegate = self
            builder.delegate = self
            self.session = session
            self.builder = builder
            routeBuilder = HKWorkoutRouteBuilder(healthStore: healthStore, device: nil)

            let start = Date()
            session.startActivity(with: start)
            try await builder.beginCollection(at: start)
        } catch {
            session = nil
            builder = nil
            routeBuilder = nil
            errorMessage = "Couldn't start a Health workout — recording without one."
        }
    }

    private func finishWorkout(keep: Bool, from start: Date, to end: Date) async {
        guard let builder else { return }
        do {
            try await builder.endCollection(at: end)
            guard keep else {
                builder.discardWorkout()
                return
            }
            if #available(watchOS 11, *) {
                let distance = HKQuantitySample(
                    type: HKQuantityType(.distanceCrossCountrySkiing),
                    quantity: HKQuantity(unit: .meter(), doubleValue: distanceKm * 1000),
                    start: start, end: end
                )
                try? await builder.addSamples([distance])
            }
            if let workout = try await builder.finishWorkout() {
                _ = try? await routeBuilder?.finishRoute(with: workout, metadata: nil)
            }
        } catch {
            // The session itself is still sent to the phone.
            errorMessage = "Couldn't save the workout to Health."
            builder.discardWorkout()
        }
    }

    // MARK: - Stats

    /// Shows the reading, and counts it toward the session's average and maximum while running.
    fileprivate func recordHeartRate(_ bpm: Double) {
        heartRate = bpm
        guard phase == .running, bpm > 0 else { return }
        heartRateSum += bpm
        heartRateCount += 1
        heartRateMax = max(heartRateMax, bpm)
    }

    private func resetStats() {
        elapsedSeconds = 0
        distanceKm = 0
        currentSpeedMph = 0
        maxSpeedMph = 0
        heartRate = 0
        points = []
        heartRateSum = 0
        heartRateCount = 0
        heartRateMax = 0
        lastLocation = nil
        startDate = nil
        resumeDate = nil
        accumulatedSeconds = 0
    }

    private func updateLocationAuthorization() {
        let status = locationManager.authorizationStatus
        locationDenied = (status == .denied || status == .restricted)
    }

    private func tick() {
        guard phase == .running, let resume = resumeDate else { return }
        elapsedSeconds = accumulatedSeconds + Date().timeIntervalSince(resume)
        ticks += 1
        if ticks % 5 == 0 { sendLive() }
        if ticks % 30 == 0 { writeCheckpoint() }
    }

    /// Every few seconds, tells the iPhone how the session is going (for its "Watch is recording" card).
    private func sendLive() {
        SessionOutbox.shared.sendLive(PeerLive(
            isPaused: phase == .paused, elapsedSeconds: elapsedSeconds, distanceKm: distanceKm, sent: Date()))
    }

    private func handle(_ location: CLLocation) {
        guard phase == .running, location.horizontalAccuracy >= 0, location.horizontalAccuracy < 20 else { return }
        // When updates start, iOS can deliver a cached fix from before the session began.
        if let startDate, location.timestamp < startDate.addingTimeInterval(-5) { return }

        // Ignore GPS drift while standing still (same rule as the phone).
        let delta = lastLocation.map { $0.distance(from: location) }
        if let delta, location.speed < Self.stationarySpeedMps, delta < max(5, location.horizontalAccuracy) {
            currentSpeedMph = 0
            return
        }

        var point = TrackPoint(location: location)
        point.heartRate = heartRate > 0 ? heartRate : nil
        points.append(point)
        let speedMph = max(0, location.speed) * 2.23694
        currentSpeedMph = speedMph
        maxSpeedMph = max(maxSpeedMph, speedMph)
        distanceKm += (delta ?? 0) / 1000
        lastLocation = location

        routeBuilder?.insertRouteData([location]) { _, _ in }
    }
}

// MARK: - HealthKit delegates

extension WorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {}

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in self.errorMessage = "The Health workout stopped unexpectedly." }
    }
}

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let heartRateType = HKQuantityType(.heartRate)
        guard collectedTypes.contains(heartRateType),
              let bpm = workoutBuilder.statistics(for: heartRateType)?
                .mostRecentQuantity()?
                .doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        else { return }
        Task { @MainActor in self.recordHeartRate(bpm) }
    }
}

// MARK: - Location

extension WorkoutManager: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            for location in locations { self.handle(location) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.updateLocationAuthorization() }
    }
}
