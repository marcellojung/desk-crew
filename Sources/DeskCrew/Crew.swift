import AppKit
import CrewCore
import Foundation
import Observation

enum WorkStatus {
    case ready, working, arrived, failed

    var label: String {
        switch self {
        case .ready: "대기 중"
        case .working: "업무 중"
        case .arrived: "답변 도착"
        case .failed: "확인 필요"
        }
    }
}

/// 직원 한 명과의 대화
@MainActor
@Observable
final class Conversation: Identifiable {
    nonisolated let id: String
    private(set) var employee: Employee
    /// 모든 직원에게 붙는 지침
    private(set) var common: String
    private(set) var log: ChatLog
    /// 받는 중인 답
    private(set) var reply = ""
    private(set) var isWorking = false
    private(set) var notice: String?
    /// 보지 않은 답이 있음
    private(set) var hasNews = false
    var draft = ""

    @ObservationIgnored private let store: ChatLogStore
    @ObservationIgnored private let workspace: URL
    @ObservationIgnored private var runner: ClaudeRunner?
    /// 지금 요청의 번호. 중지한 요청의 늦은 출력을 버립니다.
    @ObservationIgnored private var turn = 0
    @ObservationIgnored var isOnScreen: () -> Bool = { false }

    init(employee: Employee, common: String, store: ChatLogStore, workspace: URL) {
        id = employee.id
        self.employee = employee
        self.common = common
        self.store = store
        self.workspace = workspace
        log = store.load(employee.id)
    }

    var status: WorkStatus {
        if isWorking { return .working }
        if notice != nil { return .failed }
        return hasNews ? .arrived : .ready
    }

    /// 설정에서 고침. 답을 받는 중이면 다음 메시지부터 적용됩니다.
    func update(employee: Employee, common: String) {
        self.employee = employee
        self.common = common
    }

    func markSeen() { if hasNews { hasNews = false } }

    func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isWorking else { return }
        let history = log.messages
        log.messages.append(ChatMessage(author: .user, text: text))
        draft = ""
        notice = nil
        save()
        ask(text, history: history)
    }

    private func ask(_ text: String, history: [ChatMessage]) {
        guard let executable = ClaudeCommand.locate() else {
            notice = ChatFailure.missingClaude.guidance
            return
        }
        turn += 1
        let turn = turn
        let systemPrompt = employee.systemPrompt(common: common)
        let resumed = log.session(for: systemPrompt)
        let session = resumed ?? UUID().uuidString.lowercased()
        reply = ""
        isWorking = true
        var outcome: StreamEvent?
        let runner = ClaudeRunner()
        self.runner = runner
        do {
            try runner.start(
                executable: executable,
                arguments: ClaudeCommand.arguments(systemPrompt: systemPrompt, session: resumed.map { .resume($0) } ?? .new(session)),
                prompt: ClaudeCommand.input(resumed == nil ? ChatLog.promptWithHistory(text, history: history) : text),
                folder: workspace,
                onEvent: { [weak self] event in
                    guard let self, self.turn == turn else { return }
                    if case .text(let piece) = event { self.reply += piece } else { outcome = event }
                },
                onExit: { [weak self] code, errors in
                    guard let self, self.turn == turn else { return }
                    self.runner = nil
                    if case .finished(let final) = outcome {
                        self.finish(final.isEmpty ? self.reply : final, session: session, systemPrompt: systemPrompt)
                        return
                    }
                    var message = errors
                    if case .failed(let reason) = outcome, !reason.isEmpty { message = reason }
                    let failure = ChatFailure(message: message)
                    self.log.sessionID = nil
                    if failure == .sessionGone, resumed != nil {
                        self.ask(text, history: history)  // 화면의 대화를 붙여 새 세션으로 한 번 더
                    } else {
                        self.settle(failure: failure)
                    }
                })
        } catch {
            self.runner = nil
            settle(failure: .other(error.localizedDescription))
        }
    }

    private func finish(_ text: String, session: String, systemPrompt: String) {
        isWorking = false
        reply = ""
        guard !text.isEmpty else {
            settle(failure: .other(""))
            return
        }
        log.sessionID = session
        log.instructions = ChatLog.fingerprint(systemPrompt)
        log.messages.append(ChatMessage(author: .employee, text: text))
        hasNews = !isOnScreen()
        save()
    }

    /// 끝까지 받지 못함: 받은 데까지 남기고, 다음에는 화면의 대화를 붙여 새로 시작합니다
    private func settle(failure: ChatFailure?) {
        isWorking = false
        log.sessionID = nil
        if !reply.isEmpty { log.messages.append(ChatMessage(author: .employee, text: reply, isPartial: true)) }
        reply = ""
        notice = failure?.guidance
        save()
    }

    func stop() {
        guard isWorking else { return }
        turn += 1
        runner?.stop()
        runner = nil
        settle(failure: nil)
    }

    /// 화면의 대화를 지우고 새로 시작
    func reset() {
        stop()
        log = ChatLog()
        notice = nil
        hasNews = false
        save()
    }

    private func save() {
        do { try store.save(log, for: employee.id) } catch { notice = "대화를 저장하지 못했어요: \(error.localizedDescription)" }
    }
}

@MainActor
@Observable
final class Crew {
    let conversations: [Conversation]
    var selected: String
    private(set) var settings: StaffSettings
    /// 개인 그림 폴더에서 찾은 캐릭터 세트
    let characterSets: [CharacterPack]
    @ObservationIgnored private let characterFolder: URL
    @ObservationIgnored private let settingsStore: StaffSettingsStore

    init() {
        let environment = ProcessInfo.processInfo.environment
        let home = environment["DESKCREW_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("DeskCrew")
        let characters = home.appendingPathComponent("Characters")
        Portraits.customFolder = characters
        characterFolder = characters
        let characterSets = CharacterPack.list(in: characters)
        self.characterSets = characterSets
        let store = ChatLogStore(folder: home.appendingPathComponent("chats"))
        settingsStore = StaffSettingsStore(folder: home)
        let settings = settingsStore.load()
        self.settings = settings
        let set = characterSets.first { $0.name == settings.characterSet }
        conversations = Employee.founders.map {
            Conversation(employee: settings.apply(to: $0, in: set), common: settings.common, store: store, workspace: home.appendingPathComponent("workspace"))
        }
        selected = Employee.founders[0].id
    }

    /// 저장에 성공했을 때만 직원에게 적용합니다
    func save(_ next: StaffSettings) throws {
        try settingsStore.save(next)
        settings = next
        for (conversation, founder) in zip(conversations, Employee.founders) {
            conversation.update(employee: next.apply(to: founder, in: characterSet), common: next.common)
        }
    }

    /// 쓰고 있는 캐릭터 세트. 폴더가 없어졌으면 기본 캐릭터(nil)로 봅니다.
    var characterSet: CharacterPack? { characterSets.first { $0.name == settings.characterSet } }

    /// 캐릭터 세트를 바꿈 (nil이면 기본 캐릭터)
    func choose(_ set: String?) throws {
        var next = settings
        next.characterSet = set
        try save(next)
    }

    /// 개인 그림 폴더를 Finder로 엽니다. 처음이면 만듭니다.
    func openCharacterFolder() {
        try? FileManager.default.createDirectory(at: characterFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(characterFolder)
    }

    var current: Conversation { conversations.first { $0.id == selected } ?? conversations[0] }
}
