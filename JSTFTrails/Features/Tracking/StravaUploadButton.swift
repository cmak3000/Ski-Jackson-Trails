import SwiftUI
import SwiftData

/// "Upload to Strava" for a session, shown once a Strava account is connected (About → Strava).
/// Uploads the track as a Nordic Ski activity, and afterwards links to it.
struct StravaUploadButton: View {
    let session: Session

    @Environment(\.modelContext) private var modelContext
    @State private var strava = StravaClient.shared
    @State private var uploading = false
    @State private var errorMessage: String?

    var body: some View {
        if let id = session.stravaActivityID {
            Link(destination: StravaAPI.activityURL(id)) {
                Label("View on Strava", systemImage: "arrow.up.forward.app")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(.orange)
            .padding(.horizontal)
        } else if strava.isConnected, session.trackPoints.count >= 2 {
            VStack(spacing: 8) {
                Button {
                    Task { await upload() }
                } label: {
                    if uploading {
                        HStack { ProgressView(); Text("Uploading…") }.frame(maxWidth: .infinity)
                    } else {
                        Label("Upload to Strava", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(uploading)
                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal)
        }
    }

    private func upload() async {
        errorMessage = nil
        uploading = true
        do {
            try await StravaSessionUpload.upload(session, in: modelContext)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        uploading = false
    }
}
