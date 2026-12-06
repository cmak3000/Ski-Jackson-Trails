import SwiftUI
import SwiftData

/// Cross-tab navigation: lets the Season tab jump to the Map and focus a trail.
@Observable
final class AppRouter {
    var selectedTab = 0
    var focusTrailName: String?
    /// The season shown on the Season and You tabs.
    var selectedSeason: Season = .current
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var tracker = SessionTracker.shared
    @State private var router = AppRouter()
    private let locationService = LocationService.shared
    @State private var showingSession = false
    @State private var completedSession: Session?
    @State private var summarySession: Session?
    @State private var recoveryDeferred = false
    @State private var confirmingStartWhileWatchRecords = false

    /// Offer recovery only while idle. Recover/Discard clear the checkpoint, which hides
    /// the alert; "Not Now" hides it for this launch.
    private var showingRecovery: Binding<Bool> {
        Binding(
            get: { tracker.recoverableCheckpoint != nil && !tracker.isActive && !recoveryDeferred },
            set: { _ in }
        )
    }

    var body: some View {
        TabView(selection: $router.selectedTab) {
            TrailMapView()
                .tabItem { Label("Map", systemImage: "map") }
                .tag(0)
                .overlay(alignment: .bottom) {
                    if !tracker.isActive {
                        VStack(spacing: 12) {
                            if WatchBridge.shared.watchRecordingSince != nil {
                                WatchRecordingCard(bridge: WatchBridge.shared)
                            }
                            StartSessionButton(tracker: tracker, showingSession: $showingSession,
                                           watchIsRecording: WatchBridge.shared.watchRecordingSince != nil,
                                           confirmingStart: $confirmingStartWhileWatchRecords)
                        }
                        // The overlay already sits above the tab bar (safe area); no magic offset.
                        .padding(.bottom, 24)
                    }
                }

            DashboardView()
                .tabItem { Label("Season", systemImage: "checklist") }
                .tag(1)

            YouView()
                .tabItem { Label("You", systemImage: "person.crop.circle") }
                .tag(2)
        }
        .environment(router)
        .fullScreenCover(isPresented: $showingSession, onDismiss: {
            // Present the summary only once the session screen has fully dismissed.
            summarySession = completedSession
            completedSession = nil
            uploadToStrava()
        }) {
            ActiveSessionView(tracker: tracker, isPresented: $showingSession, completedSession: $completedSession)
        }
        .sheet(item: $summarySession) { session in
            SessionSummaryView(session: session)
        }
        .alert("Unfinished Session", isPresented: showingRecovery, presenting: tracker.recoverableCheckpoint) { _ in
            Button("Recover") {
                Task { summarySession = await tracker.recoverCheckpoint(in: modelContext) }
            }
            Button("Discard", role: .destructive) { tracker.discardRecoverableCheckpoint() }
            // The checkpoint stays on disk, so this just asks again next launch.
            Button("Not Now", role: .cancel) { recoveryDeferred = true }
        } message: { checkpoint in
            Text("The app closed during a session (\(UnitSettings.shared.system.distanceText(km: checkpoint.distanceKm))). Recover it?")
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { tracker.writeCheckpoint() }
            if phase == .active { importWatchSessions() }
        }
        .onAppear {
            #if DEBUG
            if ScreenshotMode.isActive { openScreenshotScreen(); return }
            #endif
            if locationService.authorizationStatus == .notDetermined {
                locationService.requestPermission()
            }
            // Sessions recorded on the Apple Watch arrive as files; import them as they land,
            // and any that arrived while the app wasn't running.
            WatchBridge.shared.onSessionReceived = { importWatchSessions() }
            WatchBridge.shared.onCommand = { command in handlePeer(command) }
            importWatchSessions()
        }
    }

    #if DEBUG
    /// Screenshot mode: go straight to the screen named on the command line.
    private func openScreenshotScreen() {
        recoveryDeferred = true
        switch ScreenshotMode.screen {
        case "season": router.selectedTab = 1
        case "you": router.selectedTab = 2
        case "summary":
            var newest = FetchDescriptor<Session>(sortBy: [SortDescriptor(\.date, order: .reverse)])
            newest.fetchLimit = 1
            summarySession = try? modelContext.fetch(newest).first
        case "recording":
            tracker.loadDemoRecording()
            showingSession = true
        default: break
        }
    }
    #endif

    /// The Watch asked this phone to pause, resume, end or discard its running session.
    private func handlePeer(_ command: PeerCommand) {
        guard tracker.isActive else { return }
        switch command {
        case .pause: tracker.pause(notifyPeer: false)
        case .resume: tracker.resume(notifyPeer: false)
        case .end, .discard:
            Task {
                completedSession = await tracker.finish(save: command == .end, in: modelContext, notifyPeer: false)
                showingSession = false
            }
        }
    }

    /// Saves any sessions recorded on the Watch, and shows the newest one's summary (unless the
    /// user is mid-session or already looking at a summary).
    private func importWatchSessions() {
        Task {
            let imported = await WatchSessionImporter.importPending(into: modelContext)
            if let newest = imported.last, !showingSession, summarySession == nil {
                summarySession = newest
            }
            uploadToStrava()
        }
    }

    /// With automatic Strava upload on, sends new sessions. An iPhone recording first waits a few
    /// minutes for the Watch's copy of the same ski, so this checks once more after that.
    private func uploadToStrava() {
        Task {
            await StravaSessionUpload.uploadPending(in: modelContext)
            try? await Task.sleep(for: .seconds(StravaSessionUpload.watchCopyWait + 15))
            await StravaSessionUpload.uploadPending(in: modelContext)
        }
    }
}

private struct StartSessionButton: View {
    let tracker: SessionTracker
    @Binding var showingSession: Bool
    /// True while the Apple Watch is recording its own session.
    let watchIsRecording: Bool
    @Binding var confirmingStart: Bool

    private func start() {
        tracker.start()
        showingSession = true
    }

    var body: some View {
        Button {
            // Two recordings of the same ski are merged afterwards, but ask first.
            if watchIsRecording { confirmingStart = true } else { start() }
        } label: {
            HStack {
                Image(systemName: "play.fill")
                Text("Start Skiing")
                    .fontWeight(.semibold)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
            .background(Color.green)
            .foregroundStyle(.white)
            .clipShape(Capsule())
            .shadow(radius: 4, y: 2)
        }
        // A floating map control: let it grow, but not so far it covers the locate button.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .confirmationDialog("Your Apple Watch is recording", isPresented: $confirmingStart,
                            titleVisibility: .visible) {
            Button("Start on iPhone Too") { start() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Recording on both is fine: afterwards the two are merged into one session, keeping the Watch's heart rate.")
        }
    }
}
