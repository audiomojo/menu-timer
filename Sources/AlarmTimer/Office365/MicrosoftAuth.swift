import AppKit
import AuthenticationServices

enum Office365Error: LocalizedError {
    case notConfigured, notSignedIn, cancelled
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Office 365 isn't set up yet."
        case .notSignedIn: "Not signed in to Office 365."
        case .cancelled: "Sign-in was cancelled."
        case .server(let message): message
        }
    }
}

/// The token endpoint's reply: tokens on success, or an error and description.
struct TokenResponse: Decodable {
    let accessToken: String
    let expiresIn: TimeInterval
    let refreshToken: String?
    let idToken: String?

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token", expiresIn = "expires_in", refreshToken = "refresh_token", idToken = "id_token"
    }
    private struct Failure: Decodable { let error: String; let error_description: String? }

    /// Decodes a reply, throwing the server's message for errors. `invalidGrant` is true when the
    /// refresh token is no longer accepted and the user has to sign in again.
    /// Like `parse(_:)`, but a reply whose HTTP status isn't a success is never used, whatever its body says.
    static func parse(_ data: Data, response: URLResponse) throws -> TokenResponse {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            _ = try parse(data)   // throws the server's message when there is one
            throw Office365Error.server("Microsoft sign-in replied with an error (HTTP \(status)).")
        }
        return try parse(data)
    }

    static func parse(_ data: Data) throws -> TokenResponse {
        if let tokens = try? JSONDecoder().decode(TokenResponse.self, from: data) { return tokens }
        if let failure = try? JSONDecoder().decode(Failure.self, from: data) {
            throw TokenError(code: failure.error, message: failure.error_description ?? failure.error)
        }
        throw Office365Error.server("Unexpected reply from Microsoft sign-in.")
    }

    struct TokenError: LocalizedError {
        let code: String
        let message: String
        var invalidGrant: Bool { code == "invalid_grant" || code == "interaction_required" }
        var errorDescription: String? { message.components(separatedBy: "\r\n").first ?? message }
    }

    /// The signed-in account's name from the ID token (only used for display, so not verified).
    static func username(fromIDToken token: String) -> String? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var payload = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload),
              let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return claims["preferred_username"] as? String ?? claims["email"] as? String ?? claims["name"] as? String
    }
}

/// Signs in to Microsoft with the browser (authorization code + PKCE) and hands out fresh access tokens.
@MainActor
final class MicrosoftAuth: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let defaults: UserDefaults
    private let keychain: Keychain
    private let refreshTokenAccount = "refreshToken"
    private let usernameKey = "office365Username"
    private var accessToken: (value: String, expires: Date)?
    /// Kept alive while the sign-in window is open.
    private var session: ASWebAuthenticationSession?

    init(defaults: UserDefaults = .standard, keychain: Keychain = Keychain(service: "local.alarmtimer.office365")) {
        self.defaults = defaults
        self.keychain = keychain
    }

    var settings: Office365Settings? { Office365Settings.load(from: defaults) }
    var isSignedIn: Bool { keychain.string(for: refreshTokenAccount) != nil }
    var username: String? { defaults.string(forKey: usernameKey) }

    func signIn() async throws {
        guard let settings else { throw Office365Error.notConfigured }
        guard let pkce = PKCE.random(), let state = randomURLSafeString(byteCount: 16) else {
            throw Office365Error.server("Couldn't create a secure sign-in request. Try again.")
        }
        let callback = try await openSignInWindow(settings.authorizeURL(pkce: pkce, state: state))

        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let error = value("error") { throw Office365Error.server(value("error_description") ?? error) }
        guard value("state") == state, let code = value("code") else {
            throw Office365Error.server("Unexpected reply from Microsoft sign-in.")
        }
        try await redeem(["grant_type": "authorization_code", "code": code,
                          "redirect_uri": Office365Settings.redirectURI, "code_verifier": pkce.verifier], settings)
    }

    /// A token good for at least another minute, refreshing it when needed.
    func validAccessToken() async throws -> String {
        if let token = accessToken, token.expires > Date().addingTimeInterval(60) { return token.value }
        guard let settings else { throw Office365Error.notConfigured }
        guard let refreshToken = keychain.string(for: refreshTokenAccount) else { throw Office365Error.notSignedIn }
        do {
            try await redeem(["grant_type": "refresh_token", "refresh_token": refreshToken], settings)
        } catch let error as TokenResponse.TokenError where error.invalidGrant {
            signOut()
            throw Office365Error.notSignedIn
        }
        guard let token = accessToken else { throw Office365Error.notSignedIn }
        return token.value
    }

    /// Forgets the cached access token (e.g. after Graph rejects it) so the next call refreshes.
    func discardAccessToken() { accessToken = nil }

    func signOut() {
        accessToken = nil
        keychain.set(nil, for: refreshTokenAccount)
        defaults.removeObject(forKey: usernameKey)
    }

    private func redeem(_ parameters: [String: String], _ settings: Office365Settings) async throws {
        let (data, response) = try await URLSession.shared.data(for: settings.tokenRequest(parameters))
        let tokens = try TokenResponse.parse(data, response: response)
        accessToken = (tokens.accessToken, Date().addingTimeInterval(tokens.expiresIn))
        if let refreshToken = tokens.refreshToken { keychain.set(refreshToken, for: refreshTokenAccount) }
        if let name = tokens.idToken.flatMap(TokenResponse.username(fromIDToken:)) { defaults.set(name, forKey: usernameKey) }
    }

    private func openSignInWindow(_ url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: Office365Settings.callbackScheme) { callback, error in
                if let callback {
                    continuation.resume(returning: callback)
                } else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                    continuation.resume(throwing: Office365Error.cancelled)
                } else {
                    continuation.resume(throwing: error ?? Office365Error.cancelled)
                }
            }
            session.presentationContextProvider = self
            self.session = session
            session.start()
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated { NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor() }
    }
}
