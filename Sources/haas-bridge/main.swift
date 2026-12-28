import AppKit
import Foundation
import HaasBridgeCore

setvbuf(stdout, nil, _IOLBF, 0)

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let usage = """
    haas-bridge serve --model <モデルのフォルダ> [--port 8765]   VoiceInk からの録音を待つ
    haas-bridge token                                          API Key をクリップボードに入れる
    haas-bridge transcribe --model <モデルのフォルダ> [--words <辞書>] <音声>...
                                                               音声ファイルを文字にする(辞書を試す時に使う)
    """

let files = LocalFiles.standard
var arguments = Array(CommandLine.arguments.dropFirst())
let command = arguments.isEmpty ? "" : arguments.removeFirst()

switch command {
case "token":
    let token = try files.loadOrCreateToken()
    let item = NSPasteboardItem()
    item.setString(token, forType: .string)
    // クリップボード履歴アプリに残さないための印。
    item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
    NSPasteboard.general.clearContents()
    guard NSPasteboard.general.writeObjects([item]) else { fail("クリップボードに入れられませんでした") }
    print("API Key をクリップボードに入れました。VoiceInk の API Key に貼り付けてください。")

case "serve":
    var port: UInt16 = 8765
    var model: URL?
    while !arguments.isEmpty {
        let option = arguments.removeFirst()
        guard !arguments.isEmpty else { fail(usage) }
        let value = arguments.removeFirst()
        switch option {
        case "--model": model = URL(fileURLWithPath: value, isDirectory: true)
        case "--port":
            guard let number = UInt16(value), number >= 1024 else { fail("ポートは 1024〜65535 です") }
            port = number
        default: fail(usage)
        }
    }
    guard let model else { fail(usage) }
    do {
        let token = try files.loadOrCreateToken()
        HaasEngine.removeLeftovers()
        print("モデルを読み込んでいます(初回は時間がかかります)")
        let engine = try await HaasEngine(model: model, wordsFile: files.words)
        let server = try Server(port: port, api: API(engine: engine, token: token) { print($0) })
        let actual = try await server.start { fail("待ち受けが止まりました: \($0)") }
        print("準備完了 http://127.0.0.1:\(actual)/v1/audio/transcriptions")
        print("辞書 \(files.words.path)")
        while true { try await Task.sleep(for: .seconds(86_400)) }
    } catch {
        fail("起動できませんでした: \(error)")
    }

case "transcribe":
    var model: URL?
    var words = files.words
    var recordings: [URL] = []
    while !arguments.isEmpty {
        let argument = arguments.removeFirst()
        if argument == "--model" || argument == "--words" {
            guard !arguments.isEmpty else { fail(usage) }
            let path = URL(fileURLWithPath: arguments.removeFirst())
            if argument == "--model" { model = path } else { words = path }
        } else {
            recordings.append(URL(fileURLWithPath: argument))
        }
    }
    guard let model, !recordings.isEmpty else { fail(usage) }
    guard FileManager.default.fileExists(atPath: words.path) else { fail("辞書がありません: \(words.path)") }
    do {
        let engine = try await HaasEngine(model: model, wordsFile: words)
        for recording in recordings {
            print(try await engine.transcribe(audio: Data(contentsOf: recording), removeFillers: true))
        }
    } catch {
        fail("変換できませんでした: \(error)")
    }

default:
    fail(usage)
}
