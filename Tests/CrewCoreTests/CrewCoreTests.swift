import Foundation
import Testing

@testable import CrewCore

@Suite("직원")
struct EmployeeTests {
    @Test("코딩·기획·소통 세 명이고 그림과 이름이 겹치지 않는다")
    func founders() {
        let crew = Employee.founders
        #expect(crew.map(\.id) == ["coder", "planner", "communicator"])
        #expect(Set(crew.map(\.name)).count == 3 && Set(crew.map(\.character)).count == 3)
        #expect(crew.allSatisfy { $0.systemPrompt(common: "").contains($0.name) && $0.systemPrompt(common: "").contains("대화만") && $0.greeting.contains($0.name) })
    }
}

@Suite("직원 설정")
struct StaffSettingsTests {
    let coder = Employee.founders[0]

    @Test("고친 이름·역할·지침과 공통 지침이 모델에 보내는 글에 들어가고, 할 수 있는 일은 지워지지 않는다")
    func applies() {
        var settings = StaffSettings()
        #expect(settings.apply(to: coder) == coder && settings.common == Employee.defaultCommon)
        settings.set(.init(name: " 준 ", role: "백엔드", instructions: "- 짧게\n"), for: coder)
        settings.setCommon("- 영어로")
        let edited = settings.apply(to: coder)
        #expect(edited.name == "준" && edited.id == coder.id && edited.character == coder.character)
        let prompt = edited.systemPrompt(common: settings.common)
        #expect(prompt.contains("'준'") && prompt.contains("'백엔드'") && prompt.contains("- 짧게") && prompt.contains("- 영어로") && prompt.contains("대화만"))
        #expect(!prompt.contains("코코"))
        // 모두 비워도 할 수 있는 일은 남음
        settings.set(.init(name: "준", role: "백엔드", instructions: ""), for: coder)
        settings.setCommon("")
        #expect(settings.common.isEmpty && settings.apply(to: coder).systemPrompt(common: settings.common).contains("대화만"))
    }

    @Test("처음 상태로 되돌리면 저장할 것이 남지 않는다")
    func resets() {
        var settings = StaffSettings()
        settings.set(.init(name: "준", role: "백엔드", instructions: "x"), for: coder)
        settings.setCommon("y")
        settings.set(.init(coder), for: coder)
        settings.setCommon(Employee.defaultCommon)
        #expect(settings == StaffSettings())
    }

    @Test("빈 이름과 너무 긴 글은 저장하지 않게 알린다")
    func problems() {
        #expect(StaffSettings.Profile(coder).problem == nil)
        #expect(StaffSettings.Profile(name: " ", role: "a", instructions: "").problem?.contains("이름") == true)
        #expect(StaffSettings.Profile(name: "a", role: "", instructions: "").problem?.contains("역할") == true)
        #expect(StaffSettings.Profile(name: String(repeating: "가", count: 13), role: "a", instructions: "").problem != nil)
        #expect(StaffSettings.Profile(name: "a", role: "b", instructions: String(repeating: "가", count: 8001)).problem?.contains("8000") == true)
    }

    @Test("역할이나 지침을 바꾸면 처음 역할의 예시 질문을 쓰지 않고, 적어 둔 예시 질문이 있으면 그것을 쓴다")
    func examples() throws {
        var settings = StaffSettings()
        settings.set(.init(name: "준", role: coder.role, instructions: coder.instructions), for: coder)
        #expect(settings.apply(to: coder).suggestions == coder.suggestions && settings.apply(to: coder).opening == coder.opening)

        for profile in [StaffSettings.Profile(name: "준", role: "영어 선생님", instructions: coder.instructions), .init(name: "준", role: coder.role, instructions: "영어를 가르칩니다.")] {
            settings.set(profile, for: coder)
            let edited = settings.apply(to: coder)
            #expect(Set(edited.suggestions).isDisjoint(with: coder.suggestions) && !edited.greeting.contains("코드"))
        }

        settings.set(.init(name: "준", role: "영어 선생님", instructions: "x", examples: " 문장 고쳐 줘 \n\n단어 퀴즈 내 줘\n"), for: coder)
        let own = settings.apply(to: coder)
        #expect(own.suggestions == ["문장 고쳐 줘", "단어 퀴즈 내 줘"] && !own.systemPrompt(common: "").contains("퀴즈"))
        #expect(try JSONDecoder().decode(StaffSettings.self, from: JSONEncoder().encode(settings)) == settings)

        #expect(StaffSettings.Profile(name: "a", role: "b", instructions: "", examples: "1\n2\n3\n4").problem?.contains("3개") == true)
        #expect(StaffSettings.Profile(name: "a", role: "b", instructions: "", examples: String(repeating: "가", count: 41)).problem?.contains("40자") == true)
        settings.set(.init(coder), for: coder)
        #expect(settings == StaffSettings())
    }

    @Test("저장하고 다시 읽는다")
    func store() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("staff-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = StaffSettingsStore(folder: folder)
        #expect(store.load() == StaffSettings())
        var settings = StaffSettings()
        settings.set(.init(name: "준", role: "백엔드", instructions: "x"), for: coder)
        try store.save(settings)
        #expect(store.load() == settings)
    }

    @Test("지침이 바뀌면 이전 세션을 이어 가지 않는다. 예전 기록 파일도 읽는다")
    func session() throws {
        let log = ChatLog(sessionID: "s", instructions: ChatLog.fingerprint("가"))
        #expect(log.session(for: "가") == "s" && log.session(for: "나") == nil)
        let old = try JSONDecoder().decode(ChatLog.self, from: Data(#"{"sessionID":"s","messages":[]}"#.utf8))
        #expect(old.sessionID == "s" && old.session(for: "가") == nil)
    }
}

@Suite("캐릭터 세트")
struct CharacterPackTests {
    let coder = Employee.founders[0]
    let robots = CharacterPack(name: "로봇", names: ["coder": "삐삐"])

    @Test("세트의 이름은 그 세트에만 저장하고, 역할과 지침은 함께 쓴다")
    func names() throws {
        var settings = StaffSettings()
        settings.set(.init(name: "준", role: "백엔드", instructions: "x"), for: coder)
        #expect(settings.apply(to: coder).characterSet == nil)
        let robot = settings.apply(to: coder, in: robots)
        #expect(robot.name == "삐삐" && robot.role == "백엔드" && robot.characterSet == "로봇")

        settings.set(.init(name: "뽀뽀", role: "프론트", instructions: "y"), for: coder, in: robots)
        settings.characterSet = "로봇"
        #expect(settings.profile(of: coder, in: robots) == .init(name: "뽀뽀", role: "프론트", instructions: "y"))
        #expect(settings.profile(of: coder) == .init(name: "준", role: "프론트", instructions: "y"))
        #expect(try JSONDecoder().decode(StaffSettings.self, from: JSONEncoder().encode(settings)) == settings)

        // 모두 처음 상태로 되돌리면 저장할 것이 남지 않음
        settings.set(.init(coder, in: robots), for: coder, in: robots)
        settings.set(.init(coder), for: coder)
        settings.characterSet = nil
        #expect(settings == StaffSettings())
    }

    @Test("세트가 없던 때의 설정 파일도 읽는다")
    func oldFile() throws {
        let old = try JSONDecoder().decode(StaffSettings.self, from: Data(#"{"profiles":{"coder":{"name":"준","role":"백엔드","instructions":"x"}}}"#.utf8))
        #expect(old.characterSet == nil && old.profile(of: coder).name == "준")
    }

    @Test("직원 그림이 있는 하위 폴더만 세트로 본다. 이름 파일이 깨져도 그림은 쓴다")
    func list() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sets-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(CharacterPack.list(in: folder).isEmpty)
        func put(_ path: String, _ text: String = "") throws {
            let file = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        try put("coder.png")
        try put("메모/읽어 주세요.txt")
        try put("로봇/coder.png")
        try put("로봇/names.json", #"{"coder":" 삐삐 ","planner":""}"#)
        try put("공룡/planner-idle.png")
        try put("공룡/names.json", "깨짐")
        #expect(CharacterPack.list(in: folder) == [CharacterPack(name: "공룡"), robots])
    }
}

@Suite("선반 자리")
struct PlacementTests {
    @Test("화면 밖으로 나간 만큼만 안으로 옮긴다")
    func shift() {
        let area = CGRect(x: 0, y: 50, width: 1000, height: 600)
        #expect(CGRect(x: 10, y: 60, width: 400, height: 80).shift(into: area) == .zero)
        #expect(CGRect(x: 800, y: 60, width: 400, height: 80).shift(into: area) == CGVector(dx: -200, dy: 0))
        #expect(CGRect(x: -30, y: 20, width: 400, height: 80).shift(into: area) == CGVector(dx: 30, dy: 30))
        #expect(CGRect(x: 0, y: 600, width: 400, height: 80).shift(into: area) == CGVector(dx: 0, dy: -30))
    }
}

@Suite("그림")
struct PoseTests {
    @Test("개인 그림을 먼저 찾고, 없는 장면은 가까운 장면으로 대신한다")
    func files() {
        let files = Pose.work2.files(id: "coder", character: "cat")
        #expect(files.map(\.name) == ["coder-work2.png", "coder-work1.png", "coder-idle.png", "coder.png", "cat-work2.png", "cat-work1.png", "cat-idle.png"])
        #expect(files.filter(\.isCustom).count == 4)
        #expect(Pose.arrived.files(id: "coder", character: "cat").last?.name == "cat-idle.png")
    }
}

@Suite("Claude 실행")
struct ClaudeCommandTests {
    let prompt = "지침"

    @Test("도구·MCP·개인 설정을 끄고, 새 대화와 이어 가기를 구분한다")
    func arguments() throws {
        let new = ClaudeCommand.arguments(systemPrompt: prompt, session: .new("abc"))
        let tools = try #require(new.firstIndex(of: "--tools"))
        #expect(new[tools + 1] == "")
        let sources = try #require(new.firstIndex(of: "--setting-sources"))
        #expect(new[sources + 1] == "")
        #expect(new.contains("--strict-mcp-config") && new.contains("--disable-slash-commands") && new.contains("--safe-mode"))
        #expect(Array(new.suffix(2)) == ["--session-id", "abc"])
        #expect(Array(ClaudeCommand.arguments(systemPrompt: prompt, session: .resume("abc")).suffix(2)) == ["--resume", "abc"])
        #expect(!new.contains { $0.contains("dangerously") || $0.contains("bypass") })
    }

    @Test("글 속의 @파일은 읽지 못하게 막고, /로 시작하는 글은 명령이 되지 않게 한다")
    func input() throws {
        let arguments = ClaudeCommand.arguments(systemPrompt: prompt, session: .new("a"))
        let settings = try #require(arguments.firstIndex(of: "--settings"))
        let object = try #require(JSONSerialization.jsonObject(with: Data(arguments[settings + 1].utf8)) as? [String: [String: [String]]])
        #expect(object["permissions"]?["deny"] == ["Read"])
        #expect(ClaudeCommand.input("/help 뭐야") == "[메시지]\n/help 뭐야" && ClaudeCommand.input(" \n/x").hasPrefix("[메시지]"))
        #expect(ClaudeCommand.input("a/b") == "a/b")
    }

    @Test("설치 위치를 순서대로 찾고, 없으면 nil")
    func locate() {
        #expect(ClaudeCommand.locate(home: "/h") { $0 == "/opt/homebrew/bin/claude" } == "/opt/homebrew/bin/claude")
        #expect(ClaudeCommand.locate(home: "/h") { _ in true } == "/h/.local/bin/claude")
        #expect(ClaudeCommand.locate(home: "/h") { _ in false } == nil)
    }

    @Test("다른 Claude Code의 표시는 넘기지 않는다")
    func environment() {
        let result = ClaudeCommand.environment(from: ["CLAUDECODE": "1", "CLAUDE_CODE_X": "y", "HOME": "/h", "PATH": "/x"], executable: "/a/bin/claude")
        #expect(result["CLAUDECODE"] == nil && result["CLAUDE_CODE_X"] == nil && result["HOME"] == "/h")
        #expect(result["PATH"]?.hasPrefix("/a/bin:") == true)
    }
}

@Suite("답 읽기")
struct StreamTests {
    func parse(_ text: String) -> StreamEvent? { StreamEvent.parse(Data(text.utf8)) }

    @Test("글 조각·끝·실패만 읽고 생각과 나머지는 버린다")
    func events() {
        #expect(parse(#"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"안녕"}}}"#) == .text("안녕"))
        #expect(parse(#"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"음"}}}"#) == nil)
        #expect(parse(#"{"type":"result","subtype":"success","is_error":false,"result":"끝"}"#) == .finished(text: "끝"))
        #expect(parse(#"{"type":"result","subtype":"success","is_error":true,"result":"Please run /login"}"#) == .failed("Please run /login"))
        #expect(parse(#"{"type":"result","subtype":"error_during_execution","is_error":true,"errors":["No conversation found with session ID: x"]}"#) == .failed("No conversation found with session ID: x"))
        #expect(parse(#"{"type":"system"}"#) == nil && parse("깨진 줄") == nil)
    }

    @Test("한 바이트씩 와도 한글이 깨지지 않는다")
    func lines() {
        var buffer = LineBuffer()
        var lines: [String] = []
        for byte in Data("가나\n\n다라\n마".utf8) { lines += buffer.append(Data([byte])).map { String(decoding: $0, as: UTF8.self) } }
        #expect(lines == ["가나", "다라"])
        #expect(buffer.flush().map { String(decoding: $0, as: UTF8.self) } == "마" && buffer.flush() == nil)
    }

    @Test("실패를 할 수 있는 일로 바꾼다")
    func failures() {
        #expect(ChatFailure(message: "No conversation found with session ID: x") == .sessionGone)
        #expect(ChatFailure(message: "Invalid API key · Please run /login") == .signedOut)
        #expect(ChatFailure(message: "You've hit your limit") == .usageLimit)
        #expect(ChatFailure(message: " 이상한 일 ") == .other("이상한 일"))
        #expect(ChatFailure(message: "").guidance.contains("다시 보내"))
    }

    @Test("글과 코드 블록을 나누고, 받는 중이라 안 닫힌 코드도 코드로 본다")
    func parts() {
        #expect(MessagePart.split("설명\n```swift\nlet a = 1\n\nb\n```\n끝") == [.text("설명"), .code(language: "swift", "let a = 1\n\nb"), .text("끝")])
        #expect(MessagePart.split("```\nx") == [.code(language: nil, "x")])
        #expect(MessagePart.split("한 줄 ```코드``` 글") == [.text("한 줄 ```코드``` 글")])
        #expect(MessagePart.split("````md\n```\na\n```\n````") == [.code(language: "md", "```\na\n```")])
        #expect(MessagePart.split("") == [])
    }
}

@Suite("대화 기록")
struct ChatLogTests {
    @Test("저장하고 다시 읽으며, 본인만 읽을 수 있고, 깨진 파일은 덮어쓰지 않는다")
    func store() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("crew-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ChatLogStore(folder: folder)
        #expect(store.load("coder") == ChatLog())
        let log = ChatLog(sessionID: "s", messages: [ChatMessage(author: .user, text: "안녕", date: Date(timeIntervalSince1970: 1))])
        try store.save(log, for: "coder")
        #expect(store.load("coder") == log)
        let mode = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("coder.json").path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        try Data("깨짐".utf8).write(to: folder.appendingPathComponent("coder.json"))
        #expect(store.load("coder") == ChatLog())
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.hasPrefix("coder-깨짐-") })
    }

    @Test("이어 갈 세션이 없으면 최근 대화부터 한도까지 붙인다")
    func history() {
        #expect(ChatLog.promptWithHistory("새 글", history: []) == "새 글")
        let history = [ChatMessage(author: .user, text: "오래된 글"), ChatMessage(author: .employee, text: "답")]
        let all = ChatLog.promptWithHistory("새 글", history: history)
        #expect(all.contains("사용자: 오래된 글") && all.hasSuffix("새 글"))
        let short = ChatLog.promptWithHistory("새 글", history: history, limit: 10)
        #expect(short.contains("답") && !short.contains("오래된 글"))
    }
}
