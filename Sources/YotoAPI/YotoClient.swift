import Foundation

/// Authenticated client for api.yotoplay.com.
public struct YotoClient: Sendable {
    private let configuration: YotoConfiguration
    private let tokens: TokenStore
    private let transport: any HTTPTransport

    public init(
        configuration: YotoConfiguration,
        tokens: TokenStore,
        transport: any HTTPTransport = URLSession.shared
    ) {
        self.configuration = configuration
        self.tokens = tokens
        self.transport = transport
    }

    // MARK: - Content

    /// The signed-in user's MYO playlists.
    public func myContent() async throws -> [ContentSummary] {
        let data = try await send(path: "content/mine")
        return try JSONDecoder().decode(MyContentResponse.self, from: data).cards
    }

    /// Full card, with icon and audio URLs attached from the playable variant when `includeMedia`.
    public func card(id cardId: String, includeMedia: Bool = true) async throws -> Card {
        guard includeMedia else { return Card(json: try await cardJSON(cardId, playable: false)) }
        async let editable = cardJSON(cardId, playable: false)
        async let playable = cardJSON(cardId, playable: true)
        var card = Card(json: try await editable)
        if let media = try? await playable {
            card.attachMedia(from: Card(json: media))
        }
        return card
    }

    // MARK: - Family library

    /// Every card in the family library (bought, shared, free, MYO…).
    public func familyLibrary() async throws -> [FamilyCard] {
        let data = try await send(path: "card/family/library")
        let cards = try JSONDecoder().decode(JSONValue.self, from: data).objectValue?["cards"]?.arrayValue ?? []
        return cards.compactMap { $0.objectValue.flatMap(FamilyCard.init(json:)) }
    }

    public func groups() async throws -> [LibraryGroup] {
        let data = try await send(path: "card/family/library/groups")
        return try JSONDecoder().decode([LibraryGroup].self, from: data)
    }

    public func createGroup(named name: String, cardIds: [String] = []) async throws -> LibraryGroup {
        let group = LibraryGroup(id: "", name: name, cardIds: cardIds)
        let data = try await send(path: "card/family/library/groups", method: "POST", body: .json(group.body))
        return try JSONDecoder().decode(LibraryGroup.self, from: data)
    }

    /// Saves the group's name and card list.
    @discardableResult
    public func updateGroup(_ group: LibraryGroup) async throws -> LibraryGroup {
        let data = try await send(path: "card/family/library/groups/\(group.id)", method: "PUT", body: .json(group.body))
        return (try? JSONDecoder().decode(LibraryGroup.self, from: data)) ?? group
    }

    /// Deletes the group only; its cards stay in the library.
    public func deleteGroup(id groupId: String) async throws {
        _ = try await send(path: "card/family/library/groups/\(groupId)", method: "DELETE")
    }

    /// Overwrites an existing card with the edited version.
    public func update(_ card: Card) async throws {
        _ = try await send(path: "content", method: "POST", body: .json(card.updatePayload))
    }

    /// Creates a new card from `card` (its card ID, if any, is ignored) and returns the new ID.
    public func create(_ card: Card) async throws -> String {
        var payload = card.updatePayload
        payload["cardId"] = nil
        let data = try await send(path: "content", method: "POST", body: .json(payload))
        let response = (try? JSONDecoder().decode(JSONValue.self, from: data))?.objectValue
        guard let cardId = response?.value(at: ["card", "cardId"])?.stringValue ?? response?["cardId"]?.stringValue
        else { throw YotoAPIError.missingCardID }
        return cardId
    }

    /// Creates a new card with the same content; returns its card ID when the API reports it.
    @discardableResult
    public func createCopy(of card: Card, title: String) async throws -> String? {
        var copy = card
        copy.title = title
        do {
            return try await create(copy)
        } catch YotoAPIError.missingCardID {
            return nil
        }
    }

    /// Permanently deletes one of the user's MYO cards.
    public func deleteCard(id cardId: String) async throws {
        _ = try await send(path: "content/\(cardId)", method: "DELETE")
    }

    /// Uploads a cover image (cropped to the portrait card format) and returns its URL.
    public func uploadCover(_ image: Data, contentType: String) async throws -> URL {
        let data = try await send(
            path: "media/coverImage/user/me/upload",
            method: "POST",
            query: [URLQueryItem(name: "autoconvert", value: "true"), URLQueryItem(name: "coverType", value: "default")],
            body: .raw(image, contentType: contentType)
        )
        let response = try JSONDecoder().decode(JSONValue.self, from: data).objectValue
        guard let url = response?.value(at: ["coverImage", "mediaUrl"])?.stringValue.flatMap(URL.init(string:)) else {
            throw YotoAPIError.invalidResponse
        }
        return url
    }

    private func cardJSON(_ cardId: String, playable: Bool) async throws -> [String: JSONValue] {
        let query = playable
            ? [URLQueryItem(name: "playable", value: "true"), URLQueryItem(name: "signingType", value: "s3")]
            : []
        let data = try await send(path: "content/\(cardId)", query: query)
        return try JSONDecoder().decode(CardEnvelope.self, from: data).card
    }

    // MARK: - Icons

    /// Yoto's public icon library (about 500 icons, with titles and tags).
    public func publicIcons() async throws -> [DisplayIcon] {
        let data = try await send(path: "media/displayIcons/user/yoto")
        return try JSONDecoder().decode(DisplayIconsResponse.self, from: data).displayIcons
    }

    /// Icons the user uploaded.
    public func userIcons() async throws -> [DisplayIcon] {
        let data = try await send(path: "media/displayIcons/user/me")
        return try JSONDecoder().decode(DisplayIconsResponse.self, from: data).displayIcons
    }

    /// Uploads an image as a custom icon; Yoto converts it to 16×16.
    /// The returned icon has no URL when Yoto already had this exact image.
    public func uploadIcon(_ image: Data, fileName: String, contentType: String) async throws -> DisplayIcon {
        let boundary = "yoto-swift-\(UUID().uuidString)"
        var form = Data()
        form.append(Data("--\(boundary)\r\n".utf8))
        form.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(fileName)\"\r\n".utf8))
        form.append(Data("Content-Type: \(contentType)\r\n\r\n".utf8))
        form.append(image)
        form.append(Data("\r\n--\(boundary)--\r\n".utf8))

        let data = try await send(
            path: "media/displayIcons/user/me/upload",
            method: "POST",
            query: [URLQueryItem(name: "autoConvert", value: "true")],
            body: .raw(form, contentType: "multipart/form-data; boundary=\(boundary)")
        )
        return try JSONDecoder().decode(UploadedIconResponse.self, from: data).displayIcon
    }

    // MARK: - Audio upload

    /// Uploads an audio file, then waits until Yoto has transcoded it.
    /// With `normalizesLoudness`, Yoto's transcoder evens out the volume (`loudnorm=true`).
    public func uploadAudio(
        _ data: Data,
        fileName: String,
        contentType: String,
        normalizesLoudness: Bool = false,
        pollInterval: Duration = .milliseconds(750),
        timeout: Duration = .seconds(600),
        onPhase: @Sendable (AudioUploadPhase) -> Void = { _ in }
    ) async throws -> TranscodedAudio {
        onPhase(.uploading)
        let uploadResponse = try await send(
            path: "media/transcode/audio/uploadUrl",
            query: [URLQueryItem(name: "sha256", value: data.sha256Hex), URLQueryItem(name: "filename", value: fileName)]
        )
        let upload = try JSONDecoder().decode(JSONValue.self, from: uploadResponse).objectValue?["upload"]?.objectValue
        guard let uploadID = upload?["uploadId"]?.stringValue else { throw YotoAPIError.invalidResponse }

        // A null upload URL means Yoto already has this exact file.
        if let uploadURL = upload?["uploadUrl"]?.stringValue.flatMap(URL.init(string:)) {
            var request = URLRequest(url: uploadURL)
            request.httpMethod = "PUT"
            request.httpBody = data
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
            let (body, response) = try await transport.send(request)
            guard (200..<300).contains(response.statusCode) else {
                throw YotoAPIError.http(status: response.statusCode, body: String(decoding: body, as: UTF8.self))
            }
        }

        onPhase(.transcoding)
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while ContinuousClock.now < deadline {
            let (body, response) = try await perform(
                path: "media/upload/\(uploadID)/transcoded",
                query: [URLQueryItem(name: "loudnorm", value: normalizesLoudness ? "true" : "false")]
            )
            switch response.statusCode {
            case 200..<300:
                let json = (try? JSONDecoder().decode(JSONValue.self, from: body))?.objectValue ?? [:]
                if let audio = TranscodedAudio(transcodedResponse: json) { return audio }
            case 404, 409, 425:
                break  // Not ready yet.
            default:
                throw YotoAPIError.http(status: response.statusCode, body: String(decoding: body, as: UTF8.self))
            }
            try await Task.sleep(for: pollInterval)
        }
        throw YotoAPIError.transcodingTimedOut
    }

    // MARK: - Transport

    func getJSON(_ path: String) async throws -> [String: JSONValue] {
        let data = try await send(path: path)
        return try JSONDecoder().decode(JSONValue.self, from: data).objectValue ?? [:]
    }

    func putJSON(_ path: String, body: [String: JSONValue]) async throws {
        _ = try await send(path: path, method: "PUT", body: .json(body))
    }

    private enum RequestBody {
        case json([String: JSONValue])
        case raw(Data, contentType: String)

        func encoded() throws -> (data: Data, contentType: String) {
            switch self {
            case .json(let object): (try JSONEncoder().encode(JSONValue.object(object)), "application/json")
            case .raw(let data, let contentType): (data, contentType)
            }
        }
    }

    /// Sends an authorized request and requires a 2xx answer.
    private func send(
        path: String,
        method: String = "GET",
        query: [URLQueryItem] = [],
        body: RequestBody? = nil
    ) async throws -> Data {
        let (data, response) = try await perform(path: path, method: method, query: query, body: body)
        guard (200..<300).contains(response.statusCode) else {
            throw YotoAPIError.http(status: response.statusCode, body: String(decoding: data, as: UTF8.self))
        }
        return data
    }

    /// Sends an authorized request, refreshing the token once if the API answers 401.
    private func perform(
        path: String,
        method: String = "GET",
        query: [URLQueryItem] = [],
        body: RequestBody? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        var url = configuration.apiBaseURL.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        let encodedBody = try body?.encoded()

        var accessToken = try await tokens.validAccessToken()
        var hasRetried = false
        while true {
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            if let encodedBody {
                request.httpBody = encodedBody.data
                request.setValue(encodedBody.contentType, forHTTPHeaderField: "Content-Type")
            }

            let (data, response) = try await transport.send(request)
            if response.statusCode == 401, !hasRetried {
                hasRetried = true
                accessToken = try await tokens.refreshAfterRejection(of: accessToken)
                continue
            }
            if response.statusCode == 401 { throw YotoAPIError.sessionExpired }
            return (data, response)
        }
    }
}
