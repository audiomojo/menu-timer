import CryptoKit
import Foundation
import Security

/// Proof Key for Code Exchange (RFC 7636): lets a desktop app sign in without a client secret.
struct PKCE {
    let verifier: String
    var challenge: String { Self.challenge(for: verifier) }

    /// Nil if the system couldn't produce random bytes; sign-in then stops rather than use a weak secret.
    static func random() -> PKCE? { randomURLSafeString(byteCount: 32).map { PKCE(verifier: $0) } }

    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }
}

func base64URL(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

/// `byteCount` secure random bytes, base64url-encoded, or nil if the system couldn't produce them.
func randomURLSafeString(byteCount: Int,
                         source: (Int, UnsafeMutableRawPointer) -> OSStatus = { SecRandomCopyBytes(kSecRandomDefault, $0, $1) })
    -> String? {
    var bytes = [UInt8](repeating: 0, count: byteCount)
    let status = bytes.withUnsafeMutableBytes { source(byteCount, $0.baseAddress!) }
    guard status == errSecSuccess else { return nil }
    return base64URL(Data(bytes))
}
