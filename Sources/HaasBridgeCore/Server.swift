import Foundation
import Network

/// 127.0.0.1 だけで待ち受ける、1接続1リクエストの小さな HTTP サーバー。
public final class Server: Sendable {
    static let maxHead = 16 * 1024
    /// VoiceInk の録音(16 kHz・16 bit・モノラル)で約70分。
    static let maxBody = 128 * 1024 * 1024
    static let readTimeout: TimeInterval = 30

    private let listener: NWListener
    private let api: API

    public init(port: UInt16, api: API) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        parameters.allowLocalEndpointReuse = true
        listener = try NWListener(using: parameters)
        self.api = api
    }

    /// 待ち受けを始める。始まったら実際のポート番号を返す。
    public func start(onFailure: @escaping @Sendable (Error) -> Void) async throws -> UInt16 {
        let api = self.api
        listener.newConnectionHandler = { connection in
            let queue = DispatchQueue(label: "haas-bridge.connection")
            connection.start(queue: queue)
            Task { await Self.serve(connection, queue: queue, api: api) }
        }
        let started = Once()
        return try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready:
                    if started.claim() { continuation.resume(returning: listener.port!.rawValue) }
                case .failed(let error), .waiting(let error):
                    listener.cancel()
                    if started.claim() { continuation.resume(throwing: error) } else { onFailure(error) }
                default: break
                }
            }
            listener.start(queue: DispatchQueue(label: "haas-bridge.listener"))
        }
    }

    public func stop() { listener.cancel() }

    private static func serve(_ connection: NWConnection, queue: DispatchQueue, api: API) async {
        // 途中で止まった相手をいつまでも待たない。読み終えたら外す。
        let timeout = DispatchWorkItem { connection.cancel() }
        queue.asyncAfter(deadline: .now() + readTimeout, execute: timeout)
        let response = await handle(connection, api: api) { timeout.cancel() }
        timeout.cancel()
        guard let response else { return connection.cancel() }
        connection.send(
            content: response.serialized, contentContext: .finalMessage, isComplete: true,
            completion: .contentProcessed { _ in connection.cancel() })
    }

    private static func handle(
        _ connection: NWConnection, api: API, finishedReading: () -> Void
    ) async -> HTTPResponse? {
        var data = Data()
        var end = data.range(of: HTTPRequestHead.terminator)
        while end == nil {
            guard data.count <= maxHead else { return .error(400, "ヘッダーが長すぎます") }
            guard let more = await receive(connection) else { return nil }
            data.append(more)
            end = data.range(of: HTTPRequestHead.terminator)
        }
        guard let end, let head = HTTPRequestHead(data[..<end.lowerBound]) else {
            return .error(400, "HTTP として読めません")
        }
        let rejection = api.reject(head)
        guard head.headers["transfer-encoding"] == nil else { return .error(411, "Content-Length が必要です") }
        guard let length = Int(head.headers["content-length"] ?? "0"), length >= 0 else {
            return .error(400, "Content-Length が不正です")
        }
        guard length <= maxBody else { return rejection ?? .error(413, "録音が長すぎます") }
        var body = Data(data[end.upperBound...])
        var received = body.count
        // 断る時も読み切る。途中で切ると、相手には理由が届かず通信エラーに見える。
        while received < length {
            guard let more = await receive(connection) else { return nil }
            received += more.count
            if rejection == nil { body.append(more) }
        }
        finishedReading()
        if let rejection { return rejection }
        guard body.count == length else { return .error(400, "Content-Length と本文の長さが違います") }
        return await api.respond(head, body: body)
    }

    private static func receive(_ connection: NWConnection) async -> Data? {
        await withCheckedContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { data, _, _, _ in
                continuation.resume(returning: data?.isEmpty == false ? data : nil)
            }
        }
    }
}

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false
    func claim() -> Bool {
        lock.withLock {
            defer { claimed = true }
            return !claimed
        }
    }
}
