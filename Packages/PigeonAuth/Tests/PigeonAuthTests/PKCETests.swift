import XCTest
import CryptoKit
@testable import PigeonAuth

final class PKCETests: XCTestCase {
    func test_generate_producesVerifierWithLegalLengthAndAlphabet() {
        let pair = PKCE.generate()
        XCTAssertGreaterThanOrEqual(pair.verifier.count, 43)
        XCTAssertLessThanOrEqual(pair.verifier.count, 128)
        let legal = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        XCTAssertTrue(pair.verifier.unicodeScalars.allSatisfy { legal.contains($0) },
                      "Verifier contains characters outside RFC 7636 alphabet")
    }

    func test_generate_producesChallengeAsBase64URL_SHA256OfVerifier() {
        let pair = PKCE.generate()
        let data = Data(pair.verifier.utf8)
        let hash = SHA256.hash(data: data)
        let expected = Data(hash).base64URLEncodedString()
        XCTAssertEqual(pair.challenge, expected)
    }

    func test_generate_isRandom() {
        // 100 generations should produce 100 distinct verifiers with overwhelming probability.
        let pairs = (0..<100).map { _ in PKCE.generate() }
        let distinct = Set(pairs.map(\.verifier))
        XCTAssertEqual(distinct.count, 100)
    }

    func test_challengeMethod_isS256() {
        XCTAssertEqual(PKCE.challengeMethod, "S256")
    }

    func test_base64URLEncodedString_dropsPaddingAndReplacesChars() {
        // Verify the base64url helper used internally.
        let raw = Data([0xff, 0xfe, 0xfd, 0x00])  // would produce '/' and '+' in regular base64
        let encoded = raw.base64URLEncodedString()
        XCTAssertFalse(encoded.contains("="))
        XCTAssertFalse(encoded.contains("/"))
        XCTAssertFalse(encoded.contains("+"))
    }
}
