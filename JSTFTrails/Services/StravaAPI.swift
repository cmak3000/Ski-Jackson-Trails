import Foundation

/// Settings for the Strava connection, from the build settings through Info.plist.
///
/// The two login steps that need the app's Client Secret (trading the login code for tokens, and refreshing
/// them) go through a small token service (`server/strava-token-worker.js`) that holds the secret, so it never
/// ships inside the app. For development only, a secret in the git-ignored `Config/Secrets.xcconfig` can be used
/// instead. Without a Client ID and one of the two, the Strava features stay hidden.
enum StravaConfig {
    static var clientID: String { value(for: "StravaClientID") }
    static var clientSecret: String { value(for: "StravaClientSecret") }

    /// The token service's base address, built from its host name.
    static var tokenServiceURL: URL? {
        let host = value(for: "StravaTokenServiceHost")
        return host.isEmpty ? nil : URL(string: "https://\(host)")
    }

    static var isConfigured: Bool { !clientID.isEmpty && (tokenServiceURL != nil || !clientSecret.isEmpty) }

    /// Where Strava sends the browser back after the user approves (the app catches this scheme).
    static let callbackScheme = "skijacksontrails"
    static let redirectURI = "skijacksontrails://localhost/strava"
    /// Only what uploading needs.
    static let scope = "activity:write"
    /// Strava's name for cross-country skiing.
    static let sportType = "NordicSki"

    private static func value(for key: String) -> String {
        let raw = (Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // An unexpanded build setting ("$(STRAVA_CLIENT_ID)") means it was not provided.
        return raw.hasPrefix("$(") ? "" : raw
    }
}

/// What can go wrong talking to Strava, in words for the user.
enum StravaError: LocalizedError, Equatable {
    case notConfigured
    case cancelled
    case denied
    case missingScope
    case notConnected
    case badResponse(String)
    case http(Int, String)
    case uploadFailed(String)
    /// Strava already has this activity (its id, when the message gave one).
    case duplicate(activityID: Int?)
    case timedOut

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Strava isn't set up in this build of the app."
        case .cancelled: return "The Strava login was cancelled."
        case .denied: return "Strava access was not granted."
        case .missingScope: return "Strava didn't allow uploading activities. Connect again and keep \"Upload your activities\" ticked."
        case .notConnected: return "Connect to Strava first."
        case .badResponse(let detail): return "Strava sent an answer the app couldn't read (\(detail))."
        case .http(let code, let message): return "Strava said no (\(code)): \(message)"
        case .uploadFailed(let message): return "Strava couldn't process the activity: \(message)"
        case .duplicate: return "This activity is already on Strava."
        case .timedOut: return "Strava is taking too long to process the activity. Check your Strava feed in a minute."
        }
    }
}

/// The login tokens for one Strava account.
struct StravaTokens: Codable, Equatable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var athleteName: String?

    /// True when the access token has expired or is about to (it only lives six hours).
    func needsRefresh(at now: Date = Date(), margin: TimeInterval = 300) -> Bool {
        expiresAt.timeIntervalSince(now) < margin
    }
}

/// How far an upload has got on Strava's side.
struct StravaUploadStatus: Equatable {
    var id: Int
    var status: String
    var error: String?
    var activityID: Int?

    var isFinished: Bool { error != nil || activityID != nil }
}

/// The pure parts of the Strava API: building URLs and requests and reading answers.
enum StravaAPI {
    static let authorizeBase = "https://www.strava.com/oauth/mobile/authorize"
    static let tokenURL = URL(string: "https://www.strava.com/oauth/token")!
    static let deauthorizeURL = URL(string: "https://www.strava.com/oauth/deauthorize")!
    static let uploadsURL = URL(string: "https://www.strava.com/api/v3/uploads")!

    static func activityURL(_ id: Int) -> URL { URL(string: "https://www.strava.com/activities/\(id)")! }

    // MARK: Login

    static func authorizeURL(clientID: String, state: String) -> URL {
        var components = URLComponents(string: authorizeBase)!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: StravaConfig.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: StravaConfig.scope),
            URLQueryItem(name: "approval_prompt", value: "auto"),
            URLQueryItem(name: "state", value: state),
        ]
        return components.url!
    }

    /// The one-time code from the address Strava sent the browser back to. Fails if the user said no,
    /// the `state` doesn't match what we sent, or the user unticked the upload permission.
    static func code(fromCallback url: URL, expectedState: String) throws -> String {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if value("error") != nil { throw StravaError.denied }
        guard value("state") == expectedState else { throw StravaError.badResponse("state mismatch") }
        guard let code = value("code"), !code.isEmpty else { throw StravaError.badResponse("no code") }
        let granted = (value("scope") ?? "").split(whereSeparator: { $0 == "," || $0 == " " })
        guard granted.contains("activity:write") else { throw StravaError.missingScope }
        return code
    }

    static func tokenRequest(code: String, clientID: String, clientSecret: String) -> URLRequest {
        formRequest(tokenURL, [
            "client_id": clientID, "client_secret": clientSecret,
            "code": code, "grant_type": "authorization_code",
        ])
    }

    static func refreshRequest(refreshToken: String, clientID: String, clientSecret: String) -> URLRequest {
        formRequest(tokenURL, [
            "client_id": clientID, "client_secret": clientSecret,
            "grant_type": "refresh_token", "refresh_token": refreshToken,
        ])
    }

    /// Asks the token service to trade the code for tokens (it adds the secret).
    static func serviceTokenRequest(service: URL, code: String) -> URLRequest {
        jsonRequest(service.appending(path: "token"), ["code": code])
    }

    /// Asks the token service to refresh the tokens (it adds the secret).
    static func serviceRefreshRequest(service: URL, refreshToken: String) -> URLRequest {
        jsonRequest(service.appending(path: "refresh"), ["refresh_token": refreshToken])
    }

    static func deauthorizeRequest(accessToken: String) -> URLRequest {
        formRequest(deauthorizeURL, ["access_token": accessToken])
    }

    /// Reads a token answer. A refresh answer has no athlete, so the name already known is kept.
    static func tokens(from data: Data, keepingName name: String? = nil) throws -> StravaTokens {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = json["access_token"] as? String,
              let refresh = json["refresh_token"] as? String,
              let expires = json["expires_at"] as? Double
        else { throw StravaError.badResponse("token answer") }
        let athlete = json["athlete"] as? [String: Any]
        let fullName = [athlete?["firstname"], athlete?["lastname"]]
            .compactMap { $0 as? String }.joined(separator: " ")
        return StravaTokens(accessToken: access, refreshToken: refresh,
                            expiresAt: Date(timeIntervalSince1970: expires),
                            athleteName: fullName.isEmpty ? name : fullName)
    }

    // MARK: Upload

    static func uploadRequest(accessToken: String, gpx: Data, name: String, description: String,
                              externalID: String, boundary: String = UUID().uuidString) -> URLRequest {
        var request = URLRequest(url: uploadsURL)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = multipartBody(
            fields: [
                "data_type": "gpx", "sport_type": StravaConfig.sportType,
                "name": name, "description": description, "external_id": externalID,
            ],
            fileField: "file", filename: "\(externalID).gpx", mimeType: "application/gpx+xml",
            fileData: gpx, boundary: boundary)
        return request
    }

    static func statusRequest(accessToken: String, uploadID: Int) -> URLRequest {
        var request = URLRequest(url: uploadsURL.appending(path: String(uploadID)))
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    static func multipartBody(fields: [String: String], fileField: String, filename: String,
                              mimeType: String, fileData: Data, boundary: String) -> Data {
        var body = Data()
        func add(_ text: String) { body.append(Data(text.utf8)) }
        for (key, value) in fields.sorted(by: { $0.key < $1.key }) {
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(key)\"\r\n\r\n\(value)\r\n")
        }
        add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(fileField)\"; filename=\"\(filename)\"\r\n")
        add("Content-Type: \(mimeType)\r\n\r\n")
        body.append(fileData)
        add("\r\n--\(boundary)--\r\n")
        return body
    }

    /// Reads an upload answer (both the first reply and each status check have this shape).
    static func uploadStatus(from data: Data) throws -> StravaUploadStatus {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = (json["id"] as? Int) ?? (json["id_str"] as? String).flatMap(Int.init)
        else { throw StravaError.badResponse("upload answer") }
        return StravaUploadStatus(
            id: id, status: json["status"] as? String ?? "",
            error: (json["error"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            activityID: json["activity_id"] as? Int)
    }

    /// "x.gpx duplicate of activity 21234316" → 21234316.
    static func duplicateActivityID(in message: String) -> Int? {
        guard message.localizedCaseInsensitiveContains("duplicate") else { return nil }
        return message.split(whereSeparator: { !$0.isNumber }).last.flatMap { Int($0) }
    }

    // MARK: -

    private static func jsonRequest(_ url: URL, _ fields: [String: String]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
        return request
    }

    private static func formRequest(_ url: URL, _ fields: [String: String]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        request.httpBody = Data(fields.sorted(by: { $0.key < $1.key }).map { key, value in
            "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
        }.joined(separator: "&").utf8)
        return request
    }
}
