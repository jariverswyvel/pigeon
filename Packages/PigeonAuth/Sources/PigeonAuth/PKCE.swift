import Foundation
import CryptoKit

/// Proof Key for Code Exchange (RFC 7636) generator.
/// Pigeon always uses S256 challenge method.
public enum PKCE {
    public struct Pair: Sendable {
        public let verifier: String
        public let challenge: String
    }

    public static let challengeMethod = "S256"

    /// Generate a fresh verifier/challenge pair.
    /// Verifier is 64 random bytes encoded as base64url (yields 86 chars,
    /// well within RFC 7636's 43–128 range).
    public static func generate() -> Pair {
        var bytes = Data(count: 64)
        let result = bytes.withUnsafeMutableBytes {
            SecRandomCopyBytes(kSecRandomDefault, 64, $0.baseAddress!)
        }
        precondition(result == errSecSuccess, "SecRandomCopyBytes failed")
        let verifier = bytes.base64URLEncodedString()
        let hash = SHA256.hash(data: Data(verifier.utf8))
        let challenge = Data(hash).base64URLEncodedString()
        return Pair(verifier: verifier, challenge: challenge)
    }
}

extension Data {
    /// Base64URL without padding, per RFC 4648 §5.
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
