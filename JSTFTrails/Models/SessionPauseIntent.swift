import AppIntents

/// The Pause / Resume button on the Live Activity. This file is compiled into both the app and the
/// Live Activity extension: the extension draws the button, and because this is a
/// `LiveActivityIntent` the system runs `perform()` inside the **app**, where the session lives.
struct ToggleSessionPauseIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause or Resume Session"
    static let description = IntentDescription("Pauses the ski session, or resumes it if it is paused.")

    func perform() async throws -> some IntentResult {
        await SessionControl.toggle()
        return .result()
    }
}

/// How the intent reaches the running session. The app sets `handler` at launch; in the extension
/// it stays nil (the extension never runs `perform()` itself).
enum SessionControl {
    @MainActor static var handler: (@MainActor () -> Void)?

    @MainActor static func toggle() { handler?() }
}
