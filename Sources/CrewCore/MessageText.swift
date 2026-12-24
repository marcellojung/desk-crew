import Foundation

/// 답을 글과 코드 블록으로 나눕니다. 답을 받는 중이라 닫히지 않은 코드 블록도 코드로 봅니다.
public enum MessagePart: Hashable, Sendable {
    case text(String)
    case code(language: String?, String)

    public static func split(_ message: String) -> [MessagePart] {
        var parts: [MessagePart] = []
        var lines: [Substring] = []
        var fence: (marker: String, language: String?)?

        func close(_ isCode: Bool) {
            let body = lines.joined(separator: "\n")
            lines = []
            if isCode {
                parts.append(.code(language: fence?.language, body))
            } else {
                let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { parts.append(.text(text)) }
            }
        }

        for line in message.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let marker = String(trimmed.prefix { $0 == "`" })
            if let open = fence {
                if marker.count >= open.marker.count, marker == trimmed {
                    close(true)
                    fence = nil
                } else {
                    lines.append(line)
                }
            } else if marker.count >= 3, !trimmed.dropFirst(marker.count).contains("`") {
                close(false)
                let language = trimmed.dropFirst(marker.count).trimmingCharacters(in: .whitespaces)
                fence = (marker, language.isEmpty ? nil : language)
            } else {
                lines.append(line)
            }
        }
        if fence != nil || !lines.isEmpty { close(fence != nil) }
        return parts
    }
}
