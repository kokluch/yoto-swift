import Foundation

/// Owns the current token set and serializes refreshes.
///
/// Yoto refresh tokens are single use, so concurrent callers must share one
/// refresh instead of each spending the same refresh token.
public actor TokenStore {
    private let oauth: OAuthClient
    private let persistence: any TokenPersistence
    private var tokens: TokenSet?
    private var refreshTask: Task<TokenSet, any Error>?

    public init(oauth: OAuthClient, persistence: any TokenPersistence) {
        self.oauth = oauth
        self.persistence = persistence
        self.tokens = try? persistence.load()
    }

    public var hasSession: Bool { tokens != nil }

    /// Whether a saved session exists and was created with exactly `scopes`.
    ///
    /// A session created with another scope set is discarded, so the user signs
    /// in again and the new permissions are actually granted.
    public func hasSession(requesting scopes: [String]) -> Bool {
        guard let tokens else { return false }
        if Set(tokens.requestedScopes) == Set(scopes) { return true }
        try? clear()
        return false
    }

    /// Requested scopes the server did not grant for the current session.
    public var missingScopes: [String] { tokens?.missingScopes ?? [] }

    public func store(_ newTokens: TokenSet) throws {
        try persistence.save(newTokens)
        tokens = newTokens
    }

    public func clear() throws {
        tokens = nil
        try persistence.delete()
    }

    /// Returns a usable access token, refreshing it first when it is about to expire.
    public func validAccessToken(now: Date = .now) async throws -> String {
        guard let current = tokens else { throw YotoAPIError.notSignedIn }
        if !current.isExpired(at: now) { return current.accessToken }
        return try await refreshedTokens(replacing: current).accessToken
    }

    /// Called after the API rejected `rejectedAccessToken` with a 401.
    public func refreshAfterRejection(of rejectedAccessToken: String) async throws -> String {
        guard let current = tokens else { throw YotoAPIError.notSignedIn }
        // Another caller already refreshed while this request was in flight.
        if current.accessToken != rejectedAccessToken { return current.accessToken }
        return try await refreshedTokens(replacing: current).accessToken
    }

    private func refreshedTokens(replacing current: TokenSet) async throws -> TokenSet {
        if let refreshTask { return try await refreshTask.value }
        let task = Task { try await performRefresh(of: current) }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    private func performRefresh(of current: TokenSet) async throws -> TokenSet {
        let refreshed: TokenSet
        do {
            refreshed = try await oauth.refresh(current)
        } catch YotoAPIError.http(let status, _) where (400..<500).contains(status) {
            try? clear()
            throw YotoAPIError.sessionExpired
        } catch YotoAPIError.missingRefreshToken {
            try? clear()
            throw YotoAPIError.sessionExpired
        }
        // The user signed out while the refresh was in flight.
        guard tokens != nil else { throw YotoAPIError.notSignedIn }
        try store(refreshed)
        return refreshed
    }
}
