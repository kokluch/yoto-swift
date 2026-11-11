import Foundation
import Testing
@testable import YotoCLI
import YotoRealtime

struct ArgumentsTests {
    @Test func separatesCommandPositionalsFlagsAndOptions() {
        let arguments = Arguments(["add", "card1", "a.mp3", "--json", "--client-id", "abc", "--port=9000", "b.mp3"])
        #expect(arguments.command == "add")
        #expect(arguments.positional == ["card1", "a.mp3", "b.mp3"])
        #expect(arguments.flags == ["json"])
        #expect(arguments.options == ["client-id": "abc", "port": "9000"])
    }

    @Test func reportsMissingArguments() {
        #expect(throws: CLIError.self) { try Arguments(["show"]).positional(0, "card-id") }
        #expect(Arguments(["-h"]).flags.contains("help"))
    }
}

struct FormatTests {
    @Test func formatsDurationsAndTables() {
        #expect(Format.duration(125) == "2:05")
        #expect(Format.duration(3725) == "1:02:05")
        #expect(Format.table([["ID", "TITLE"], ["abc12", "Bluey"]]) == "ID     TITLE\nabc12  Bluey")
    }
}

struct CallbackTests {
    @Test func readsTheRequestTarget() {
        #expect(LoopbackCallback.requestTarget("GET /callback?code=1&state=2 HTTP/1.1\r\nHost: localhost\r\n\r\n") == "/callback?code=1&state=2")
        #expect(LoopbackCallback.requestTarget("POST /callback HTTP/1.1\r\n") == nil)
    }

    @Test func describesPlayerState() {
        var state = PlayerState()
        state.playbackStatus = "playing"
        state.chapterTitle = "Le loup"
        state.batteryLevel = 64
        #expect(Commands.describe(state) == "playing “Le loup”, battery 64%")
        #expect(Commands.describe(nil) == "no answer (is it awake?)")
    }
}
