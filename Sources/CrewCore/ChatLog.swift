import CryptoKit
import Foundation

public struct ChatMessage: Codable, Hashable, Identifiable, Sendable {
    public enum Author: String, Codable, Sendable { case user, employee }

    public let id: UUID
    public let author: Author
    public var text: String
    public let date: Date
    /// 중지했거나 오류로 끝까지 받지 못한 답
    public var isPartial: Bool
    /// 이 답을 쓰면서 열어 본 자료의 원본 경로
    public var sources: [String]?

    public init(id: UUID = UUID(), author: Author, text: String, date: Date = Date(), isPartial: Bool = false, sources: [String]? = nil) {
        self.id = id
        self.author = author
        self.text = text
        self.date = date
        self.isPartial = isPartial
        self.sources = sources
    }
}

/// 직원 한 명과의 대화 기록
public struct ChatLog: Codable, Hashable, Sendable {
    /// 이어 갈 Claude 세션. 첫 답을 끝까지 받은 뒤에만 적습니다.
    public var sessionID: String?
    /// 그 세션을 시작할 때의 지침 (`fingerprint`). Claude Code는 이어 가는 세션에 처음 지침을 계속 쓰므로, 지침이 바뀌면 새 세션으로 옮깁니다.
    public var instructions: String?
    public var messages: [ChatMessage]

    public init(sessionID: String? = nil, instructions: String? = nil, messages: [ChatMessage] = []) {
        self.sessionID = sessionID
        self.instructions = instructions
        self.messages = messages
    }

    /// 이 지침으로 이어 갈 수 있는 세션
    public func session(for systemPrompt: String) -> String? {
        instructions == Self.fingerprint(systemPrompt) ? sessionID : nil
    }

    public static func fingerprint(_ systemPrompt: String) -> String {
        SHA256.hash(data: Data(systemPrompt.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// 이어 갈 세션이 없을 때 보낼 글: 화면에 남은 최근 대화를 앞에 붙입니다.
    public static func promptWithHistory(_ prompt: String, history: [ChatMessage], limit: Int = 12_000) -> String {
        var lines: [String] = []
        var size = 0
        for message in history.reversed() where !message.text.isEmpty {
            let line = (message.author == .user ? "사용자: " : "나(직원): ") + message.text
            size += line.count
            guard size <= limit else { break }
            lines.insert(line, at: 0)
        }
        guard !lines.isEmpty else { return prompt }
        return "[지금까지의 대화]\n\(lines.joined(separator: "\n\n"))\n\n[새 메시지]\n\(prompt)"
    }
}

/// 대화 기록 파일
public struct ChatLogStore: Sendable {
    public let folder: URL

    public init(folder: URL) { self.folder = folder }

    private func file(_ employee: String) -> PrivateFile { PrivateFile(url: folder.appendingPathComponent("\(employee).json")) }

    public func load(_ employee: String) -> ChatLog { file(employee).load() ?? ChatLog() }

    public func save(_ log: ChatLog, for employee: String) throws { try file(employee).save(log) }
}

/// 이 Mac에만, 본인만 읽을 수 있게 저장하는 JSON 파일
struct PrivateFile: Sendable {
    let url: URL

    /// 읽을 수 없는 파일은 덮어쓰지 않게 옆으로 옮기고 nil
    func load<Value: Decodable>() -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let value = try? JSONDecoder().decode(Value.self, from: data) { return value }
        let name = url.deletingPathExtension().lastPathComponent
        try? FileManager.default.moveItem(
            at: url, to: url.deletingLastPathComponent().appendingPathComponent("\(name)-깨짐-\(UUID().uuidString.prefix(8)).json"))
        return nil
    }

    func save(_ value: some Encodable) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
