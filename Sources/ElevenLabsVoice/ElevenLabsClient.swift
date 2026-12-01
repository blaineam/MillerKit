import Foundation

/// A small client for ElevenLabs text-to-speech, for apps where the person
/// brings their own API key.
///
/// It stores nothing: the key is handed in by the app (which keeps it in the
/// Keychain), the default session is ephemeral, and redirects are refused so
/// the `xi-api-key` header can never follow one to another host. It shows no
/// text of its own; errors are plain cases for the app to word and translate.
///
/// Calling anything here sends text to a third party. Asking the person first,
/// and not calling at all in any private or offline mode, is the app's job.
public struct ElevenLabsClient: Sendable {

    public static let defaultBaseURL = URL(string: "https://api.elevenlabs.io")!

    private let apiKey: String
    private let session: URLSession
    private let baseURL: URL

    public init(apiKey: String,
                session: URLSession = ElevenLabsClient.makeSession(),
                baseURL: URL = ElevenLabsClient.defaultBaseURL) {
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.session = session
        self.baseURL = baseURL
    }

    /// No cookies, no disk cache: neither the key nor the audio is left behind.
    public static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 60
        return URLSession(configuration: configuration)
    }

    // MARK: Voices

    /// Every voice the account can use, following pagination.
    ///
    /// A key restricted to text-to-speech alone gets `.forbidden` here.
    public func voices() async throws -> [ElevenLabsVoice] {
        struct Page: Decodable {
            let voices: [ElevenLabsVoice]
            let hasMore: Bool?
            let nextPageToken: String?
        }
        var all: [ElevenLabsVoice] = []
        var token: String?
        // Bounded, so a server that always says "more" cannot loop forever.
        for _ in 0..<50 {
            var query = [URLQueryItem(name: "page_size", value: "100")]
            if let token { query.append(URLQueryItem(name: "next_page_token", value: token)) }
            let data = try await send(request(path: "v2/voices", query: query))
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            guard let page = try? decoder.decode(Page.self, from: data) else {
                throw ElevenLabsError.invalidResponse
            }
            all += page.voices
            guard page.hasMore == true, let next = page.nextPageToken, next != token else { break }
            token = next
        }
        return all
    }

    // MARK: Speech

    /// Speaks `text` and returns the audio file's bytes.
    public func speech(_ request: ElevenLabsSpeechRequest) async throws -> Data {
        let data = try await send(speechRequest(request, suffix: nil))
        guard !data.isEmpty else { throw ElevenLabsError.invalidResponse }
        return data
    }

    /// Speaks `text` and also says when each word is heard, for highlighting.
    public func timedSpeech(_ request: ElevenLabsSpeechRequest) async throws -> ElevenLabsTimedSpeech {
        let data = try await send(speechRequest(request, suffix: "with-timestamps"))
        return try ElevenLabsTimedSpeech(responseData: data)
    }

    // MARK: Requests

    private func speechRequest(_ speech: ElevenLabsSpeechRequest, suffix: String?) throws -> URLRequest {
        let text = speech.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ElevenLabsError.emptyText }
        guard speech.text.count <= speech.model.characterLimit else {
            throw ElevenLabsError.textTooLong(limit: speech.model.characterLimit)
        }
        // The id becomes part of the path, so nothing that could change the path.
        guard !speech.voiceID.isEmpty,
              speech.voiceID.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") })
        else { throw ElevenLabsError.voiceNotFound }

        var path = "v1/text-to-speech/\(speech.voiceID)"
        if let suffix { path += "/\(suffix)" }
        var result = try request(path: path,
                                 query: [URLQueryItem(name: "output_format", value: speech.outputFormat)])
        result.httpMethod = "POST"
        result.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["text": speech.text, "model_id": speech.model.rawValue]
        // Left out at normal speed, so the voice's own saved settings apply.
        let speed = ElevenLabsSpeechRequest.clampedSpeed(speech.speed)
        if abs(speed - 1) > 0.001 { body["voice_settings"] = ["speed": speed] }
        result.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return result
    }

    private func request(path: String, query: [URLQueryItem]) throws -> URLRequest {
        guard !apiKey.isEmpty else { throw ElevenLabsError.missingKey }
        // A newline in a header value would let a pasted "key" add headers.
        guard apiKey.allSatisfy({ $0.isASCII && !$0.isNewline && !$0.isWhitespace }) else {
            throw ElevenLabsError.invalidKey
        }
        var components = URLComponents(url: baseURL.appendingPathComponent(path),
                                       resolvingAgainstBaseURL: false)
        components?.queryItems = query
        guard let url = components?.url else { throw ElevenLabsError.invalidResponse }
        var request = URLRequest(url: url)
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request, delegate: RedirectRefuser())
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ElevenLabsError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw ElevenLabsError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw ElevenLabsError(status: http.statusCode, body: data)
        }
        return data
    }
}

/// Hands the 3xx back as the response instead of following it.
private final class RedirectRefuser: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession,
                    task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
