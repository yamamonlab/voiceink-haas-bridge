import Foundation
import HaasBridgeCore
import HaasCoreML

/// Haas を1つだけ読み込み、届いた順に1件ずつ変換する。HaasTranscriber は同時に使えない。
actor HaasEngine: SpeechEngine {
    private let transcriber: HaasTranscriber
    private let wordsFile: URL
    private var last: Task<Void, Never>?
    private var words: (modified: Date, vocabulary: Vocabulary?)?

    init(model: URL, wordsFile: URL) async throws {
        transcriber = try await HaasTranscriber.load(directory: model, computeUnits: .cpuAndGPU)
        try await transcriber.prepare()
        self.wordsFile = wordsFile
        // 最初の変換だけ数秒かかるので、辞書の準備も含めて先に済ませる。
        // モデルは録音の長さごとに別の入口(windows)を持つ。
        let config = transcriber.config
        for window in config.windows {
            let samples = (window - 10) * config.mel.hop
            let noise = (0..<samples).map { _ in Float.random(in: -0.05...0.05) }
            _ = try await transcriber.transcribe(noise, vocabulary: vocabulary())
        }
    }

    func transcribe(audio: Data, removeFillers: Bool) async throws -> String {
        let previous = last
        let job = Task {
            await previous?.value
            return try await run(audio: audio, removeFillers: removeFillers)
        }
        last = Task { _ = try? await job.value }
        return try await job.value
    }

    private func run(audio: Data, removeFillers: Bool) async throws -> String {
        let samples = try Self.decode(audio)
        return try await transcriber.transcribe(
            samples, mode: removeFillers ? "intended" : "verbatim", vocabulary: vocabulary())
    }

    /// Core Audio はファイルからしか読めないので、本人だけが読める一時ファイルに置いてすぐ消す。
    private static func decode(_ audio: Data) throws -> [Float] {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(
            "\(temporaryPrefix)\(UUID().uuidString).wav")
        guard FileManager.default.createFile(
            atPath: file.path, contents: audio, attributes: [.posixPermissions: 0o600])
        else { throw CocoaError(.fileWriteUnknown) }
        defer { try? FileManager.default.removeItem(at: file) }
        do { return try loadAudio(url: file) } catch { throw UnreadableAudio() }
    }

    private static let temporaryPrefix = "haas-bridge-audio-"

    /// 変換の途中で止められた時に残った録音を消す。
    static func removeLeftovers() {
        let directory = FileManager.default.temporaryDirectory
        for name in (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        where name.hasPrefix(temporaryPrefix) && name.hasSuffix(".wav") {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    /// 辞書は、保存し直された時だけ読み直す。
    private func vocabulary() -> Vocabulary? {
        // URL の resourceValues は前の値を覚えていて、保存し直しに気づけない。
        guard let modified = try? FileManager.default.attributesOfItem(atPath: wordsFile.path)[.modificationDate] as? Date
        else { return nil }
        if let words, words.modified == modified { return words.vocabulary }
        var loaded: Vocabulary?
        do {
            let entries = LocalFiles.wordEntries(try String(contentsOf: wordsFile, encoding: .utf8))
            loaded = entries.isEmpty ? nil : try Vocabulary.parse(entries)
        } catch {
            print("辞書を読めないため、辞書なしで続けます(UTF-8 で保存してください): \(error.localizedDescription)")
        }
        words = (modified, loaded)
        return loaded
    }
}
