import Foundation
import Testing

@testable import HaasBridgeCore

private struct FakeEngine: SpeechEngine {
    func transcribe(audio: Data, removeFillers: Bool) async throws -> String {
        guard audio.starts(with: Data("RIFF".utf8)) else { throw UnreadableAudio() }
        return removeFillers ? "整えた文" : "そのままの文"
    }
}

private let token = String(repeating: "a", count: 64)

/// VoiceInk の OpenAICompatibleTranscriptionService と同じ形の本文。
private func voiceInkBody(_ audio: Data, model: String) -> Data {
    var body = Data()
    func add(_ s: String) { body.append(Data(s.utf8)) }
    add("--B\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.wav\"\r\nContent-Type: audio/wav\r\n\r\n")
    body.append(audio)
    add("\r\n")
    for (name, value) in [("model", model), ("response_format", "json"), ("temperature", "0"), ("language", "ja")] {
        add("--B\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
    }
    add("--B--\r\n")
    return body
}

@Suite struct BridgeTests {
    /// 実際に待ち受けて、VoiceInk と同じ URLSession で送る。
    private func send(
        audio: Data = Data("RIFF".utf8), model: String = "haas-ja-v1.5", key: String = token,
        headers: [String: String] = [:], path: String = "/v1/audio/transcriptions", method: String = "POST"
    ) async throws -> (Int, String) {
        let server = try Server(port: 0, api: API(engine: FakeEngine(), token: token))
        let port = try await server.start { _ in }
        defer { server.stop() }
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)\(path)")!)
        request.httpMethod = method
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=B", forHTTPHeaderField: "Content-Type")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        let session = URLSession(configuration: .ephemeral)
        let (data, response) =
            method == "GET"
            ? try await session.data(for: request)
            : try await session.upload(for: request, from: voiceInkBody(audio, model: model))
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return ((response as! HTTPURLResponse).statusCode, json?["text"] as? String ?? "")
    }

    @Test func transcribes() async throws {
        #expect(try await send() == (200, "そのままの文"))
        #expect(try await send(model: "haas-ja-v1.5-clean") == (200, "整えた文"))
    }

    @Test func largeRecording() async throws {
        #expect(try await send(audio: Data("RIFF".utf8) + Data(count: 20_000_000)).0 == 200)
    }

    @Test func audioContainingLineBreaksAndDashesSurvives() throws {
        let audio = Data("RIFF\r\n--\r\n\r\n--X\r\n".utf8)
        let form = MultipartForm(contentType: "multipart/form-data; boundary=B", body: voiceInkBody(audio, model: "m"))
        #expect(form?.file == audio)
        #expect(form?.fields["language"] == "ja")
    }

    /// VoiceInk の Test ボタンは空の 1024 バイトを送り、400 を成功とみなす。
    @Test func voiceInkConnectionTestGets400() async throws {
        #expect(try await send(audio: Data(count: 1024)).0 == 400)
    }

    @Test func refusals() async throws {
        #expect(try await send(key: "wrong").0 == 401)
        #expect(try await send(audio: Data(count: 5_000_000), key: "wrong").0 == 401)
        #expect(try await send(headers: ["Origin": "https://example.com"]).0 == 403)
        #expect(try await send(audio: Data(count: 1024), model: "whisper-1").0 == 406)
        #expect(try await send(path: "/other").0 == 404)
        #expect(try await send(method: "GET").0 == 405)
        #expect(try await send(path: "/health", method: "GET").0 == 200)
    }

    @Test func foreignHostIsRefused() {
        let api = API(engine: FakeEngine(), token: token)
        let head = HTTPRequestHead(Data("GET /health HTTP/1.1\r\nHost: evil.example:8765".utf8))!
        #expect(api.reject(head)?.status == 403)
    }

    @Test func brokenRequestsAreNotParsed() {
        #expect(HTTPRequestHead(Data("hello".utf8)) == nil)
        #expect(HTTPRequestHead(Data("POST / HTTP/1.1\r\nContent-Length: 1\r\nContent-Length: 2".utf8)) == nil)
        #expect(MultipartForm(contentType: "multipart/form-data; boundary=B", body: Data("--B\r\n".utf8)) == nil)
        #expect(MultipartForm(contentType: "text/plain", body: Data()) == nil)
        let headless = Data("--B\r\n\r\nhello\r\n--B--\r\n".utf8)
        #expect(MultipartForm(contentType: "multipart/form-data; boundary=B", body: headless) == nil)
    }

    @Test func tokenIsPrivateAndStable() throws {
        let files = LocalFiles(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: files.directory) }
        try FileManager.default.createDirectory(
            at: files.directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        let first = try files.loadOrCreateToken()
        let folder = try FileManager.default.attributesOfItem(atPath: files.directory.path)[.posixPermissions] as? Int
        #expect(folder == 0o700)
        #expect(first.count == 64)
        #expect(try files.loadOrCreateToken() == first)
        let mode = try FileManager.default.attributesOfItem(atPath: files.token.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test func wordEntriesSkipCommentsAndBlanks() {
        #expect(LocalFiles.wordEntries("# 説明\n\nHaas=ハース\r\n =読みだけ\nCodex\n") == ["Haas=ハース", "Codex"])
    }
}
