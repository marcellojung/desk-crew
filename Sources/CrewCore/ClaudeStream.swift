import Foundation

/// `--output-format stream-json` 한 줄에서 대화창에 필요한 것
public enum StreamEvent: Hashable, Sendable {
    case text(String)
    case finished(text: String)
    case failed(String)

    public static func parse(_ line: Data) -> StreamEvent? {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return nil }
        switch object["type"] as? String {
        case "stream_event":
            guard let event = object["event"] as? [String: Any], event["type"] as? String == "content_block_delta",
                let delta = event["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                let text = delta["text"] as? String
            else { return nil }
            return .text(text)
        case "result":
            let text = object["result"] as? String ?? ""
            if object["is_error"] as? Bool == true || object["subtype"] as? String != "success" {
                let errors = (object["errors"] as? [String])?.joined(separator: "\n") ?? ""
                return .failed(text.isEmpty ? errors : text)
            }
            return .finished(text: text)
        default:
            return nil
        }
    }
}

/// 조각조각 오는 출력을 줄로 나눕니다. 한글이 조각 사이에서 잘려도 줄이 다 모인 뒤에 읽으므로 깨지지 않습니다.
public struct LineBuffer: Sendable {
    private var data = Data()

    public init() {}

    public mutating func append(_ chunk: Data) -> [Data] {
        data.append(chunk)
        var lines: [Data] = []
        while let end = data.firstIndex(of: 0x0A) {
            if end > data.startIndex { lines.append(Data(data[data.startIndex..<end])) }
            data = Data(data[data.index(after: end)...])
        }
        return lines
    }

    /// 줄바꿈 없이 끝난 마지막 줄
    public mutating func flush() -> Data? {
        defer { data = Data() }
        return data.isEmpty ? nil : data
    }
}

/// 실패를 사용자가 할 수 있는 일로 바꿉니다
public enum ChatFailure: Hashable, Sendable {
    case missingClaude
    case sessionGone
    case signedOut
    case usageLimit
    case other(String)

    public init(message: String) {
        let text = message.lowercased()
        if text.contains("no conversation found") {
            self = .sessionGone
        } else if text.contains("/login") || text.contains("authentication") || text.contains("oauth") || text.contains("not logged in") {
            self = .signedOut
        } else if text.contains("usage limit") || text.contains("rate limit") || text.contains("hit your limit") {
            self = .usageLimit
        } else {
            self = .other(String(message.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300)))
        }
    }

    public var guidance: String {
        switch self {
        case .missingClaude: "Claude Code를 찾지 못했어요. 터미널에서 claude가 실행되는지 확인해 주세요."
        case .sessionGone: "이전 대화를 이어 갈 수 없어요. 다시 보내 주세요."
        case .signedOut: "Claude Code에 로그인이 필요해요. 터미널에서 claude를 실행해 로그인해 주세요."
        case .usageLimit: "Claude 사용 한도에 닿았어요. 잠시 뒤에 다시 보내 주세요."
        case .other(let message): message.isEmpty ? "답을 받지 못했어요. 다시 보내 주세요." : "답을 받지 못했어요: \(message)"
        }
    }
}
