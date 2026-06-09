import Foundation
import PigeonAuth

/// What PigeonSync needs from the auth subsystem: a fresh access token
/// for a given account email, refreshing if needed.
public protocol AccessTokenProvider: Sendable {
    func accessToken(forEmail email: String) async throws -> String
}

/// PigeonAuth's `AuthCoordinator` already exposes the right method;
/// this extension makes it conform without modifying PigeonAuth.
extension AuthCoordinator: AccessTokenProvider {}
