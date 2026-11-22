import Foundation
import SwiftData

/// Optional iCloud sync of the sessions and season marks, through the user's own private iCloud
/// (CloudKit). It is **off by default**: turning it on (About → iCloud) takes effect the next time the app
/// starts, after a backup copy of the local data is made. If iCloud can't be used, the app quietly stays on
/// local storage and says why in About.
enum CloudSync {
    /// The CloudKit container (it must also be set up in the Apple Developer account, see docs/ICLOUD.md).
    static let containerID = "iCloud.com.kleinc.JSTFTrails"

    static let enabledKey = "iCloudSyncEnabled"
    /// Written at launch: whether the open store is syncing, and if not, why.
    static let activeKey = "iCloudSyncActive"
    static let errorKey = "iCloudSyncError"
    private static let backupDoneKey = "iCloudBackupDone"

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    /// True when a person is signed in to iCloud on this device.
    static var isSignedIn: Bool { FileManager.default.ubiquityIdentityToken != nil }

    /// What About shows under the switch.
    static func statusText(enabled: Bool, active: Bool, error: String?, signedIn: Bool) -> String {
        if !enabled { return "Off. Your sessions stay on this device." }
        if !signedIn { return "Sign in to iCloud in the Settings app to sync." }
        if active { return "On. Sessions and season marks sync through your private iCloud." }
        if let error { return "Couldn't start iCloud sync (\(error)). Using this device only." }
        return "Will start the next time you open the app."
    }

    /// The configuration to open the store with: iCloud when the person asked for it, else local only.
    static func configuration(schema: Schema, wantsCloud: Bool) -> ModelConfiguration {
        wantsCloud
            ? ModelConfiguration(schema: schema, cloudKitDatabase: .private(containerID))
            : ModelConfiguration(schema: schema, cloudKitDatabase: .none)
    }

    /// Opens the store. With sync on it first copies the local store aside (once), and if iCloud can't
    /// be started it falls back to local storage. Records what happened for About to show.
    static func openContainer(schema: Schema, defaults: UserDefaults = .standard) throws -> ModelContainer {
        defaults.set(false, forKey: activeKey)
        defaults.removeObject(forKey: errorKey)
        let wantsCloud = defaults.bool(forKey: enabledKey)

        if wantsCloud {
            if !defaults.bool(forKey: backupDoneKey) {
                backUpLocalStore(schema: schema)
                defaults.set(true, forKey: backupDoneKey)
            }
            do {
                let container = try ModelContainer(for: schema, configurations: [configuration(schema: schema, wantsCloud: true)])
                defaults.set(true, forKey: activeKey)
                return container
            } catch {
                defaults.set(String(describing: error).prefix(120).description, forKey: errorKey)
            }
        }
        return try ModelContainer(for: schema, configurations: [configuration(schema: schema, wantsCloud: false)])
    }

    /// Copies the store files to a dated folder in Application Support/Backups, so turning sync on can
    /// never cost the data already on this device.
    static func backUpLocalStore(schema: Schema) {
        let source = ModelConfiguration(schema: schema).url
        let manager = FileManager.default
        guard manager.fileExists(atPath: source.path(percentEncoded: false)) else { return }
        let stamp = Int(Date().timeIntervalSince1970)
        let folder = source.deletingLastPathComponent()
            .appending(path: "Backups/before-icloud-\(stamp)", directoryHint: .isDirectory)
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        for suffix in ["", "-wal", "-shm"] {
            let file = URL(fileURLWithPath: source.path(percentEncoded: false) + suffix)
            if manager.fileExists(atPath: file.path(percentEncoded: false)) {
                try? manager.copyItem(at: file, to: folder.appending(path: file.lastPathComponent))
            }
        }
    }
}

/// Keeps the small settings (units, season goals) the same across a person's devices through iCloud's
/// key-value store, when sync is on. The settings themselves stay in `UserDefaults`; this just mirrors them.
final class SettingsMirror: @unchecked Sendable {
    private let local: UserDefaults
    private let remote: SettingsStore
    /// Called (on any thread) with a key whose value arrived from another device.
    var onRemoteChange: ((String) -> Void)?

    /// Settings worth syncing: the unit choice and every season's goals.
    static func isSynced(_ key: String) -> Bool { key == "unitSystem" || key.hasPrefix("seasonGoals-") }

    init(local: UserDefaults = .standard, remote: SettingsStore) {
        self.local = local
        self.remote = remote
    }

    /// Sends a changed setting to iCloud.
    func push(key: String, value: String?) {
        guard Self.isSynced(key) else { return }
        remote.set(value, forKey: key)
    }

    /// Pulls everything from iCloud into local settings: a value there wins (it is the latest any device
    /// wrote), and a local-only value is uploaded so the first device's settings reach the others.
    func reconcile() {
        for key in remote.allKeys() where Self.isSynced(key) {
            if let value = remote.string(forKey: key), local.string(forKey: key) != value {
                local.set(value, forKey: key)
                onRemoteChange?(key)
            }
        }
        for (key, value) in local.dictionaryRepresentation() where Self.isSynced(key) {
            if let text = value as? String, remote.string(forKey: key) == nil { remote.set(text, forKey: key) }
        }
    }
}

/// Somewhere a setting can be stored for syncing: iCloud's key-value store in the app, a fake in tests.
protocol SettingsStore: AnyObject {
    func string(forKey key: String) -> String?
    func set(_ value: String?, forKey key: String)
    func allKeys() -> [String]
}

/// iCloud's key-value store, as a `SettingsStore`.
final class UbiquitousSettingsStore: SettingsStore {
    private let store = NSUbiquitousKeyValueStore.default
    func string(forKey key: String) -> String? { store.string(forKey: key) }
    func set(_ value: String?, forKey key: String) {
        if let value { store.set(value, forKey: key) } else { store.removeObject(forKey: key) }
        store.synchronize()
    }
    func allKeys() -> [String] { Array(store.dictionaryRepresentation.keys) }
}

/// The running mirror (nil while sync is off), so the places that change a setting can pass it on.
enum CloudSettings {
    nonisolated(unsafe) static var mirror: SettingsMirror?

    /// Starts mirroring when the store opened with iCloud sync active.
    @MainActor
    static func startIfActive() {
        guard UserDefaults.standard.bool(forKey: CloudSync.activeKey) else { return }
        let mirror = SettingsMirror(remote: UbiquitousSettingsStore())
        mirror.onRemoteChange = { key in
            // A unit choice made on another device takes effect here too.
            if key == "unitSystem", let raw = UserDefaults.standard.string(forKey: key), let system = UnitSystem(rawValue: raw) {
                Task { @MainActor in UnitSettings.shared.system = system }
            }
        }
        self.mirror = mirror
        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: nil, queue: .main
        ) { _ in mirror.reconcile() }
        NSUbiquitousKeyValueStore.default.synchronize()
        mirror.reconcile()
    }
}
