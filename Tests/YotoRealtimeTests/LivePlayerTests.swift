import Foundation
import Testing
@testable import YotoRealtime

/// Connects to a real player over MQTT and only asks for its state (no command changes anything).
/// Skipped unless run through `yoto-dev live-player`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["YOTO_LIVE_DEVICE_ID"] != nil))
struct LivePlayerTests {
    @Test func connectsAndReceivesState() async throws {
        let environment = ProcessInfo.processInfo.environment
        let deviceId = try #require(environment["YOTO_LIVE_DEVICE_ID"])
        let token = try #require(environment["YOTO_ACCESS_TOKEN"])
        let connection = PlayerConnection(deviceId: deviceId) { token }

        try await connection.connect()
        defer { Task { await connection.disconnect() } }

        let state = try await withThrowingTaskGroup(of: PlayerState?.self) { group in
            group.addTask {
                for await state in connection.states where state != PlayerState() { return state }
                return nil
            }
            group.addTask {
                try await Task.sleep(for: .seconds(15))
                return nil
            }
            let first = try await group.next() ?? nil
            group.cancelAll()
            return first
        }
        let received = try #require(state, "No state received within 15 s")
        print("Player state: volume \(received.volume.map(String.init) ?? "?"), battery \(received.batteryLevel.map(String.init) ?? "?"), status \(received.playbackStatus ?? "?")")
    }
}
