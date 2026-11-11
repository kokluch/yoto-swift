import Foundation

/// A pending sign-in: the URL to open and the secrets needed to finish it.
public struct AuthorizationRequest: Sendable {
    public let url: URL
    public let state: String
    let pkce: PKCEPair
}

/// Authorization Code + PKCE flow against login.yotoplay.com (Auth0).
public struct OAuthClient: Sendable {
    private let configuration: YotoConfiguration
    private let transport: any HTTPTransport

    public init(configuration: YotoConfiguration, transport: any HTTPTransport = URLSession.shared) {
        self.configuration = configuration
        self.transport = transport
    }

    public func makeAuthorizationRequest() -> AuthorizationRequest {
        let pkce = PKCEPair.generate()
        let state = RandomString.urlSafe(byteCount: 16)
        var components = URLComponents(
            url: configuration.authBaseURL.appending(path: "authorize"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "audience", value: configuration.audience),
            URLQueryItem(name: "scope", value: configuration.scopes.joined(separator: " ")),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: configuration.clientID),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "redirect_uri", value: configuration.redirectURI.absoluteString),
            URLQueryItem(name: "state", value: state),
        ]
        return AuthorizationRequest(url: components.url!, state: state, pkce: pkce)
    }

    /// Validates the redirect URL and exchanges its authorization code for tokens.
    public func completeAuthorization(
        _ request: AuthorizationRequest,
        callbackURL: URL,
        now: Date = .now
    ) async throws -> TokenSet {
        let items = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        if let error = value("error") {
            throw YotoAPIError.authorizationDenied(code: error, description: value("error_description"))
        }
        guard value("state") == request.state else { throw YotoAPIError.stateMismatch }
        guard let code = value("code") else { throw YotoAPIError.missingAuthorizationCode }

        return try await requestTokens([
            "grant_type": "authorization_code",
            "client_id": configuration.clientID,
            "code_verifier": request.pkce.verifier,
            "code": code,
            "redirect_uri": configuration.redirectURI.absoluteString,
        ], requestedScopes: configuration.scopes, now: now)
    }

    /// Exchanges a refresh token. Yoto refresh tokens are single use: always keep the returned set.
    public func refresh(_ tokens: TokenSet, now: Date = .now) async throws -> TokenSet {
        guard let refreshToken = tokens.refreshToken else { throw YotoAPIError.missingRefreshToken }
        return try await requestTokens([
            "grant_type": "refresh_token",
            "client_id": configuration.clientID,
            "refresh_token": refreshToken,
        ], requestedScopes: tokens.requestedScopes, now: now)
    }

    private func requestTokens(
        _ fields: [String: String],
        requestedScopes: [String],
        now: Date
    ) async throws -> TokenSet {
        var request = URLRequest(url: configuration.authBaseURL.appending(path: "oauth/token"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = FormEncoder.encode(fields)

        let (data, response) = try await transport.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw YotoAPIError.http(status: response.statusCode, body: String(decoding: data, as: UTF8.self))
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
            .tokenSet(receivedAt: now, requestedScopes: requestedScopes)
    }
}
