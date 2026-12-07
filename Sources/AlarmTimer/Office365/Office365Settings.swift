import Foundation

/// The user's Microsoft Entra app registration, and the sign-in endpoints built from it.
/// See docs/office365-setup.md for how to create the registration.
struct Office365Settings: Equatable {
    /// Application (client) ID of the app registration.
    var clientID: String
    /// "common" (work and personal accounts), "organizations" (work only), or a tenant ID or domain.
    var tenant: String

    static let redirectURI = "alarmtimer://auth"
    static let callbackScheme = "alarmtimer"
    /// offline_access is what returns a refresh token, so the user stays signed in.
    /// Calendars.ReadBasic covers everything the app reads (subject, start, all-day, cancelled, response)
    /// without access to meeting bodies or attachments.
    static let scopes = "openid profile offline_access Calendars.ReadBasic"
    static let defaultTenant = "common"

    private static let clientIDKey = "office365ClientID"
    private static let tenantKey = "office365Tenant"

    static func load(from defaults: UserDefaults = .standard) -> Office365Settings? {
        guard let clientID = defaults.string(forKey: clientIDKey), !clientID.isEmpty else { return nil }
        let tenant = defaults.string(forKey: tenantKey).flatMap { isValidTenant($0) ? $0 : nil } ?? defaultTenant
        return Office365Settings(clientID: clientID, tenant: tenant)
    }

    func save(in defaults: UserDefaults = .standard) {
        defaults.set(clientID, forKey: Self.clientIDKey)
        defaults.set(tenant, forKey: Self.tenantKey)
    }

    /// "common", "organizations", "consumers", a tenant ID or a domain: letters, digits, dots and hyphens.
    static func isValidTenant(_ tenant: String) -> Bool {
        tenant.wholeMatch(of: #/[A-Za-z0-9](?:[A-Za-z0-9.-]{0,252}[A-Za-z0-9])?/#) != nil && !tenant.contains("..")
    }

    /// Always login.microsoftonline.com; a tenant that isn't valid falls back to "common" rather than crashing.
    private func endpoint(_ name: String) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "login.microsoftonline.com"
        components.path = "/\(Self.isValidTenant(tenant) ? tenant : Self.defaultTenant)/oauth2/v2.0/\(name)"
        return components.url!
    }

    func authorizeURL(pkce: PKCE, state: String) -> URL {
        var components = URLComponents(url: endpoint("authorize"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "response_mode", value: "query"),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        return components.url!
    }

    /// A token request (code redemption or refresh) with the shared fields filled in.
    func tokenRequest(_ parameters: [String: String]) -> URLRequest {
        let fields = parameters.merging(["client_id": clientID, "scope": Self.scopes]) { own, _ in own }
        var request = URLRequest(url: endpoint("token"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(formEncode(fields).utf8)
        return request
    }
}

func formEncode(_ fields: [String: String]) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return fields.sorted { $0.key < $1.key }
        .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0.value)" }
        .joined(separator: "&")
}
