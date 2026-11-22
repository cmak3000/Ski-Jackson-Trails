import SwiftUI
import SwiftData
import AuthenticationServices

/// "Upload to Strava" for a session: logs in the first time, uploads the track as a Nordic Ski
/// activity, and afterwards offers a link to it.
struct StravaUploadButton: View {
    let session: Session
    let gpx: SessionGPXFile?
    let trailNames: [String]

    @Environment(\.modelContext) private var modelContext
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var strava = StravaClient.shared
    @State private var working: String?
    @State private var errorMessage: String?

    var body: some View {
        if StravaConfig.isConfigured, let gpx {
            VStack(spacing: 8) {
                if let id = session.stravaActivityID {
                    Link(destination: StravaAPI.activityURL(id)) {
                        Label("View on Strava", systemImage: "arrow.up.forward.app")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        Task { await upload(gpx) }
                    } label: {
                        if let working {
                            HStack { ProgressView(); Text(working) }.frame(maxWidth: .infinity)
                        } else {
                            Label("Upload to Strava", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .disabled(working != nil)
                }
                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal)
        }
    }

    private func upload(_ gpx: SessionGPXFile) async {
        errorMessage = nil
        do {
            if !strava.isConnected {
                working = "Connecting to Strava…"
                try await strava.connect { url in
                    try await webAuthenticationSession.authenticate(
                        using: url, callbackURLScheme: StravaConfig.callbackScheme)
                }
            }
            working = "Uploading…"
            let name = session.customName ?? "Ski session"
            var description = "Recorded with Ski Jackson Trails."
            if !trailNames.isEmpty { description = "Trails: \(trailNames.joined(separator: ", ")). " + description }
            let id = try await strava.upload(
                gpx: Data(gpx.xml.utf8), name: name, description: description,
                externalID: session.id.uuidString)
            session.stravaActivityID = id
            try? modelContext.save()
        } catch StravaError.duplicate(let existing) {
            // Already there (uploaded before, or from the GPX file): just link to it.
            if let existing {
                session.stravaActivityID = existing
                try? modelContext.save()
            } else {
                errorMessage = StravaError.duplicate(activityID: nil).errorDescription
            }
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        working = nil
    }
}
