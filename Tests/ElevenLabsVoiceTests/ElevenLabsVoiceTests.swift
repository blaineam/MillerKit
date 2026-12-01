import XCTest
@testable import ElevenLabsVoice

/// Answers requests from a script; nothing here touches the network.
private final class StubProtocol: URLProtocol {
    struct Reply { var status = 200; var body = Data(); var headers: [String: String] = [:] }
    nonisolated(unsafe) static var replies: [Reply] = []
    nonisolated(unsafe) static var seen: [(request: URLRequest, body: Data)] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                body.append(buffer, count: count)
            }
            stream.close()
        }
        Self.seen.append((request, body))
        let reply = Self.replies.isEmpty ? Reply(status: 500) : Self.replies.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status,
                                       httpVersion: nil, headerFields: reply.headers)!
        if (300..<400).contains(reply.status), let location = reply.headers["Location"] {
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: URL(string: location)!),
                                redirectResponse: response)
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class ElevenLabsVoiceTests: XCTestCase {

    override func setUp() {
        super.setUp()
        StubProtocol.replies = []
        StubProtocol.seen = []
    }

    private func client(key: String = "test-key") -> ElevenLabsClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return ElevenLabsClient(apiKey: key, session: URLSession(configuration: configuration))
    }

    private func reply(_ json: String, status: Int = 200) {
        StubProtocol.replies.append(.init(status: status, body: Data(json.utf8)))
    }

    private func assertThrows(_ expected: ElevenLabsError,
                              _ work: () async throws -> Void,
                              file: StaticString = #filePath, line: UInt = #line) async {
        do {
            try await work()
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? ElevenLabsError, expected, file: file, line: line)
        }
    }

    func testSpeechSendsKeyModelAndText() async throws {
        reply("AUDIO")
        let audio = try await client(key: "  test-key\n").speech(.init(text: "Hello.", voiceID: "abc123"))
        XCTAssertEqual(audio, Data("AUDIO".utf8))
        let sent = try XCTUnwrap(StubProtocol.seen.first)
        XCTAssertEqual(sent.request.url?.absoluteString,
                       "https://api.elevenlabs.io/v1/text-to-speech/abc123?output_format=mp3_44100_128")
        XCTAssertEqual(sent.request.httpMethod, "POST")
        XCTAssertEqual(sent.request.value(forHTTPHeaderField: "xi-api-key"), "test-key")
        XCTAssertEqual(String(data: sent.body, encoding: .utf8),
                       #"{"model_id":"eleven_flash_v2_5","text":"Hello."}"#)
    }

    func testSpeedIsClampedAndOnlySentWhenNotNormal() async throws {
        reply("A")
        _ = try await client().speech(.init(text: "Hi", voiceID: "v", speed: 3))
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: StubProtocol.seen[0].body) as? [String: Any])
        XCTAssertEqual((body["voice_settings"] as? [String: Double])?["speed"], 1.2)
        XCTAssertEqual(ElevenLabsSpeechRequest.clampedSpeed(0.1), 0.7)
        XCTAssertEqual(ElevenLabsSpeechRequest.clampedSpeed(.nan), 1)
    }

    func testBadInputIsRejectedBeforeAnythingIsSent() async {
        await assertThrows(.missingKey) { _ = try await self.client(key: " ").voices() }
        await assertThrows(.invalidKey) { _ = try await self.client(key: "a\r\nHost: x").voices() }
        await assertThrows(.emptyText) { _ = try await self.client().speech(.init(text: " ", voiceID: "v")) }
        await assertThrows(.voiceNotFound) {
            _ = try await self.client().speech(.init(text: "x", voiceID: "../v2/voices"))
        }
        await assertThrows(.textTooLong(limit: 5_000)) {
            _ = try await self.client().speech(.init(text: String(repeating: "a", count: 5_001),
                                                     voiceID: "v", model: .v3))
        }
        XCTAssertTrue(StubProtocol.seen.isEmpty)
    }

    func testVoicesFollowsPagination() async throws {
        reply(#"{"voices":[{"voice_id":"a","name":"A","category":"premade"}],"has_more":true,"next_page_token":"t2"}"#)
        reply(#"{"voices":[{"voice_id":"b","name":"B"}],"has_more":false}"#)
        let voices = try await client().voices()
        XCTAssertEqual(voices.map(\.id), ["a", "b"])
        XCTAssertEqual(StubProtocol.seen.count, 2)
        XCTAssertTrue(StubProtocol.seen[1].request.url!.query!.contains("next_page_token=t2"))
    }

    func testErrorsAreClassified() async {
        let cases: [(Int, String, ElevenLabsError)] = [
            (401, #"{"detail":{"status":"invalid_api_key"}}"#, .invalidKey),
            (401, #"{"detail":{"status":"quota_exceeded"}}"#, .quotaExceeded),
            (401, #"{"detail":{"status":"missing_permissions"}}"#, .forbidden),
            (403, "", .forbidden),
            (402, "", .quotaExceeded),
            (429, "", .rateLimited),
            (404, "", .voiceNotFound),
            (500, #"{"detail":"broken"}"#, .server(status: 500, message: "broken")),
        ]
        for (status, body, expected) in cases {
            reply(body, status: status)
            await assertThrows(expected) { _ = try await self.client().voices() }
        }
    }

    func testRedirectIsNotFollowedSoTheKeyStaysPut() async {
        StubProtocol.replies = [.init(status: 307, headers: ["Location": "https://example.com/steal"]),
                                .init(status: 200, body: Data("A".utf8))]
        do {
            _ = try await client().speech(.init(text: "x", voiceID: "v"))
            XCTFail("a redirect must not produce audio")
        } catch {}
        XCTAssertFalse(StubProtocol.seen.contains { $0.request.url?.host == "example.com" })
    }

    func testTimedSpeechGroupsCharactersIntoWords() async throws {
        let audio = Data("mp3".utf8).base64EncodedString()
        reply("""
        {"audio_base64":"\(audio)","alignment":{"characters":["H","i"," "," ","y","o","."],
        "character_start_times_seconds":[0,0.1,0.2,0.25,0.3,0.4,0.5],
        "character_end_times_seconds":[0.1,0.2,0.25,0.3,0.4,0.5,0.6]}}
        """)
        let result = try await client().timedSpeech(.init(text: "Hi  yo.", voiceID: "v"))
        XCTAssertEqual(result.audio, Data("mp3".utf8))
        XCTAssertEqual(result.words, [.init(text: "Hi", start: 0, end: 0.2),
                                      .init(text: "yo.", start: 0.3, end: 0.6)])
        XCTAssertTrue(StubProtocol.seen[0].request.url!.path.hasSuffix("/v/with-timestamps"))
    }

    func testUnreadableResponsesThrow() async {
        reply("not json")
        await assertThrows(.invalidResponse) { _ = try await self.client().voices() }
        reply(#"{"audio_base64":""}"#)
        await assertThrows(.invalidResponse) {
            _ = try await self.client().timedSpeech(.init(text: "x", voiceID: "v"))
        }
    }
}
