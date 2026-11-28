# Getting started

Get a client ID, sign in, and edit a playlist.

## Get a client ID

Sign in to [dashboard.yoto.dev](https://dashboard.yoto.dev) and create an application: public
client, PKCE, no secret. Add your callback URL (for example `myapp://oauth/callback`) and
pre-approve every scope you request, including the `…:view` ones: Yoto's sign-in page refuses
scopes that aren't pre-approved. ``YotoConfiguration/defaultScopes`` lists those for full access.

## Sign in

Create the clients once, then sign in when there's no stored session. Show the authorization URL
with `ASWebAuthenticationSession` (or a browser) and hand the redirect back:

```swift
let configuration = YotoConfiguration(
    clientID: "<your client ID>",
    redirectURI: URL(string: "myapp://oauth/callback")!
)
let oauth = OAuthClient(configuration: configuration)
let tokens = TokenStore(oauth: oauth, persistence: KeychainTokenPersistence(service: "com.example.myapp"))
let client = YotoClient(configuration: configuration, tokens: tokens)

if await !tokens.hasSession(requesting: configuration.scopes) {
    let request = oauth.makeAuthorizationRequest()
    let callbackURL = try await presentSignIn(at: request.url)
    try await tokens.store(try await oauth.completeAuthorization(request, callbackURL: callbackURL))
}
```

From then on, ``YotoClient`` adds a valid access token to every request.

## Edit a playlist

Load the full card, change it, and send it back. Always edit a card loaded with
``YotoClient/card(id:includeMedia:)``: an update replaces the whole card on Yoto's side.

```swift
let playlists = try await client.myContent()
var card = try await client.card(id: playlists[0].cardId)

card.title = "Bedtime stories"
card.playsFromStart = true

let file = URL(filePath: "/path/to/The Wolf.mp3")
let audio = try await client.uploadAudio(
    try Data(contentsOf: file),
    fileName: file.lastPathComponent,
    contentType: AudioFiles.contentType(for: file)
)
card.appendTracks([(audio: audio, title: TitleCleaner.title(fromFileName: file.lastPathComponent))])

try await client.update(card)
```
