import Foundation

public struct TokenSet: Codable, Sendable, Equatable {
    public var accessToken: String
    public var refreshToken: String?
    public var expiresAt: Date
    /// Scopes the app asked for when this session was created.
    public var requestedScopes: [String]
    /// Scopes the server reported as granted, when it said so.
    public var grantedScopes: [String]?

    public init(
        accessToken: String,
        refreshToken: String?,
        expiresAt: Date,
        requestedScopes: [String] = [],
        grantedScopes: [String]? = nil
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.requestedScopes = requestedScopes
        self.grantedScopes = grantedScopes
    }

    /// True when the access token is expired or about to expire within `leeway`.
    public func isExpired(at date: Date = .now, leeway: TimeInterval = 60) -> Bool {
        date.addingTimeInterval(leeway) >= expiresAt
    }

    /// Requested scopes the server explicitly did not grant.
    public var missingScopes: [String] {
        guard let grantedScopes else { return [] }
        return requestedScopes.filter { !grantedScopes.contains($0) }
    }
}

struct TokenResponse: Decodable {
    let accessToken: String
    let refreshToken: String?
    let expiresIn: TimeInterval
    let scope: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
        case scope
    }

    func tokenSet(receivedAt date: Date, requestedScopes: [String]) -> TokenSet {
        TokenSet(
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: date.addingTimeInterval(expiresIn),
            requestedScopes: requestedScopes,
            grantedScopes: scope.map { $0.split(separator: " ").map(String.init) }
        )
    }
}
