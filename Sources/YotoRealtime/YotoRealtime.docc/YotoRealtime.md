# ``YotoRealtime``

Control Yoto players and follow their state in real time, over Yoto's MQTT broker.

## Overview

A ``PlayerConnection`` talks to one player. Give it the player's device ID and a way to get a
valid access token (`TokenStore.validAccessToken()` from `YotoAPI`), connect, then send
``PlayerCommand`` values and read ``PlayerState`` updates from its `states` stream:

```swift
let connection = PlayerConnection(deviceId: player.deviceId) { try await tokens.validAccessToken() }
try await connection.connect()
try await connection.send(.play(cardId: card.cardId))

for await state in connection.states {
    print(state.trackTitle ?? "–", state.batteryLevel ?? 0)
}
```

## Topics

### Connecting

- ``PlayerConnection``
- ``PlayerConnectionError``

### Commands and state

- ``PlayerCommand``
- ``PlayerState``
