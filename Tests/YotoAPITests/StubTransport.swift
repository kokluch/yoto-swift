import Foundation
@testable import YotoAPI

/// Replays canned responses per URL path (plus query, when present) and records every request.
actor StubTransport: HTTPTransport {
    private var responses: [String: [(status: Int, body: String)]]
    private(set) var requests: [URLRequest] = []

    init(_ responses: [String: [(status: Int, body: String)]]) {
        self.responses = responses
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        // Let concurrent callers interleave, like a real network round trip.
        await Task.yield()
        let url = request.url!
        let key = [url.path(), url.query()].compactMap { $0 }.joined(separator: "?")
        guard var queue = responses[key], !queue.isEmpty else {
            throw URLError(.resourceUnavailable)
        }
        let next = queue.removeFirst()
        responses[key] = queue
        let response = HTTPURLResponse(url: request.url!, statusCode: next.status, httpVersion: nil, headerFields: nil)!
        return (Data(next.body.utf8), response)
    }

    func requests(to path: String) -> [URLRequest] {
        requests.filter { $0.url?.path() == path }
    }
}

enum Fixtures {
    static let configuration = YotoConfiguration(
        clientID: "test-client",
        redirectURI: URL(string: "bobine://oauth/callback")!,
        authBaseURL: URL(string: "https://login.example.com")!,
        apiBaseURL: URL(string: "https://api.example.com")!
    )

    static func tokenResponse(access: String, refresh: String?, scope: String? = nil, expiresIn: Int = 14400) -> String {
        let refreshField = refresh.map { #","refresh_token":"\#($0)""# } ?? ""
        let scopeField = scope.map { #","scope":"\#($0)""# } ?? ""
        return #"{"access_token":"\#(access)","expires_in":\#(expiresIn),"token_type":"Bearer"\#(refreshField)\#(scopeField)}"#
    }

    static func formFields(of request: URLRequest) -> [String: String] {
        let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        return Dictionary(uniqueKeysWithValues: body.split(separator: "&").map { pair in
            let parts = pair.split(separator: "=", maxSplits: 1).map { String($0).removingPercentEncoding ?? String($0) }
            return (parts[0], parts.count > 1 ? parts[1] : "")
        })
    }
}
