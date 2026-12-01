import Foundation

public struct ElevenLabsVoice: Decodable, Identifiable, Hashable, Sendable {
    public let voiceId: String
    public let name: String
    /// "premade", "cloned", "generated", "professional" and so on.
    public let category: String?

    public var id: String { voiceId }

    public init(voiceId: String, name: String, category: String? = nil) {
        self.voiceId = voiceId
        self.name = name
        self.category = category
    }
}

public enum ElevenLabsModel: String, CaseIterable, Identifiable, Sendable {
    case flash = "eleven_flash_v2_5"
    case multilingual = "eleven_multilingual_v2"
    case v3 = "eleven_v3"
    case v4Turbo = "eleven_v4_turbo"
    case v4 = "eleven_v4"

    public var id: String { rawValue }

    /// The product name, which is not translated.
    public var displayName: String {
        switch self {
        case .flash: return "Flash v2.5"
        case .multilingual: return "Multilingual v2"
        case .v3: return "Eleven v3"
        case .v4Turbo: return "Eleven v4 Turbo"
        case .v4: return "Eleven v4"
        }
    }

    /// Most characters accepted in one request. ElevenLabs' own pages disagree
    /// about v4, so the lower published figure is used.
    public var characterLimit: Int {
        switch self {
        case .flash: return 40_000
        case .multilingual, .v4, .v4Turbo: return 10_000
        case .v3: return 5_000
        }
    }
}

public struct ElevenLabsSpeechRequest: Equatable, Sendable {
    public static let speedRange: ClosedRange<Double> = 0.7...1.2

    public var text: String
    public var voiceID: String
    public var model: ElevenLabsModel
    /// 1 is the voice's normal pace. Clamped to `speedRange`.
    public var speed: Double
    public var outputFormat: String

    public init(text: String,
                voiceID: String,
                model: ElevenLabsModel = .flash,
                speed: Double = 1,
                outputFormat: String = "mp3_44100_128") {
        self.text = text
        self.voiceID = voiceID
        self.model = model
        self.speed = speed
        self.outputFormat = outputFormat
    }

    public static func clampedSpeed(_ speed: Double) -> Double {
        guard speed.isFinite else { return 1 }
        return min(max(speed, speedRange.lowerBound), speedRange.upperBound)
    }
}

public struct ElevenLabsTimedSpeech: Equatable, Sendable {
    public struct Word: Equatable, Sendable {
        public let text: String
        public let start: TimeInterval
        public let end: TimeInterval

        public init(text: String, start: TimeInterval, end: TimeInterval) {
            self.text = text
            self.start = start
            self.end = end
        }
    }

    public let audio: Data
    /// In reading order, split at whitespace. Empty when no timing came back.
    public let words: [Word]

    init(responseData: Data) throws {
        struct Alignment: Decodable {
            let characters: [String]
            let characterStartTimesSeconds: [Double]
            let characterEndTimesSeconds: [Double]
        }
        struct Response: Decodable {
            let audioBase64: String
            let alignment: Alignment?
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let response = try? decoder.decode(Response.self, from: responseData),
              let audio = Data(base64Encoded: response.audioBase64), !audio.isEmpty
        else { throw ElevenLabsError.invalidResponse }
        self.audio = audio
        if let alignment = response.alignment {
            words = Self.words(characters: alignment.characters,
                               starts: alignment.characterStartTimesSeconds,
                               ends: alignment.characterEndTimesSeconds)
        } else {
            words = []
        }
    }

    static func words(characters: [String], starts: [Double], ends: [Double]) -> [Word] {
        var result: [Word] = []
        var text = ""
        var start = 0.0
        var end = 0.0
        func flush() {
            if !text.isEmpty { result.append(Word(text: text, start: start, end: end)) }
            text = ""
        }
        for index in 0..<min(characters.count, starts.count, ends.count) {
            let character = characters[index]
            if character.allSatisfy(\.isWhitespace) {
                flush()
                continue
            }
            if text.isEmpty { start = starts[index] }
            text += character
            end = ends[index]
        }
        flush()
        return result
    }
}

public enum ElevenLabsError: Error, Equatable, Sendable {
    case missingKey
    case invalidKey
    /// The key works but is not allowed to do this (a restricted key).
    case forbidden
    /// The account or the key's own credit cap has run out.
    case quotaExceeded
    case rateLimited
    case voiceNotFound
    case emptyText
    case textTooLong(limit: Int)
    case invalidResponse
    case network(String)
    case server(status: Int, message: String?)

    init(status: Int, body: Data) {
        // `detail` is usually {"status": "...", "message": "..."}, sometimes a
        // string, and a list for validation errors.
        let detail = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["detail"]
        let object = detail as? [String: Any]
        let code = [object?["status"], object?["code"]]
            .compactMap { $0 as? String }
            .joined(separator: " ")
        let message = (object?["message"] as? String) ?? (detail as? String)

        if code.contains("quota_exceeded") || status == 402 {
            self = .quotaExceeded
        } else if code.contains("missing_permissions") || status == 403 {
            self = .forbidden
        } else if code.contains("voice_not_found") {
            self = .voiceNotFound
        } else if status == 401 {
            self = .invalidKey
        } else if status == 429 {
            self = .rateLimited
        } else if status == 404 {
            self = .voiceNotFound
        } else {
            self = .server(status: status, message: message)
        }
    }
}
