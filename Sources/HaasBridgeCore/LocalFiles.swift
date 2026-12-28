import Foundation

/// 設定の置き場所。本人だけが読める。
public struct LocalFiles: Sendable {
    public let directory: URL
    public var token: URL { directory.appendingPathComponent("token") }
    public var words: URL { directory.appendingPathComponent("words.txt") }

    public static let standard = LocalFiles(
        directory: URL.applicationSupportDirectory.appendingPathComponent("voiceink-haas-bridge", isDirectory: true))

    public init(directory: URL) { self.directory = directory }

    /// 合言葉を読む。なければ作る。
    public func loadOrCreateToken() throws -> String {
        try prepareDirectory()
        if let saved = try? String(contentsOf: token, encoding: .utf8) {
            let trimmed = saved.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count >= 32 { return trimmed }
        }
        var random = SystemRandomNumberGenerator()
        let new = (0..<4).map { _ in String(format: "%016lx", random.next() as UInt64) }.joined()
        try? FileManager.default.removeItem(at: token)
        guard FileManager.default.createFile(
            atPath: token.path, contents: Data(new.utf8), attributes: [.posixPermissions: 0o600])
        else { throw CocoaError(.fileWriteUnknown) }
        return new
    }

    /// 辞書の行。空行と # の行、表記のない行は飛ばす。
    public static func wordEntries(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in
                guard let first = line.first else { return false }
                return !"#=＝".contains(first)
            }
    }

    private func prepareDirectory() throws {
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true)
        // モデルの取得で先に作られていることがあるので、作った後に必ず絞る。
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    }
}
