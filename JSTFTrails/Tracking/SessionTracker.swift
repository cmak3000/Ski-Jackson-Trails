import Foundation
import CoreLocation
import Observation
import SwiftData

@MainActor
@Observable
final class SessionTracker {
    /// The one session tracker, shared by the screens and the Live Activity's Pause button.
    static let shared = SessionTracker()

    var isActive = false
    var elapsedSeconds: Double = 0
    var distanceKm: Double = 0
    var currentSpeedMph: Double = 0
    var maxSpeedMph: Double = 0
    private(set) var trackPoints: [TrackPoint] = []
    /// Climb and descent so far (smoothed; see `ElevationGain`).
    private(set) var elevation = ElevationGain(threshold: ElevationGain.threshold(usingTerrain: TerrainElevation.bundled != nil))

    private(set) var isPaused = false

    private var startDate: Date?
    /// Active (unpaused) time banked before `resumeDate`.
    private var accumulatedSeconds: Double = 0
    /// Start of the current running stretch; elapsed = accumulated + time since this.
    private var resumeDate: Date?
    private var lastLocation: CLLocation?
    private var timer: Timer?
    /// Consumes `LocationService`'s update stream while a session is recording.
    private var locationTask: Task<Void, Never>?
    /// The lock-screen / Dynamic Island view of the session.
    private let liveActivity = SessionLiveActivity()

    /// Current numbers for the Live Activity. While running, `timerStart` lets the system count
    /// the clock itself; the text fields are in the user's chosen units.
    private var liveActivityState: SessionActivityAttributes.ContentState {
        let units = UnitSettings.shared.system
        return .init(
            isPaused: isPaused,
            timerStart: Date().addingTimeInterval(-elapsedSeconds),
            elapsedText: Session.clockString(elapsedSeconds),
            distanceText: units.distanceText(km: distanceKm),
            speedText: units.speedText(mph: currentSpeedMph),
            climbText: units.elevationText(meters: elevation.gainMeters)
        )
    }

    /// Starts (or restarts, after a pause) location updates and feeds them to `handleLocation`.
    private func beginLocationUpdates() {
        locationTask?.cancel()
        let updates = LocationService.shared.startTracking()
        locationTask = Task { [weak self] in
            for await location in updates {
                self?.handleLocation(location)
            }
        }
    }

    private func endLocationUpdates() {
        locationTask?.cancel()
        locationTask = nil
        LocationService.shared.stopTracking()
    }

    /// Whether starting here also starts a workout on the Apple Watch (a setting; on by default).
    private static var alsoRecordOnWatch: Bool {
        UserDefaults.standard.object(forKey: "alsoRecordOnWatch") as? Bool ?? true
    }

    func start() {
        // A new session supersedes any leftover checkpoint (it gets overwritten).
        recoverableCheckpoint = nil
        trackPoints.removeAll()
        elevation = ElevationGain(threshold: ElevationGain.threshold(usingTerrain: TerrainElevation.bundled != nil))
        distanceKm = 0
        maxSpeedMph = 0
        elapsedSeconds = 0
        lastLocation = nil
        startDate = Date()
        accumulatedSeconds = 0
        resumeDate = startDate
        isPaused = false
        isActive = true

        beginLocationUpdates()
        if let startDate { liveActivity.start(liveActivityState, startDate: startDate) }
        WatchBridge.shared.publishPhoneRecording(since: startDate)
        // Record on the Watch too (heart rate, and its own track), unless it is already recording.
        if Self.alsoRecordOnWatch, WatchBridge.shared.watchRecordingSince == nil {
            WatchBridge.shared.startWatchWorkout()
        }

        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isPaused, let resume = self.resumeDate else { return }
                self.elapsedSeconds = self.accumulatedSeconds + Date().timeIntervalSince(resume)
                self.liveActivity.update(self.liveActivityState)
                if Int(self.elapsedSeconds) % Self.checkpointInterval == 0 { self.writeCheckpoint() }
            }
        }
    }

    #if DEBUG
    /// Screenshot mode: look like a session in full swing, without GPS or a Live Activity.
    func loadDemoRecording() {
        isActive = true
        isPaused = false
        startDate = Date().addingTimeInterval(-2843)
        elapsedSeconds = 2843
        distanceKm = 8.42
        currentSpeedMph = 7.3
        maxSpeedMph = 14.1
        elevation = ElevationGain(threshold: 1)
        for altitude in [300.0, 330, 310, 355, 340, 372] { elevation.add(altitude: altitude) }
    }
    #endif

    /// Freezes the clock and stops recording movement (e.g. while riding a lift or at a break).
    /// `notifyPeer` is false when the Watch asked for this, so the request isn't echoed back.
    func pause(notifyPeer: Bool = true) {
        guard isActive, !isPaused, let resume = resumeDate else { return }
        if notifyPeer { WatchBridge.shared.send(.pause) }
        accumulatedSeconds += Date().timeIntervalSince(resume)
        elapsedSeconds = accumulatedSeconds
        isPaused = true
        currentSpeedMph = 0
        endLocationUpdates()
        writeCheckpoint()
        liveActivity.update(liveActivityState, force: true)
    }

    /// Pause if running, resume if paused (the Live Activity's button).
    func togglePause() {
        if isPaused { resume() } else { pause() }
    }

    func resume(notifyPeer: Bool = true) {
        guard isActive, isPaused else { return }
        if notifyPeer { WatchBridge.shared.send(.resume) }
        resumeDate = Date()
        // Don't count the straight line between where we paused and where we resumed.
        lastLocation = nil
        isPaused = false
        beginLocationUpdates()
        liveActivity.update(liveActivityState, force: true)
    }

    // MARK: - Crash recovery

    /// Seconds between automatic checkpoints while a session is running.
    private static let checkpointInterval = 30

    /// An unfinished session left on disk by a previous run, if any.
    private(set) var recoverableCheckpoint: SessionCheckpoint? = SessionTracker.loadRecoverableCheckpoint()

    /// A leftover checkpoint worth offering; ones with no real movement are cleared silently.
    private static func loadRecoverableCheckpoint() -> SessionCheckpoint? {
        guard let checkpoint = SessionCheckpoint.load() else { return nil }
        guard checkpoint.distanceKm >= minimumSavedDistanceKm else {
            SessionCheckpoint.clear()
            return nil
        }
        return checkpoint
    }

    /// Saves the current state to disk (also called when the app backgrounds).
    func writeCheckpoint() {
        guard isActive, let startDate else { return }
        let checkpoint = SessionCheckpoint(
            startDate: startDate,
            elapsedSeconds: elapsedSeconds,
            distanceKm: distanceKm,
            maxSpeedMph: maxSpeedMph,
            trackPoints: trackPoints
        )
        // Encoding thousands of points shouldn't block the main thread.
        Task.detached(priority: .utility) { checkpoint.write() }
    }

    /// Turns the leftover checkpoint into a saved session (or drops it if empty).
    func recoverCheckpoint(in context: ModelContext) async -> Session? {
        guard let checkpoint = recoverableCheckpoint else { return nil }
        recoverableCheckpoint = nil
        guard checkpoint.distanceKm >= Self.minimumSavedDistanceKm else {
            SessionCheckpoint.clear()
            return nil
        }
        let detected = await TrailDataService.shared.detectSkiedTrails(from: checkpoint.trackPoints)
        let session = Session(
            date: checkpoint.startDate,
            durationSeconds: checkpoint.elapsedSeconds,
            distanceKm: checkpoint.distanceKm,
            maxSpeedMph: checkpoint.maxSpeedMph,
            trailIDs: detected,
            trackPoints: checkpoint.trackPoints
        )
        context.insert(session)
        try? context.save()
        SessionCheckpoint.clear()
        return session
    }

    func discardRecoverableCheckpoint() {
        recoverableCheckpoint = nil
        SessionCheckpoint.clear()
    }

    /// Sessions with less movement than this (km) aren't worth saving.
    static let minimumSavedDistanceKm = 0.03

    var hasRecordedMovement: Bool { distanceKm >= Self.minimumSavedDistanceKm }

    /// Ends the session, saving it to `context` when `save` is true and there was
    /// movement. Returns the saved session, or nil if it was discarded.
    func finish(save: Bool, in context: ModelContext, notifyPeer: Bool = true) async -> Session? {
        // "Save" tells the other device to end and save too, and it decides for itself whether it
        // recorded anything worth keeping; only an explicit Discard tells it to throw its recording away.
        if notifyPeer { WatchBridge.shared.send(save ? .end : .discard) }
        guard save, hasRecordedMovement else {
            discard(notifyPeer: false)
            return nil
        }
        let started = startDate ?? Date().addingTimeInterval(-elapsedSeconds)
        let session = await stop()
        // If the Watch recorded this same ski and its session is already here, keep that one (it has
        // heart rate) instead of saving a second copy.
        if let span = SessionMerge.span(of: session.trackPoints),
           let existing = SessionMerge.sessions(overlapping: span, in: context).first {
            SessionCheckpoint.clear()
            return existing
        }
        context.insert(session)
        try? context.save()
        // Also record it in Apple Health (best effort; nothing waits on it).
        let (seconds, distance, points) = (session.durationSeconds, session.distanceKm, session.trackPoints)
        Task {
            await HealthWorkoutSaver.save(startDate: started, endDate: Date(), durationSeconds: seconds,
                                          distanceKm: distance, points: points)
        }
        // Only drop the checkpoint once the session is safely stored.
        SessionCheckpoint.clear()
        return session
    }

    /// Ends tracking without producing a session.
    func discard(notifyPeer: Bool = true) {
        if notifyPeer { WatchBridge.shared.send(.discard) }
        endTracking()
        SessionCheckpoint.clear()
    }

    private func endTracking() {
        isActive = false
        isPaused = false
        timer?.invalidate()
        timer = nil
        endLocationUpdates()
        liveActivity.end()
        WatchBridge.shared.publishPhoneRecording(since: nil)
    }

    func stop() async -> Session {
        endTracking()

        let detected = await TrailDataService.shared.detectSkiedTrails(from: trackPoints)

        return Session(
            durationSeconds: elapsedSeconds,
            distanceKm: distanceKm,
            maxSpeedMph: maxSpeedMph,
            trailIDs: detected,
            trackPoints: trackPoints
        )
    }

    private func handleLocation(_ location: CLLocation) {
        guard isActive, !isPaused else { return }
        // When updates start, iOS can deliver a cached fix from before the session began.
        if let startDate, location.timestamp < startDate.addingTimeInterval(-5) { return }

        // Drop GPS drift while standing still so it doesn't inflate distance or max speed.
        let delta = lastLocation.map { $0.distance(from: location) }
        guard !GPSDriftFilter.isDrift(
            speed: location.speed,
            distanceFromLast: delta,
            horizontalAccuracy: location.horizontalAccuracy
        ) else {
            currentSpeedMph = 0
            return
        }

        trackPoints.append(TrackPoint(location: location))
        if let altitude = ElevationGain.altitude(
            latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
            gps: location.verticalAccuracy >= 0 ? location.altitude : nil, terrain: .bundled) {
            elevation.add(altitude: altitude)
        }

        let speedMph = max(0, location.speed) * 2.23694
        currentSpeedMph = speedMph
        if speedMph > maxSpeedMph { maxSpeedMph = speedMph }

        distanceKm += (delta ?? 0) / 1000
        lastLocation = location
    }
}
