import Foundation
import Observation
import Security

/// Where the Strava tokens are kept between launches.
protocol StravaTokenStore {
    func load() -> StravaTokens?
    func save(_ tokens: StravaTokens)
    func clear()
}

/// Keeps the tokens in the iPhone's Keychain, not in plain app storage.
struct KeychainTokenStore: StravaTokenStore {
    private let service = "com.kleinc.JSTFTrails.strava"
    private let account = "tokens"

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func load() -> StravaTokens? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(StravaTokens.self, from: data)
    }

    func save(_ tokens: StravaTokens) {
        guard let data = try? JSONEncoder().encode(tokens) else { return }
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    func clear() { SecItemDelete(query as CFDictionary) }
}

/// Sends a request and returns the body and HTTP status (a stand-in in tests).
typealias StravaHTTP = @Sendable (URLRequest) async throws -> (Data, Int)

/// Connects to a Strava account and uploads sessions to it.
@MainActor
@Observable
final class StravaClient {
    static let shared = StravaClient()

    /// The connected account's tokens, or nil when not connected.
    private(set) var tokens: StravaTokens?
    var isConnected: Bool { tokens != nil }
    var athleteName: String? { tokens?.athleteName }

    @ObservationIgnored private let store: StravaTokenStore
    @ObservationIgnored private let http: StravaHTTP
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private let clientID: String
    @ObservationIgnored private let clientSecret: String
    /// The token service holding the secret; when nil, the secret above is used directly (development only).
    @ObservationIgnored private let tokenService: URL?

    init(
        store: StravaTokenStore = KeychainTokenStore(),
        http: @escaping StravaHTTP = { request in
            let (data, response) = try await URLSession.shared.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        clientID: String = StravaConfig.clientID,
        clientSecret: String = StravaConfig.clientSecret,
        tokenService: URL? = StravaConfig.tokenServiceURL
    ) {
        self.store = store
        self.http = http
        self.sleep = sleep
        self.clientID = clientID
        self.clientSecret = clientSecret
        self.tokenService = tokenService
        tokens = store.load()
    }

    // MARK: - Connecting

    /// Logs in to Strava. `authenticate` opens the address in a browser sheet and returns the address
    /// Strava sends it back to (the view supplies it, from `WebAuthenticationSession`).
    func connect(authenticate: (URL) async throws -> URL) async throws {
        guard !clientID.isEmpty, tokenService != nil || !clientSecret.isEmpty else { throw StravaError.notConfigured }
        let state = UUID().uuidString
        let callback = try await authenticate(StravaAPI.authorizeURL(clientID: clientID, state: state))
        let code = try StravaAPI.code(fromCallback: callback, expectedState: state)
        let request = tokenService.map { StravaAPI.serviceTokenRequest(service: $0, code: code) }
            ?? StravaAPI.tokenRequest(code: code, clientID: clientID, clientSecret: clientSecret)
        let (data, status) = try await http(request)
        try check(status, data)
        let newTokens = try StravaAPI.tokens(from: data)
        store.save(newTokens)
        tokens = newTokens
    }

    /// Forgets the account on this phone and tells Strava to revoke the app's access.
    func disconnect() async {
        let old = tokens
        store.clear()
        tokens = nil
        if let old { _ = try? await http(StravaAPI.deauthorizeRequest(accessToken: old.accessToken)) }
    }

    // MARK: - Uploading

    /// Uploads a GPX track as a Nordic Ski activity and waits for Strava to process it. Returns the
    /// new activity's id. Throws `.duplicate` when Strava already has it.
    func upload(gpx: Data, name: String, description: String, externalID: String) async throws -> Int {
        var (data, status) = try await authorized { token in
            StravaAPI.uploadRequest(accessToken: token, gpx: gpx, name: name,
                                    description: description, externalID: externalID)
        }
        try check(status, data)
        var upload = try StravaAPI.uploadStatus(from: data)

        // Strava processes the file in a moment; ask again until it's done.
        var checks = 0
        while !upload.isFinished {
            guard checks < 30 else { throw StravaError.timedOut }
            checks += 1
            try await sleep(.seconds(1))
            (data, status) = try await authorized { token in
                StravaAPI.statusRequest(accessToken: token, uploadID: upload.id)
            }
            try check(status, data)
            upload = try StravaAPI.uploadStatus(from: data)
        }
        if let message = upload.error {
            if let existing = StravaAPI.duplicateActivityID(in: message) { throw StravaError.duplicate(activityID: existing) }
            if message.localizedCaseInsensitiveContains("duplicate") { throw StravaError.duplicate(activityID: nil) }
            throw StravaError.uploadFailed(message)
        }
        guard let id = upload.activityID else { throw StravaError.badResponse("no activity id") }
        return id
    }

    // MARK: - Tokens

    /// Sends a request with a valid token, refreshing it first if it's about to expire, and once more
    /// if Strava says it has expired anyway.
    private func authorized(_ makeRequest: (String) -> URLRequest) async throws -> (Data, Int) {
        guard var current = tokens else { throw StravaError.notConnected }
        if current.needsRefresh() { current = try await refresh(current) }
        var (data, status) = try await http(makeRequest(current.accessToken))
        if status == 401 {
            current = try await refresh(current)
            (data, status) = try await http(makeRequest(current.accessToken))
        }
        return (data, status)
    }

    private func refresh(_ old: StravaTokens) async throws -> StravaTokens {
        let request = tokenService.map { StravaAPI.serviceRefreshRequest(service: $0, refreshToken: old.refreshToken) }
            ?? StravaAPI.refreshRequest(refreshToken: old.refreshToken, clientID: clientID, clientSecret: clientSecret)
        let (data, status) = try await http(request)
        guard status == 200 else {
            // Strava no longer accepts this login (revoked, or the app was removed): start over.
            if status == 400 || status == 401 { store.clear(); tokens = nil }
            throw StravaError.notConnected
        }
        // Each refresh replaces the refresh token; the old one stops working, so save the new one.
        let fresh = try StravaAPI.tokens(from: data, keepingName: old.athleteName)
        store.save(fresh)
        tokens = fresh
        return fresh
    }

    private func check(_ status: Int, _ data: Data) throws {
        guard !(200..<300).contains(status) else { return }
        // A rejected duplicate can come back as an error status with the explanation in the body.
        let message = String(decoding: data, as: UTF8.self)
        if let existing = StravaAPI.duplicateActivityID(in: message) { throw StravaError.duplicate(activityID: existing) }
        throw StravaError.http(status, String(message.prefix(200)))
    }
}
