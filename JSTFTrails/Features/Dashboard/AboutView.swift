import SwiftUI
import AuthenticationServices

/// Where the privacy policy and support pages live, once they are hosted (see docs/PUBLISHING.md).
/// While a link is nil the About screen simply leaves it out.
enum AppLinks {
    static let privacyPolicy = URL(string: "https://klein.ski/privacy-policy")
    static let support = URL(string: "https://klein.ski/support")
    static let donateToJSTF = URL(string: "https://www.jacksonxc.org/give-now/")!
    /// Forwards to the JSTF's current trail map PDF (docs/trailmap.html), so a new season's map
    /// only needs that page updated, not the app.
    static let jstfTrailMap = URL(string: "https://klein.ski/trailmap")!
    static let source = URL(string: "https://github.com/cmak3000/Ski-Jackson-Trails")
    static let openStreetMapCopyright = URL(string: "https://www.openstreetmap.org/copyright")!
    static let usgsNationalMap = URL(string: "https://www.usgs.gov/programs/national-geospatial-program/national-map")!
}

/// App version, independence notice, and the data credits the OpenStreetMap license requires.
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var units = UnitSettings.shared
    @AppStorage("alsoRecordOnWatch") private var alsoRecordOnWatch = true
    @AppStorage(CloudSync.enabledKey) private var iCloudEnabled = false
    @AppStorage(CloudSync.activeKey) private var iCloudActive = false
    @AppStorage(CloudSync.errorKey) private var iCloudError = ""
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var strava = StravaClient.shared
    @State private var stravaMessage: String?
    @AppStorage(StravaSessionUpload.autoUploadKey) private var stravaAutoUpload = false

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Units") {
                    Picker("Units", selection: $units.system) {
                        ForEach(UnitSystem.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    Text("Applies to distance, speed and elevation on the iPhone. The Watch has its own setting.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("iCloud") {
                    Toggle("Sync with iCloud", isOn: $iCloudEnabled)
                    Text(CloudSync.statusText(enabled: iCloudEnabled, active: iCloudActive,
                                              error: iCloudError.isEmpty ? nil : iCloudError,
                                              signedIn: CloudSync.isSignedIn))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if iCloudEnabled != iCloudActive {
                        Text("Changing this takes effect the next time you open the app. A backup of this device's data is made first.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Apple Watch") {
                    Toggle("Also record on Apple Watch", isOn: $alsoRecordOnWatch)
                    Text("Starting a session on the iPhone also starts one on your Watch for heart rate. Afterwards the two are merged into one session.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if StravaConfig.isConfigured {
                    Section("Strava") {
                        if strava.isConnected {
                            LabeledContent("Connected", value: strava.athleteName ?? "Strava account")
                            Toggle("Upload automatically", isOn: $stravaAutoUpload)
                                .onChange(of: stravaAutoUpload) { _, on in
                                    // Only sessions from now on go up, not the whole history.
                                    if on { UserDefaults.standard.set(Date(), forKey: StravaSessionUpload.autoUploadSinceKey) }
                                }
                            Button("Disconnect from Strava", role: .destructive) {
                                Task { await strava.disconnect() }
                            }
                        } else {
                            Button("Connect to Strava") {
                                Task {
                                    do {
                                        try await strava.connect { url in
                                            try await webAuthenticationSession.authenticate(
                                                using: url, callbackURLScheme: StravaConfig.callbackScheme)
                                        }
                                        stravaMessage = nil
                                    } catch {
                                        stravaMessage = error.localizedDescription
                                    }
                                }
                            }
                        }
                        if let stravaMessage {
                            Text(stravaMessage).font(.footnote).foregroundStyle(.red)
                        }
                        Text(stravaAutoUpload && strava.isConnected
                             ? "Each new session is uploaded as a Nordic Ski activity when you finish, or the next time you open the app if there's no signal. Earlier sessions can be uploaded from their summary."
                             : "Upload a session from the top of its summary screen. The track is sent as a Nordic Ski activity.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    LabeledContent("Ski Jackson Trails", value: version)
                    Text("An independent app. It is not made, endorsed or supported by the Jackson Ski Touring Foundation. For official trail conditions and maps, see the JSTF.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Link(destination: AppLinks.jstfTrailMap) {
                        Label("Official JSTF trail map (PDF)", systemImage: "map")
                    }
                }

                Section("Support the trails") {
                    Text("The JSTF grooms and maintains the trails this app maps.")
                        .font(.footnote)
                    Link(destination: AppLinks.donateToJSTF) {
                        Label("Give to the Jackson Ski Touring Foundation", systemImage: "heart")
                    }
                }

                Section("Data and maps") {
                    Text("Trail locations and names © OpenStreetMap contributors, available under the Open Database License.")
                        .font(.footnote)
                    Link("OpenStreetMap copyright", destination: AppLinks.openStreetMapCopyright)
                    Text("Topographic map: USGS National Map (U.S. Geological Survey). Elevations: U.S. government data.")
                        .font(.footnote)
                    Link("USGS National Map", destination: AppLinks.usgsNationalMap)
                }

                Section("Privacy and support") {
                    Text("Your sessions, routes and season checklist stay on your devices. The app has no accounts and collects no data.")
                        .font(.footnote)
                    if let privacy = AppLinks.privacyPolicy { Link("Privacy policy", destination: privacy) }
                    if let support = AppLinks.support { Link("Support", destination: support) }
                    if let source = AppLinks.source { Link("Source code (MIT license)", destination: source) }
                }

                Section {
                    Text("Recorded distance, speed and heart rate are estimates for recreation and are not medical information.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
