import Foundation

/// Static configuration for talking to the Yoto login service and API.
public struct YotoConfiguration: Sendable, Equatable {
    /// Scopes for full access (content, icons, family library, players). They must also be pre-approved on dashboard.yoto.dev.
    ///
    /// "view" scopes are listed explicitly: the API checks exact scope names and a
    /// "manage" scope does not imply its "view" counterpart in the issued token.
    public static let defaultScopes = [
        "offline_access",
        "user:content:view",
        "user:content:manage",
        "user:icons:manage",
        "family:view",
        "family:library:view",
        "family:library:manage",
        "family:devices:view",
        "family:devices:manage",
        "family:devices:control",
    ]

    public var clientID: String
    public var redirectURI: URL
    public var scopes: [String]
    public var audience: String
    public var authBaseURL: URL
    public var apiBaseURL: URL

    public init(
        clientID: String,
        redirectURI: URL,
        scopes: [String] = YotoConfiguration.defaultScopes,
        audience: String = "https://api.yotoplay.com",
        authBaseURL: URL = URL(string: "https://login.yotoplay.com")!,
        apiBaseURL: URL = URL(string: "https://api.yotoplay.com")!
    ) {
        self.clientID = clientID
        self.redirectURI = redirectURI
        self.scopes = scopes
        self.audience = audience
        self.authBaseURL = authBaseURL
        self.apiBaseURL = apiBaseURL
    }
}
