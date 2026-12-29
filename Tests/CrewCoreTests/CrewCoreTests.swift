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

@Suite("분야")
struct FieldTests {
    @Test("분야마다 저장할 수 있는 역할·지침·예시 질문이 있고, 골라도 이름과 자료 폴더는 그대로다")
    func templates() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fields = try Field.load(root.appendingPathComponent("Resources/fields.json"))
        #expect(fields.count >= 2 && Set(fields.map(\.name)).count == fields.count)
        for field in fields {
            var profile = StaffSettings.Profile(Employee.founders[0])
            profile.references = ["/자료"]
            profile.adopt(field)
            #expect(profile.problem == nil && profile.name == "코코" && profile.references == ["/자료"], "\(field.name)")
            #expect(profile.exampleLines == field.examples && !field.references.isEmpty, "\(field.name)")
        }
    }
}

@Suite("참고 자료")
struct ReferenceTests {
    /// 시험이 끝나면 지우는 빈 폴더
    final class Sandbox {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("reference-\(UUID().uuidString)")
        deinit { try? FileManager.default.removeItem(at: folder) }

        @discardableResult
        func put(_ path: String, _ data: Data) throws -> URL {
            let file = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file)
            return file
        }

        @discardableResult
        func put(_ path: String, _ text: String) throws -> URL { try put(path, Data(text.utf8)) }

        /// XML을 압축해 문서를 만듭니다
        func document(_ path: String, _ entries: [String: String]) throws -> URL {
            let parts = "parts-\(UUID().uuidString)", file = folder.appendingPathComponent(path)
            for (name, text) in entries { try put("\(parts)/\(name)", text) }
            let zip = Process()
            zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            zip.arguments = ["-q", "-r", file.path, "."]
            zip.currentDirectoryURL = folder.appendingPathComponent(parts)
            try zip.run()
            zip.waitUntilExit()
            try FileManager.default.removeItem(at: folder.appendingPathComponent(parts))
            return file
        }
    }

    func text(_ file: URL) throws -> String { try DocumentText.read(file, as: #require(DocumentText.kind(of: file))) }

    @Test("워드·파워포인트·한글 문서의 문단과 표를 읽는다")
    func paragraphs() throws {
        let box = Sandbox()
        let word = try box.document("규정.docx", ["word/document.xml": """
            <w:document xmlns:w="w"><w:body><w:p><w:r><w:t>연차 </w:t></w:r><w:r><w:t>규정</w:t></w:r></w:p>
            <w:tbl><w:tr><w:tc><w:p><w:r><w:t>1년차</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>11일</w:t></w:r></w:p></w:tc></w:tr></w:tbl></w:body></w:document>
            """])
        #expect(try text(word) == "연차 규정\n1년차 | 11일 | \n")
        let slide = { (text: String) in "<p:sld xmlns:p=\"p\" xmlns:a=\"a\"><a:p><a:r><a:t>\(text)</a:t></a:r></a:p></p:sld>" }
        let slides = try box.document("소개.pptx", ["ppt/slides/slide10.xml": slide("끝"), "ppt/slides/slide2.xml": slide("처음"), "ppt/slides/_rels/slide2.xml.rels": "<x/>"])
        #expect(try text(slides) == "[슬라이드 1]\n처음\n\n\n[슬라이드 2]\n끝\n")
        let hangul = try box.document("공문.hwpx", ["Contents/section0.xml": "<hs:sec xmlns:hs=\"s\" xmlns:hp=\"p\"><hp:p><hp:run><hp:t>시행일</hp:t></hp:run></hp:p></hs:sec>"])
        #expect(try text(hangul) == "시행일\n")
    }

    @Test("엑셀은 시트 이름과 열 자리를 지키고, 날짜는 날짜로 읽는다")
    func sheets() throws {
        let box = Sandbox()
        let book = try box.document("비용.xlsx", [
            "xl/workbook.xml": "<workbook xmlns:r=\"r\"><sheets><sheet name=\"비용\" sheetId=\"1\" r:id=\"rId7\"/></sheets></workbook>",
            "xl/_rels/workbook.xml.rels": "<Relationships><Relationship Id=\"rId7\" Target=\"worksheets/sheet1.xml\"/></Relationships>",
            "xl/sharedStrings.xml": "<sst><si><t>날짜</t></si><si><r><t>금</t></r><r><t>액</t></r><rPh><t>읽는 법</t></rPh></si></sst>",
            "xl/styles.xml": "<styleSheet><numFmts><numFmt numFmtId=\"170\" formatCode=\"yyyy&quot;년&quot; m\"/><numFmt numFmtId=\"171\" formatCode=\"[Red]#,##0&quot;day&quot;\"/></numFmts><cellXfs><xf numFmtId=\"0\"/><xf numFmtId=\"14\"/><xf numFmtId=\"170\"/><xf numFmtId=\"171\"/></cellXfs></styleSheet>",
            "xl/worksheets/sheet1.xml": """
                <worksheet><sheetData><row><c r="A1" t="s"><v>0</v></c><c r="C1" t="s"><v>1</v></c></row>
                <row><c r="A2" s="1"><v>46000</v></c><c r="B2" s="2"><v>46000.5</v></c><c r="C2" s="3"><v>3700</v></c><c r="D2"/></row><row/></sheetData></worksheet>
                """,
        ])
        #expect(try text(book) == "[시트 비용]\n날짜 |  | 금액\n2025-12-09 | 2025-12-09 12:00 | 3700")
    }

    @Test("윈도우에서 만든 한글 글 파일도 읽고, 그림·비밀 열쇠·깨진 문서는 읽지 않는다")
    func plain() throws {
        let box = Sandbox()
        let korean = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosKorean.rawValue)))
        let windows = try box.put("메모.txt", #require("환불 규정".data(using: korean)))
        let wide = try box.put("메모2.txt", #require("환불".data(using: .utf16)))
        #expect(try text(windows) == "환불 규정")
        #expect(try text(wide) == "환불")
        for file in [try box.put("로고.png", Data([0x89, 0x50, 0, 1])), try box.put("server.pem", "KEY"), try box.put("id_rsa", "KEY")] {
            #expect(DocumentText.kind(of: file) == nil, "\(file.lastPathComponent)")
        }
        let broken = try box.put("깨짐.docx", "아님")
        #expect(throws: DocumentText.Unreadable.self) { try text(broken) }
        let lines = DocumentText.wrap(String(repeating: "낱말 ", count: 200) + "\n짧은 줄").split(separator: "\n")
        #expect(lines.allSatisfy { $0.count <= 300 } && lines.last == "짧은 줄" && lines.count == 3)
    }

    @Test("자료함은 바뀐 것만 다시 바꾸고, 숨긴 파일과 바로가기는 빼며, 원본은 그대로 둔다")
    func sync() throws {
        let box = Sandbox(), manager = FileManager.default
        try box.put("밖/비밀.txt", "비밀")
        try box.put("원본/요금.txt", "3,700원")
        try box.put("원본/하위/공문.rtf", #"{\rtf1 hello}"#)
        try box.put("원본/.env", "PASSWORD=1")
        try box.put("원본/node_modules/a.js", "x")
        try box.put("원본/로고.png", Data([0, 1]))
        let source = box.folder.appendingPathComponent("원본")
        try manager.createSymbolicLink(at: source.appendingPathComponent("바로가기.txt"), withDestinationURL: box.folder.appendingPathComponent("밖/비밀.txt"))
        try manager.createSymbolicLink(at: source.appendingPathComponent("바로가기"), withDestinationURL: box.folder.appendingPathComponent("밖"))
        let library = ReferenceLibrary(folder: box.folder.appendingPathComponent("자료함")), sources = [source.path]
        func files() -> Set<String> { Set((manager.enumerator(atPath: library.folder.path)?.allObjects as? [String] ?? []).filter { ($0 as NSString).pathExtension != "" }) }

        #expect(try library.sync(sources).isEmpty)
        #expect(files() == ["원본/요금.txt", "원본/하위/공문.rtf.txt", "원본/_읽지 못한 파일.txt"])
        #expect(try String(contentsOf: library.folder.appendingPathComponent("원본/_읽지 못한 파일.txt"), encoding: .utf8).contains("로고.png"))

        // 읽은 사본에서 원본 찾기
        func original(_ path: String) -> String? { library.original(of: library.folder.appendingPathComponent(path).path, in: sources) }
        #expect(original("원본/요금.txt") == source.appendingPathComponent("요금.txt").path)
        #expect(original("원본/하위/공문.rtf.txt") == source.appendingPathComponent("하위/공문.rtf").path)
        #expect(original("원본/_읽지 못한 파일.txt") == nil && original("원본/../../밖/비밀.txt") == nil)

        var converted = 0
        try library.sync(sources) { _, _ in converted += 1 }
        #expect(converted == 0)
        try "4,000원".write(to: source.appendingPathComponent("요금.txt"), atomically: true, encoding: .utf8)
        try manager.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 5)], ofItemAtPath: source.appendingPathComponent("요금.txt").path)
        try manager.removeItem(at: source.appendingPathComponent("하위/공문.rtf"))
        try library.sync(sources) { _, _ in converted += 1 }
        #expect(converted == 1 && files() == ["원본/요금.txt", "원본/_읽지 못한 파일.txt"])
        #expect(try String(contentsOf: library.folder.appendingPathComponent("원본/요금.txt"), encoding: .utf8) == "4,000원")

        // 폴더가 없어지면 알리고, 연결을 끊으면 사본을 지움
        #expect(try library.sync(sources + ["/없는/폴더"]) == ["폴더"])
        try library.sync([])
        #expect(files().isEmpty && manager.fileExists(atPath: source.appendingPathComponent("요금.txt").path))
    }

    @Test("이름이 같은 폴더는 번호로 나누고, 홈 전체나 시스템 폴더는 연결하지 못한다")
    func folders() {
        #expect(ReferenceFolder.names(["/a/자료", "/b/자료", "/c/규정"]) == ["자료", "자료 2", "규정"])
        let home = URL(fileURLWithPath: "/Users/a")
        for path in ["/", "/Users", "/Users/a", "/Users/a/Library/Mail"] { #expect(ReferenceFolder.problem(URL(fileURLWithPath: path), home: home) != nil, "\(path)") }
        for path in ["/Users/a/Documents/자료", "/Volumes/USB", "/Users/ab"] { #expect(ReferenceFolder.problem(URL(fileURLWithPath: path), home: home) == nil, "\(path)") }
    }

    @Test("연결한 직원만 자료를 읽을 수 있다고 알리고, 공통 자료는 모두가 함께 쓴다")
    func settings() throws {
        let (coder, planner) = (Employee.founders[0], Employee.founders[1])
        var settings = StaffSettings()
        settings.set(.init(name: "코코", role: coder.role, instructions: coder.instructions, references: ["/a/규정", "/공통"]), for: coder)
        #expect(settings.apply(to: planner).systemPrompt(common: "").contains("대화만") && settings.apply(to: planner).references.isEmpty)
        settings.sharedReferences = ["/공통"]
        #expect(settings.apply(to: coder).references == ["/a/규정", "/공통"] && settings.apply(to: planner).references == ["/공통"])
        let prompt = settings.apply(to: coder).systemPrompt(common: "", missing: ["공통"])
        #expect(prompt.contains("안에 있습니다: '규정'\n") && prompt.contains("열 수 없습니다") && !prompt.contains("대화만"))
        #expect(settings.apply(to: coder).suggestions == coder.suggestions)
        #expect(try JSONDecoder().decode(StaffSettings.self, from: JSONEncoder().encode(settings)) == settings)
        settings.sharedReferences = []
        settings.set(.init(coder), for: coder)
        #expect(settings == StaffSettings())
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

    @Test("자료를 연결한 직원은 읽는 도구만 쓰고 자료함 밖은 읽지 못한다")
    func references() throws {
        let arguments = ClaudeCommand.arguments(systemPrompt: prompt, session: .new("a"), readsReferences: true)
        let tools = try #require(arguments.firstIndex(of: "--tools"))
        #expect(arguments[tools + 1] == "Read,Grep,Glob" && arguments.contains("--restricted") && arguments.contains("dontAsk"))
        #expect(arguments.contains("--safe-mode") && arguments.contains("--strict-mcp-config") && !arguments.contains("--add-dir"))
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

    @Test("자료를 찾고 여는 중인지와, 실제로 연 자료를 읽는다")
    func references() {
        #expect(parse(#"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Read","input":{"file_path":"/a/요금표.pdf.txt"}}]}}"#) == .looking("‘요금표.pdf’ 읽는 중"))
        #expect(parse(#"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Grep","input":{"pattern":"요금"}}]}}"#) == .looking("자료에서 찾는 중"))
        #expect(parse(#"{"type":"assistant","message":{"content":[{"type":"text","text":"답"}]}}"#) == nil)
        #expect(parse(#"{"type":"user","message":{},"tool_use_result":{"type":"text","file":{"filePath":"/a/요금표.pdf.txt","content":"x"}}}"#) == .read("/a/요금표.pdf.txt"))
        #expect(parse(#"{"type":"user","message":{},"tool_use_result":"Error: outside"}"#) == nil)
        #expect(StreamEvent.documentName("/a/메모.txt") == "메모.txt" && StreamEvent.documentName("/a/main.swift") == "main.swift")
        #expect(ChatFailure(message: "error: unknown option '--restricted'") == .outdated)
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
