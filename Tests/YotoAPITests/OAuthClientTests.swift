import Foundation
import Testing
@testable import YotoAPI

struct PKCETests {
    @Test func matchesRFC7636TestVector() {
        let pair = PKCEPair(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        #expect(pair.challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func generatedVerifierIsValid() {
        let verifier = PKCEPair.generate().verifier
        #expect((43...128).contains(verifier.count))
        #expect(verifier.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
    }
}

struct OAuthClientTests {
    @Test func authorizationURLCarriesPKCEAndScopes() throws {
        let client = OAuthClient(configuration: Fixtures.configuration, transport: StubTransport([:]))
        let request = client.makeAuthorizationRequest()
        let components = try #require(URLComponents(url: request.url, resolvingAgainstBaseURL: false))
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })

        #expect(components.host == "login.example.com")
        #expect(components.path == "/authorize")
        #expect(items["client_id"] == "test-client")
        #expect(items["audience"] == "https://api.yotoplay.com")
        #expect(items["response_type"] == "code")
        #expect(items["code_challenge_method"] == "S256")
        #expect(items["code_challenge"] == request.pkce.challenge)
        #expect(items["redirect_uri"] == "bobine://oauth/callback")
        #expect(items["state"] == request.state)
        #expect(items["scope"]?.split(separator: " ").contains("offline_access") == true)
    }

    @Test func exchangesCodeForTokens() async throws {
        let granted = "offline_access user:content:view"
        let transport = StubTransport([
            "/oauth/token": [(200, Fixtures.tokenResponse(access: "A1", refresh: "R1", scope: granted))],
        ])
        let client = OAuthClient(configuration: Fixtures.configuration, transport: transport)
        let request = client.makeAuthorizationRequest()
        let callback = URL(string: "bobine://oauth/callback?code=CODE123&state=\(request.state)")!
        let now = Date(timeIntervalSince1970: 1_000)

        let tokens = try await client.completeAuthorization(request, callbackURL: callback, now: now)

        #expect(tokens.accessToken == "A1")
        #expect(tokens.refreshToken == "R1")
        #expect(tokens.expiresAt == now.addingTimeInterval(14400))
        #expect(tokens.requestedScopes == Fixtures.configuration.scopes)
        #expect(tokens.grantedScopes == ["offline_access", "user:content:view"])
        #expect(tokens.missingScopes.contains("user:content:manage"))
        let sent = try #require(await transport.requests.first)
        let fields = Fixtures.formFields(of: sent)
        #expect(sent.httpMethod == "POST")
        #expect(fields["grant_type"] == "authorization_code")
        #expect(fields["code"] == "CODE123")
        #expect(fields["code_verifier"] == request.pkce.verifier)
        #expect(fields["redirect_uri"] == "bobine://oauth/callback")
    }

    @Test func rejectsStateMismatch() async {
        let client = OAuthClient(configuration: Fixtures.configuration, transport: StubTransport([:]))
        let request = client.makeAuthorizationRequest()
        let callback = URL(string: "bobine://oauth/callback?code=CODE123&state=forged")!

        await #expect(throws: YotoAPIError.stateMismatch) {
            try await client.completeAuthorization(request, callbackURL: callback)
        }
    }

    @Test func surfacesAuthorizationErrors() async {
        let client = OAuthClient(configuration: Fixtures.configuration, transport: StubTransport([:]))
        let request = client.makeAuthorizationRequest()
        let callback = URL(string: "bobine://oauth/callback?error=access_denied&error_description=nope")!

        await #expect(throws: YotoAPIError.authorizationDenied(code: "access_denied", description: "nope")) {
            try await client.completeAuthorization(request, callbackURL: callback)
        }
    }
}
