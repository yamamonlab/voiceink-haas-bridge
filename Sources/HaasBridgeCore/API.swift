import Foundation

/// 音声ファイルの中身を文字にするもの。本番は Haas、テストは偽物。
public protocol SpeechEngine: Sendable {
    func transcribe(audio: Data, removeFillers: Bool) async throws -> String
}

/// 音声として読めない時に投げる。VoiceInk の「Test」は壊れた音声を送り、400 が返れば成功とみなす。
public struct UnreadableAudio: Error {
    public init() {}
}

public struct API: Sendable {
    /// VoiceInk の Model Name に入れる名前。言ったとおりに書くか、「えー」や言い直しを除くか。
    public static let models = ["haas-ja-v1.5": false, "haas-ja-v1.5-clean": true]

    private let engine: any SpeechEngine
    private let token: String
    private let log: @Sendable (String) -> Void

    public init(engine: any SpeechEngine, token: String, log: @escaping @Sendable (String) -> Void = { _ in }) {
        self.engine = engine
        self.token = token
        self.log = log
    }

    /// 本文を読む前に断る理由があれば返す。
    public func reject(_ head: HTTPRequestHead) -> HTTPResponse? {
        // Web ページからの呼び出しと、名前を付け替えて localhost へ向ける攻撃を断る。
        let host = head.headers["host"].map { $0.split(separator: ":").first.map(String.init) ?? "" }
        guard host == "127.0.0.1" || host == "localhost", head.headers["origin"] == nil else {
            return .error(403, "このMacのアプリからの接続だけを受け付けます")
        }
        if head.path == "/health" {
            return head.method == "GET" ? HTTPResponse(status: 200, json: ["status": "ok"]) : .error(405, "GET だけです")
        }
        guard head.path == "/v1/audio/transcriptions" else { return .error(404, "この場所には何もありません") }
        guard head.method == "POST" else { return .error(405, "POST だけです") }
        guard Self.same(head.headers["authorization"] ?? "", "Bearer \(token)") else {
            return .error(401, "API Key が違います。haas-bridge token で入れ直してください")
        }
        return nil
    }

    public func respond(_ head: HTTPRequestHead, body: Data) async -> HTTPResponse {
        guard let form = MultipartForm(contentType: head.headers["content-type"] ?? "", body: body),
            let audio = form.file
        else { return .error(400, "音声の file がありません") }
        guard let removeFillers = Self.models[form.fields["model"] ?? ""] else {
            // 400 だと VoiceInk の Test が成功になり、404 だと URL の間違いと表示される。ほかの番号なら、この文が出る。
            return .error(406, "Model Name は \(Self.models.keys.sorted().joined(separator: " か ")) です")
        }
        let start = ContinuousClock.now
        do {
            let text = try await engine.transcribe(audio: audio, removeFillers: removeFillers)
            // 話した内容は記録しない。
            log("変換 \(audio.count / 1024) KB → \(text.count) 文字、\((ContinuousClock.now - start).formatted(.units(allowed: [.milliseconds])))")
            return HTTPResponse(status: 200, json: ["text": text])
        } catch is UnreadableAudio {
            return .error(400, "音声として読めません")
        } catch {
            log("変換に失敗: \(error)")
            return .error(500, "変換に失敗しました。haas-bridge の画面を確認してください")
        }
    }

    /// かかる時間から合言葉を推測されないよう、最後まで比べる。
    static func same(_ a: String, _ b: String) -> Bool {
        let a = Array(a.utf8), b = Array(b.utf8)
        guard a.count == b.count else { return false }
        return zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}
