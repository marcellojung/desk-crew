import Foundation

/// 설치된 Claude Code를 대화만 할 수 있게 실행하는 방법
public enum ClaudeCommand {
    public enum Session: Hashable, Sendable {
        case new(String)
        case resume(String)
    }

    /// 도구·MCP·훅·개인 설정을 모두 끕니다. 사용자의 글은 다른 프로세스에 보이지 않게 인자가 아니라 표준 입력으로 보냅니다.
    ///
    /// 도구가 없어도 글 속의 `@파일경로`는 Claude Code가 읽어 붙이므로(2.1.355에서 확인) 읽기 거부 규칙으로 막습니다.
    /// `--disallowedTools Read`로는 막히지 않습니다.
    ///
    /// 자료를 연결한 직원은 찾아 읽는 도구만 켜고, `--restricted`로 실행 폴더(자료함) 밖과 바로가기 너머를 막습니다(2.1.358에서 확인).
    public static func arguments(systemPrompt: String, session: Session, readsReferences: Bool = false) -> [String] {
        var arguments = [
            "-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
            "--tools", readsReferences ? "Read,Grep,Glob" : "",
            "--strict-mcp-config", "--setting-sources", "", "--safe-mode", "--disable-slash-commands", "--no-chrome",
            "--system-prompt", systemPrompt,
        ]
        arguments += readsReferences ? ["--restricted", "--permission-mode", "dontAsk"] : ["--settings", #"{"permissions":{"deny":["Read"]}}"#]
        switch session {
        case .new(let id): arguments += ["--session-id", id]
        case .resume(let id): arguments += ["--resume", id]
        }
        return arguments
    }

    /// `/`로 시작하는 글이 명령으로 처리되지 않게 합니다
    public static func input(_ text: String) -> String {
        text.drop { $0.isWhitespace }.hasPrefix("/") ? "[메시지]\n" + text : text
    }

    /// Finder로 연 앱은 셸의 PATH를 모르므로 알려진 설치 위치를 찾습니다.
    public static func candidates(home: String) -> [String] {
        ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.claude/local/claude"]
    }

    public static func locate(home: String = NSHomeDirectory(), isExecutable: (String) -> Bool = FileManager.default.isExecutableFile) -> String? {
        candidates(home: home).first(where: isExecutable)
    }

    /// 다른 Claude Code 안에서 실행됐을 때의 표시는 넘기지 않습니다.
    public static func environment(from base: [String: String], executable: String) -> [String: String] {
        var environment = base.filter { !$0.key.hasPrefix("CLAUDE") }
        let folder = (executable as NSString).deletingLastPathComponent
        environment["PATH"] = "\(folder):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        return environment
    }
}
