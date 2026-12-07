import AppKit
import Security

/// Security fixes: huge timers, bad tenants, random bytes, keychain storage, token replies, and the Graph scope.
@MainActor
func testSecurity(_ run: SelfTestRun) {
    // A huge number is refused instead of crashing (and then crashing again at every launch).
    for text in ["1e300", "9999999999999999999", "99999999h", "1e10m"] {
        run.expect(EntryParser.parse(text) == nil, "\(text) is refused as a timer")
    }
    run.expect(EntryParser.parse("525600") != nil, "a year of minutes is still allowed")
    run.expect(formatCountdown(1e300) == formatCountdown(Double(366 * 86_400)) && formatCountdown(.nan) == "0:00",
               "formatting a saved huge or broken countdown doesn't crash")

    // A tenant with spaces or slashes is refused, and building sign-in URLs never crashes.
    run.expect(Office365Settings.isValidTenant("contoso.onmicrosoft.com") && Office365Settings.isValidTenant("common")
               && Office365Settings.isValidTenant("11111111-2222-3333-4444-555555555555"), "real tenants are valid")
    for bad in ["bad tenant", "evil.com/x", "../common", "a?b", ""] {
        run.expect(!Office365Settings.isValidTenant(bad), "\"\(bad)\" is not a valid tenant")
    }
    let odd = Office365Settings(clientID: "abc", tenant: "bad tenant")
    let url = odd.authorizeURL(pkce: PKCE(verifier: "v"), state: "s")
    run.expect(url.host == "login.microsoftonline.com", "sign-in always goes to Microsoft, got \(url)")
    _ = odd.tokenRequest(["grant_type": "refresh_token"])
    let suite = "AlarmTimerSelfTest-\(UUID().uuidString)"
    if let defaults = UserDefaults(suiteName: suite) {
        defaults.set("abc", forKey: "office365ClientID")
        defaults.set("bad tenant", forKey: "office365Tenant")
        run.expect(Office365Settings.load(from: defaults)?.tenant == "common", "a stored bad tenant falls back to common")
        defaults.removePersistentDomain(forName: suite)
    }

    // Random bytes that fail to generate are never used as a weak secret.
    run.expect(randomURLSafeString(byteCount: 16, source: { _, _ in errSecAllocate }) == nil, "failed randomness gives nothing")
    run.expect(randomURLSafeString(byteCount: 16)?.count == 22, "real randomness gives 16 bytes, base64url")

    // The Graph permission is the smallest that covers what the app reads.
    run.expect(Office365Settings.scopes.split(separator: " ").contains("Calendars.ReadBasic")
               && !Office365Settings.scopes.split(separator: " ").contains("Calendars.Read"), "asks only for Calendars.ReadBasic")

    // Token replies with an error status are refused even if the body looks fine.
    let body = Data(#"{"access_token":"AT","expires_in":3599,"token_type":"Bearer"}"#.utf8)
    func reply(_ status: Int) -> URLResponse {
        HTTPURLResponse(url: URL(string: "https://login.microsoftonline.com/x")!, statusCode: status, httpVersion: nil, headerFields: nil)!
    }
    run.expect((try? TokenResponse.parse(body, response: reply(200))) != nil, "a 200 token reply is used")
    run.expect((try? TokenResponse.parse(body, response: reply(500))) == nil, "a 500 token reply is refused")

    // The keychain item updates in place and reports failures.
    let keychain = Keychain(service: "AlarmTimerSelfTest-\(UUID().uuidString)")
    run.expect(keychain.set("one", for: "token"), "storing a token reports success")
    run.expect(keychain.set("two", for: "token") && keychain.string(for: "token") == "two", "storing again updates it")
    run.expect(keychain.set(nil, for: "token") && keychain.string(for: "token") == nil, "removing it works")
}
