import SwiftUI
import SwiftData

@main
struct JSTFTrailsApp: App {
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([Session.self, TrailMark.self])
        // Local storage only — add CloudKit entitlements + Team ID before enabling .automatic
        let config = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            // The store couldn't be opened (e.g. a failed schema migration). Never delete
            // it: move it aside, with its -wal/-shm companions, so the data can be
            // recovered, then start fresh so the app still launches.
            let stamp = Int(Date().timeIntervalSince1970)
            // percentEncoded: false — the default would turn "Application Support" into "%20".
            let storePath = config.url.path(percentEncoded: false)
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.moveItem(
                    atPath: storePath + suffix,
                    toPath: storePath + suffix + ".unreadable-\(stamp)"
                )
            }
            do {
                return try ModelContainer(for: schema, configurations: [config])
            } catch {
                // Last resort: run from memory rather than crash on launch.
                let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
                return try! ModelContainer(for: schema, configurations: [memory])
            }
        }
    }()

    init() {
        // The Live Activity's Pause/Resume button runs inside the app, even when it was started in
        // the background, so this is wired up at launch rather than when a screen appears.
        SessionControl.handler = { SessionTracker.shared.togglePause() }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(sharedModelContainer)
    }
}
