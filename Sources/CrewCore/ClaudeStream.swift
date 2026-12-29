import Foundation

/// `--output-format stream-json` 한 줄에서 대화창에 필요한 것
public enum StreamEvent: Hashable, Sendable {
    case text(String)
    /// 자료를 찾거나 여는 중 (사용자에게 보여 줄 말)
    case looking(String)
    /// 열어 본 자료의 경로
    case read(String)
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
        case "assistant":
            let content = (object["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
            guard let tool = content.last(where: { $0["type"] as? String == "tool_use" }) else { return nil }
            let path = (tool["input"] as? [String: Any])?["file_path"] as? String
            return .looking(path.map { "‘\(documentName($0))’ 읽는 중" } ?? "자료에서 찾는 중")
        case "user":
            // 실패한 도구의 결과는 글이므로 여기 걸리지 않습니다
            let file = (object["tool_use_result"] as? [String: Any])?["file"] as? [String: Any]
            return (file?["filePath"] as? String).map { .read($0) }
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

    /// 글자로 바꾼 사본(`요금표.pdf.txt`)은 원본 이름으로
    static func documentName(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent, original = (name as NSString).deletingPathExtension
        return name.hasSuffix(".txt") && !(original as NSString).pathExtension.isEmpty ? original : name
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
    case outdated
    case other(String)

    public init(message: String) {
        let text = message.lowercased()
        if text.contains("no conversation found") {
            self = .sessionGone
        } else if text.contains("/login") || text.contains("authentication") || text.contains("oauth") || text.contains("not logged in") {
            self = .signedOut
        } else if text.contains("usage limit") || text.contains("rate limit") || text.contains("hit your limit") {
            self = .usageLimit
        } else if text.contains("unknown option") {
            self = .outdated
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
        case .outdated: "설치된 Claude Code가 이 기능을 몰라요. 터미널에서 claude update를 실행한 뒤 다시 보내 주세요."
        case .other(let message): message.isEmpty ? "답을 받지 못했어요. 다시 보내 주세요." : "답을 받지 못했어요: \(message)"
        }
    }
}
