import Foundation

public enum YotoAPIError: Error, Sendable, Equatable {
    case notSignedIn
    /// The refresh token was rejected: the user must sign in again.
    case sessionExpired
    case stateMismatch
    case missingAuthorizationCode
    case authorizationDenied(code: String, description: String?)
    case missingRefreshToken
    case invalidResponse
    case http(status: Int, body: String)
    case keychain(OSStatus)
    /// Yoto did not finish transcoding an upload in time.
    case transcodingTimedOut
    /// Creating a card succeeded but the response did not say which card.
    case missingCardID
}
