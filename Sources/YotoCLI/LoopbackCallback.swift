import Foundation
import Network
import Synchronization

/// Receives the OAuth redirect on http://localhost:<port>/callback (one request), answers the
/// browser with a short page, and returns the full callback URL.
enum LoopbackCallback {
    static func wait(port: UInt16) async throws -> URL {
        guard let endpointPort = NWEndpoint.Port(rawValue: port) else { throw CLIError.failed("invalid port \(port)") }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: endpointPort)
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters)
        let once = Once()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, any Error>) in
                listener.stateUpdateHandler = { state in
                    if case .failed(let error) = state, once.claim() { continuation.resume(throwing: error) }
                }
                listener.newConnectionHandler = { connection in
                    connection.start(queue: .global())
                    connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, _, _ in
                        let request = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
                        guard let target = Self.requestTarget(request), target.hasPrefix("/callback") else {
                            connection.send(content: Self.response(status: "404 Not Found", body: "Not found"), completion: .contentProcessed { _ in connection.cancel() })
                            return
                        }
                        let body = "<!doctype html><meta charset=utf-8><title>yoto</title><p style='font:16px system-ui'>Signed in. You can close this tab and go back to the terminal.</p>"
                        connection.send(content: Self.response(status: "200 OK", body: body), completion: .contentProcessed { _ in
                            connection.cancel()
                            listener.cancel()
                        })
                        if once.claim(), let url = URL(string: "http://localhost:\(port)\(target)") {
                            continuation.resume(returning: url)
                        }
                    }
                }
                listener.start(queue: .global())
            }
        } onCancel: {
            listener.cancel()
        }
    }

    /// "GET /callback?code=… HTTP/1.1" → "/callback?code=…".
    static func requestTarget(_ request: String) -> String? {
        let parts = request.prefix { $0 != "\r" && $0 != "\n" }.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET" else { return nil }
        return String(parts[1])
    }

    private static func response(status: String, body: String) -> Data {
        let bytes = Data(body.utf8)
        let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\n\r\n"
        return Data(head.utf8) + bytes
    }
}

/// True the first time only: the continuation must resume exactly once.
private final class Once: Sendable {
    private let done = Mutex(false)

    func claim() -> Bool {
        done.withLock { done in
            defer { done = true }
            return !done
        }
    }
}
