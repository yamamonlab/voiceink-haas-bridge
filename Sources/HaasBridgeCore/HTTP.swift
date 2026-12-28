import Foundation

public struct HTTPRequestHead: Equatable, Sendable {
    public let method: String
    public let path: String
    /// ヘッダー名は小文字。
    public let headers: [String: String]

    public static let terminator = Data("\r\n\r\n".utf8)

    /// 空行までのバイト列(空行を含まない)を読む。形が崩れていれば nil。
    public init?(_ data: Data) {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        var lines = text.components(separatedBy: "\r\n")
        let first = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: false)
        guard first.count == 3, first[2].hasPrefix("HTTP/1.") else { return nil }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":"), colon != line.startIndex else { return nil }
            let name = line[..<colon].lowercased()
            // 同じ名前が2回あると、どちらを信じるかで解釈が割れる。受け付けない。
            guard headers[name] == nil else { return nil }
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        method = String(first[0])
        path = String(first[1].split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)[0])
        self.headers = headers
    }
}

public struct HTTPResponse: Sendable {
    public let status: Int
    public let body: Data

    public init(status: Int, json: [String: Any]) {
        self.status = status
        body = (try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])) ?? Data("{}".utf8)
    }

    public static func error(_ status: Int, _ message: String) -> HTTPResponse {
        HTTPResponse(status: status, json: ["error": ["message": message]])
    }

    static let reasons = [
        200: "OK", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found",
        405: "Method Not Allowed", 406: "Not Acceptable", 411: "Length Required", 413: "Payload Too Large", 500: "Internal Server Error",
    ]

    public var serialized: Data {
        var out = Data("HTTP/1.1 \(status) \(Self.reasons[status] ?? "Error")\r\n".utf8)
        out.append(Data("Content-Type: application/json; charset=utf-8\r\n".utf8))
        out.append(Data("Content-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8))
        out.append(body)
        return out
    }
}

public struct MultipartForm: Sendable {
    public var fields: [String: String] = [:]
    public var file: Data?

    /// multipart/form-data を読む。`file` という名前の部分が音声。
    public init?(contentType: String, body: Data) {
        guard contentType.lowercased().hasPrefix("multipart/form-data"),
            let boundary = Self.parameter("boundary", in: contentType), !boundary.isEmpty
        else { return nil }
        let crlf = Data("\r\n".utf8)
        let opening = Data("--\(boundary)".utf8)
        let delimiter = crlf + opening
        guard body.starts(with: opening) else { return nil }
        var position = body.startIndex + opening.count
        while true {
            let rest = body[position...]
            if rest.starts(with: Data("--".utf8)) { return }
            guard rest.starts(with: crlf),
                let headEnd = body.range(of: HTTPRequestHead.terminator, in: (position + crlf.count)..<body.endIndex),
                let next = body.range(of: delimiter, in: headEnd.upperBound..<body.endIndex)
            else { return nil }
            let head = String(decoding: body[(position + crlf.count)..<headEnd.lowerBound], as: UTF8.self)
            let content = body[headEnd.upperBound..<next.lowerBound]
            let disposition = head.components(separatedBy: "\r\n")
                .first { $0.lowercased().hasPrefix("content-disposition:") }
            guard let disposition, let name = Self.parameter("name", in: disposition) else { return nil }
            if name == "file" {
                file = Data(content)
            } else {
                fields[name] = String(decoding: content, as: UTF8.self)
            }
            position = next.upperBound
        }
    }

    private static func parameter(_ name: String, in header: String) -> String? {
        for part in header.split(separator: ";").dropFirst() {
            let pair = part.split(separator: "=", maxSplits: 1)
            guard pair.count == 2, pair[0].trimmingCharacters(in: .whitespaces).lowercased() == name else { continue }
            return pair[1].trimmingCharacters(in: CharacterSet(charactersIn: " \""))
        }
        return nil
    }
}
