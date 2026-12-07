import CryptoKit
import Foundation
import Security

/// Proof Key for Code Exchange (RFC 7636): lets a desktop app sign in without a client secret.
struct PKCE {
    let verifier: String
    var challenge: String { Self.challenge(for: verifier) }

    static func random() -> PKCE { PKCE(verifier: randomURLSafeString(byteCount: 32)) }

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

func randomURLSafeString(byteCount: Int) -> String {
    var bytes = [UInt8](repeating: 0, count: byteCount)
    _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
    return base64URL(Data(bytes))
}
