import Testing
import Foundation
@testable import JSTFTrails

struct StravaAPITests {
    @Test("the login address asks for upload permission and carries our redirect and state")
    func authorizeURL() throws {
        let url = StravaAPI.authorizeURL(clientID: "123", state: "abc")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        #expect(url.host == "www.strava.com")
        #expect(url.path == "/oauth/mobile/authorize")
        #expect(value("client_id") == "123")
        #expect(value("scope") == "activity:write")
        #expect(value("response_type") == "code")
        #expect(value("state") == "abc")
        #expect(value("redirect_uri") == StravaConfig.redirectURI)
    }

    @Test("a good callback gives the code")
    func goodCallback() throws {
        let url = URL(string: "skijacksontrails://localhost/strava?state=abc&code=xyz&scope=read,activity:write")!
        #expect(try StravaAPI.code(fromCallback: url, expectedState: "abc") == "xyz")
    }

    @Test("a callback that was refused, forged or missing the upload permission is rejected")
    func badCallbacks() {
        func code(_ query: String) -> StravaError? {
            let url = URL(string: "skijacksontrails://localhost/strava?\(query)")!
            do { _ = try StravaAPI.code(fromCallback: url, expectedState: "abc"); return nil }
            catch { return error as? StravaError }
        }
        #expect(code("error=access_denied&state=abc") == .denied)
        #expect(code("state=other&code=xyz&scope=activity:write") == .badResponse("state mismatch"))
        #expect(code("state=abc&scope=activity:write") == .badResponse("no code"))
        #expect(code("state=abc&code=xyz&scope=read") == .missingScope)
    }

    @Test("a token answer is read, and a refresh keeps the known name")
    func tokens() throws {
        let login = Data(#"{"access_token":"a1","refresh_token":"r1","expires_at":1700000000,"athlete":{"firstname":"Christian","lastname":"K"}}"#.utf8)
        let first = try StravaAPI.tokens(from: login)
        #expect(first.accessToken == "a1" && first.refreshToken == "r1")
        #expect(first.athleteName == "Christian K")
        #expect(first.expiresAt == Date(timeIntervalSince1970: 1_700_000_000))

        let refresh = Data(#"{"access_token":"a2","refresh_token":"r2","expires_at":1700021600}"#.utf8)
        #expect(try StravaAPI.tokens(from: refresh, keepingName: "Christian K").athleteName == "Christian K")
        #expect(throws: StravaError.self) { try StravaAPI.tokens(from: Data("{}".utf8)) }
    }

    @Test("a token is refreshed when it has expired or is about to")
    func needsRefresh() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        func tokens(expiringIn seconds: TimeInterval) -> StravaTokens {
            StravaTokens(accessToken: "a", refreshToken: "r", expiresAt: now.addingTimeInterval(seconds))
        }
        #expect(tokens(expiringIn: -10).needsRefresh(at: now))
        #expect(tokens(expiringIn: 60).needsRefresh(at: now))
        #expect(!tokens(expiringIn: 3600).needsRefresh(at: now))
    }

    @Test("the upload request is a multipart form with the file, the sport and the name")
    func uploadRequest() throws {
        let gpx = Data("<gpx/>".utf8)
        let request = StravaAPI.uploadRequest(accessToken: "tok", gpx: gpx, name: "Morning loop",
                                              description: "Trails: A", externalID: "abc", boundary: "BOUNDARY")
        #expect(request.url == StravaAPI.uploadsURL)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "multipart/form-data; boundary=BOUNDARY")
        let body = String(decoding: try #require(request.httpBody), as: UTF8.self)
        #expect(body.contains(#"name="sport_type"\#r\#n\#r\#nNordicSki"#))
        #expect(body.contains(#"name="data_type"\#r\#n\#r\#ngpx"#))
        #expect(body.contains(#"name="name"\#r\#n\#r\#nMorning loop"#))
        #expect(body.contains(#"name="external_id"\#r\#n\#r\#nabc"#))
        #expect(body.contains(#"filename="abc.gpx""#))
        #expect(body.contains("<gpx/>"))
        #expect(body.hasSuffix("--BOUNDARY--\r\n"))
    }

    @Test("an upload answer is read in each of its states")
    func uploadStatus() throws {
        let processing = try StravaAPI.uploadStatus(from: Data(#"{"id":7,"status":"Your activity is still being processed.","error":null,"activity_id":null}"#.utf8))
        #expect(processing.id == 7 && !processing.isFinished)
        let ready = try StravaAPI.uploadStatus(from: Data(#"{"id":7,"status":"Your activity is ready.","error":null,"activity_id":99}"#.utf8))
        #expect(ready.activityID == 99 && ready.isFinished)
        let failed = try StravaAPI.uploadStatus(from: Data(#"{"id":7,"status":"There was an error","error":"bad file","activity_id":null}"#.utf8))
        #expect(failed.error == "bad file" && failed.isFinished)
    }

    @Test("the existing activity is found in a duplicate message")
    func duplicate() {
        #expect(StravaAPI.duplicateActivityID(in: "abc.gpx duplicate of activity 21234316") == 21234316)
        #expect(StravaAPI.duplicateActivityID(in: "something else 55") == nil)
    }
}

@MainActor
final class MemoryTokenStore: StravaTokenStore {
    var tokens: StravaTokens?
    init(_ tokens: StravaTokens? = nil) { self.tokens = tokens }
    func load() -> StravaTokens? { tokens }
    func save(_ tokens: StravaTokens) { self.tokens = tokens }
    func clear() { tokens = nil }
}

/// Answers requests in order from a script, recording what was asked.
final class ScriptedHTTP: @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [(Int, String)]
    private(set) var requests: [URLRequest] = []

    init(_ replies: [(Int, String)]) { self.replies = replies }

    var http: StravaHTTP {
        { [self] request in
            lock.lock(); defer { lock.unlock() }
            requests.append(request)
            let reply = replies.isEmpty ? (500, "out of replies") : replies.removeFirst()
            return (Data(reply.1.utf8), reply.0)
        }
    }

    var urls: [String] { requests.map { $0.url?.absoluteString ?? "" } }
}

@MainActor
@Suite("Strava client")
struct StravaClientTests {
    private let fresh = StravaTokens(accessToken: "a", refreshToken: "r",
                                     expiresAt: Date().addingTimeInterval(3600), athleteName: "Christian K")

    private func client(_ script: ScriptedHTTP, tokens: StravaTokens? = nil, store: MemoryTokenStore? = nil) -> StravaClient {
        StravaClient(store: store ?? MemoryTokenStore(tokens), http: script.http, sleep: { _ in },
                     clientID: "123", clientSecret: "secret", tokenService: nil)
    }

    @Test("connecting trades the code for tokens and remembers them")
    func connect() async throws {
        let script = ScriptedHTTP([(200, #"{"access_token":"a","refresh_token":"r","expires_at":4102444800,"athlete":{"firstname":"Christian","lastname":"K"}}"#)])
        let store = MemoryTokenStore()
        let strava = client(script, store: store)
        try await strava.connect { url in
            let state = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "state" }!.value!
            return URL(string: "skijacksontrails://localhost/strava?state=\(state)&code=CODE&scope=activity:write")!
        }
        #expect(strava.isConnected)
        #expect(strava.athleteName == "Christian K")
        #expect(store.tokens?.refreshToken == "r")
        let body = String(decoding: script.requests[0].httpBody ?? Data(), as: UTF8.self)
        #expect(body.contains("code=CODE") && body.contains("grant_type=authorization_code"))
    }

    @Test("an upload waits for Strava to finish and returns the activity")
    func uploadWaits() async throws {
        let script = ScriptedHTTP([
            (201, #"{"id":5,"status":"Your activity is still being processed.","error":null,"activity_id":null}"#),
            (200, #"{"id":5,"status":"Your activity is still being processed.","error":null,"activity_id":null}"#),
            (200, #"{"id":5,"status":"Your activity is ready.","error":null,"activity_id":4242}"#),
        ])
        let id = try await client(script, tokens: fresh)
            .upload(gpx: Data("<gpx/>".utf8), name: "n", description: "d", externalID: "x")
        #expect(id == 4242)
        #expect(script.urls == [StravaAPI.uploadsURL.absoluteString,
                                StravaAPI.uploadsURL.absoluteString + "/5",
                                StravaAPI.uploadsURL.absoluteString + "/5"])
    }

    @Test("a duplicate is reported with the activity that already exists")
    func uploadDuplicate() async throws {
        let script = ScriptedHTTP([(201, #"{"id":5,"status":"There was an error processing your activity.","error":"x.gpx duplicate of activity 777","activity_id":null}"#)])
        await #expect(throws: StravaError.duplicate(activityID: 777)) {
            try await client(script, tokens: fresh).upload(gpx: Data(), name: "n", description: "d", externalID: "x")
        }
    }

    @Test("an expired token is refreshed first, and the new refresh token is saved")
    func refreshesFirst() async throws {
        let old = StravaTokens(accessToken: "old", refreshToken: "r1", expiresAt: Date().addingTimeInterval(-60))
        let script = ScriptedHTTP([
            (200, #"{"access_token":"new","refresh_token":"r2","expires_at":4102444800}"#),
            (201, #"{"id":1,"status":"ready","error":null,"activity_id":9}"#),
        ])
        let store = MemoryTokenStore(old)
        let id = try await client(script, store: store).upload(gpx: Data(), name: "n", description: "d", externalID: "x")
        #expect(id == 9)
        #expect(store.tokens?.refreshToken == "r2")
        #expect(script.requests[1].value(forHTTPHeaderField: "Authorization") == "Bearer new")
    }

    @Test("a 401 from Strava refreshes once and retries")
    func retriesOn401() async throws {
        let script = ScriptedHTTP([
            (401, #"{"message":"Authorization Error"}"#),
            (200, #"{"access_token":"new","refresh_token":"r2","expires_at":4102444800}"#),
            (201, #"{"id":1,"status":"ready","error":null,"activity_id":9}"#),
        ])
        let id = try await client(script, tokens: fresh).upload(gpx: Data(), name: "n", description: "d", externalID: "x")
        #expect(id == 9)
    }

    @Test("uploading without being connected asks to connect")
    func notConnected() async {
        await #expect(throws: StravaError.notConnected) {
            try await client(ScriptedHTTP([])).upload(gpx: Data(), name: "n", description: "d", externalID: "x")
        }
    }

    @Test("disconnecting forgets the account")
    func disconnect() async {
        let store = MemoryTokenStore(fresh)
        let strava = client(ScriptedHTTP([(200, "{}")]), store: store)
        await strava.disconnect()
        #expect(!strava.isConnected)
        #expect(store.tokens == nil)
    }
}

@MainActor
@Suite("Strava through the token service")
struct StravaTokenServiceTests {
    private let service = URL(string: "https://strava.example.workers.dev")!

    @Test("with a token service, login and refresh go there and never carry the secret")
    func usesService() async throws {
        let script = ScriptedHTTP([
            (200, #"{"access_token":"a","refresh_token":"r1","expires_at":1,"athlete":{"firstname":"C","lastname":"K"}}"#),
            (200, #"{"access_token":"b","refresh_token":"r2","expires_at":4102444800}"#),
            (201, #"{"id":1,"status":"ready","error":null,"activity_id":9}"#),
        ])
        let strava = StravaClient(store: MemoryTokenStore(), http: script.http, sleep: { _ in },
                                  clientID: "123", clientSecret: "", tokenService: service)
        try await strava.connect { url in
            let state = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "state" }!.value!
            return URL(string: "skijacksontrails://localhost/strava?state=\(state)&code=CODE&scope=activity:write")!
        }
        // The token from login has already expired (expires_at 1), so the upload refreshes first.
        _ = try await strava.upload(gpx: Data(), name: "n", description: "d", externalID: "x")

        #expect(script.urls[0] == "https://strava.example.workers.dev/token")
        #expect(script.urls[1] == "https://strava.example.workers.dev/refresh")
        let login = try #require(JSONSerialization.jsonObject(with: script.requests[0].httpBody ?? Data()) as? [String: String])
        #expect(login == ["code": "CODE"])
        let refresh = try #require(JSONSerialization.jsonObject(with: script.requests[1].httpBody ?? Data()) as? [String: String])
        #expect(refresh == ["refresh_token": "r1"])
        #expect(script.requests.allSatisfy { !String(decoding: $0.httpBody ?? Data(), as: UTF8.self).contains("client_secret") })
    }

    @Test("with neither a token service nor a secret, connecting is refused as not set up")
    func notConfigured() async {
        let strava = StravaClient(store: MemoryTokenStore(), http: ScriptedHTTP([]).http, sleep: { _ in },
                                  clientID: "123", clientSecret: "", tokenService: nil)
        await #expect(throws: StravaError.notConfigured) {
            try await strava.connect { $0 }
        }
    }
}

struct StravaAutoUploadTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    @Test("a fresh iPhone recording waits for the Watch's copy")
    func freshPhoneRecordingWaits() {
        #expect(StravaSessionUpload.waitsForWatchCopy(
            lastPointAt: now.addingTimeInterval(-60), hasHeartRate: false, watchMayRecord: true, now: now))
    }

    @Test("it goes up once the wait is over, or right away with no Watch or with heart rate")
    func noWait() {
        let old = now.addingTimeInterval(-StravaSessionUpload.watchCopyWait - 1)
        #expect(!StravaSessionUpload.waitsForWatchCopy(lastPointAt: old, hasHeartRate: false, watchMayRecord: true, now: now))
        let fresh = now.addingTimeInterval(-60)
        #expect(!StravaSessionUpload.waitsForWatchCopy(lastPointAt: fresh, hasHeartRate: false, watchMayRecord: false, now: now))
        #expect(!StravaSessionUpload.waitsForWatchCopy(lastPointAt: fresh, hasHeartRate: true, watchMayRecord: true, now: now))
    }
}
