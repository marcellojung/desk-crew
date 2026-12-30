import AppKit
import CrewCore
import SwiftUI

/// 설정 창에서 고치는 중인 내용. 저장을 누르기 전에는 직원에게 적용하지 않습니다.
@MainActor
@Observable
final class SettingsModel {
    static let commonID = "common"

    let crew: Crew
    var selected = Employee.founders[0].id
    var profiles: [String: StaffSettings.Profile] = [:]
    var common = ""
    var sharedReferences: [String] = []
    var saveError: String?

    init(crew: Crew) {
        self.crew = crew
        reload()
    }

    /// 저장된 내용으로 되돌리기
    func reload() {
        for founder in Employee.founders { profiles[founder.id] = crew.settings.profile(of: founder, in: crew.characterSet) }
        common = crew.settings.common
        sharedReferences = crew.settings.sharedReferences
        saveError = nil
    }

    func isEdited(_ id: String) -> Bool {
        guard let founder = Employee.founders.first(where: { $0.id == id }) else {
            return common != crew.settings.common || sharedReferences != crew.settings.sharedReferences
        }
        return profiles[id] != crew.settings.profile(of: founder, in: crew.characterSet)
    }

    var hasEdits: Bool { Employee.founders.contains { isEdited($0.id) } || isEdited(Self.commonID) }

    func problem(_ id: String) -> String? {
        id == Self.commonID ? StaffSettings.problem(instructions: common) : profiles[id]?.problem
    }

    /// 처음으로 저장할 수 없는 항목
    private var blocked: String? {
        (Employee.founders.map(\.id) + [Self.commonID]).first { problem($0) != nil }
    }

    @discardableResult
    func save() -> Bool {
        if let blocked {
            selected = blocked
            return false
        }
        var next = crew.settings
        for founder in Employee.founders { if let profile = profiles[founder.id] { next.set(profile, for: founder, in: crew.characterSet) } }
        next.setCommon(common)
        next.sharedReferences = sharedReferences
        do {
            try crew.save(next)
            reload()
            return true
        } catch {
            saveError = "저장하지 못했어요: \(error.localizedDescription)"
            return false
        }
    }

    func isDefault(_ id: String) -> Bool {
        guard let founder = Employee.founders.first(where: { $0.id == id }) else { return common == Employee.defaultCommon && sharedReferences.isEmpty }
        return profiles[id] == StaffSettings.Profile(founder, in: crew.characterSet)
    }

    /// 처음 상태를 입력칸에 채움 (저장해야 적용)
    func fillDefault(_ id: String) {
        if let founder = Employee.founders.first(where: { $0.id == id }) {
            profiles[id] = StaffSettings.Profile(founder, in: crew.characterSet)
        } else {
            common = Employee.defaultCommon
            sharedReferences = []
        }
    }
}

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let window: NSWindow
    let model: SettingsModel

    init(crew: Crew) {
        model = SettingsModel(crew: crew)
        window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 720, height: 680), styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: true)
        super.init()
        window.title = "Desk Crew 설정"
        window.isReleasedWhenClosed = false
        window.contentMinSize = CGSize(width: 620, height: 460)
        window.contentView = NSHostingView(rootView: SettingsView(model: model, chooseSet: { [weak self] in self?.chooseSet($0) }))
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("settings")
    }

    /// 자체 점검용
    var content: NSView? { window.contentView }

    func open(_ id: String?) {
        if let id { model.selected = id }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// 캐릭터 세트를 바로 바꿉니다. 이름이 세트마다 다르므로 고치던 내용부터 정리합니다.
    func chooseSet(_ set: String?) {
        guard set != model.crew.characterSet?.name, confirmDiscard() else { return }
        do {
            try model.crew.choose(set)
            model.reload()
        } catch {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = "캐릭터 세트를 바꾸지 못했어요"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    /// 저장하지 않은 내용이 있으면 묻습니다. 닫거나 종료해도 되면 true.
    func confirmDiscard() -> Bool {
        guard model.hasEdits else { return true }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "고친 내용을 저장할까요?"
        alert.informativeText = "저장하지 않으면 고친 내용이 사라져요."
        alert.addButton(withTitle: "저장")
        alert.addButton(withTitle: "취소")
        alert.addButton(withTitle: "저장 안 함").hasDestructiveAction = true
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if model.save() { return true }
            open(nil)  // 저장할 수 없는 항목을 보여 줌
            return false
        case .alertThirdButtonReturn:
            model.reload()
            return true
        default:
            return false
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { confirmDiscard() }
}

/// 캐릭터 세트 고르기
struct CharacterPackPicker: View {
    let crew: Crew
    let choose: (String?) -> Void

    var body: some View {
        Picker("캐릭터 세트", selection: Binding(get: { crew.characterSet?.name }, set: { choose($0) })) {
            Text("기본 캐릭터").tag(String?.none)
            ForEach(crew.characterSets) { Text($0.name).tag(String?.some($0.name)) }
        }
    }
}

/// 선반과 메뉴바의 캐릭터 세트 메뉴. 세트가 없어도 그림 넣을 곳을 찾을 수 있게 언제나 보입니다.
struct CharacterPackMenu: View {
    let crew: Crew
    let choose: (String?) -> Void

    var body: some View {
        Menu("캐릭터 세트") {
            CharacterPackPicker(crew: crew, choose: choose).pickerStyle(.inline).labelsHidden()
            Divider()
            Button("그림 폴더 열기…") { crew.openCharacterFolder() }
        }
    }
}

struct SettingsView: View {
    @Bindable var model: SettingsModel
    let chooseSet: (String?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                sidebar
                Divider()
                GeometryReader { area in
                    ScrollView {
                        Group {
                            if model.selected == SettingsModel.commonID { commonForm } else { employeeForm }
                        }
                        .padding(18)
                        .frame(minHeight: area.size.height, alignment: .topLeading)
                    }
                }
                .id(model.selected)
            }
            Divider()
            footer
        }
    }

    private var sidebar: some View {
        VStack(spacing: 4) {
            ForEach(model.crew.conversations) { conversation in
                SidebarRow(title: conversation.employee.name, detail: conversation.employee.role, isEdited: model.isEdited(conversation.id), isSelected: model.selected == conversation.id) {
                    model.selected = conversation.id
                } icon: {
                    CharacterView(employee: conversation.employee)
                }
            }
            SidebarRow(title: "모든 직원", detail: "공통 지침과 자료", isEdited: model.isEdited(SettingsModel.commonID), isSelected: model.selected == SettingsModel.commonID) {
                model.selected = SettingsModel.commonID
            } icon: {
                Image(systemName: "person.3.fill").font(.system(size: 18)).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .leading, spacing: 4) {
                Text("캐릭터 세트").font(.system(size: 11)).foregroundStyle(.secondary)
                CharacterPackPicker(crew: model.crew, choose: chooseSet).labelsHidden()
                Button("그림 폴더 열기…") { model.crew.openCharacterFolder() }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
                    .help("이 폴더에 세트 폴더를 넣고 앱을 다시 켜면 목록에 나와요.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
        .padding(10)
        .frame(width: 190)
    }

    private var profile: Binding<StaffSettings.Profile> {
        let id = model.selected
        return Binding(
            get: { model.profiles[id] ?? .init(name: "", role: "", instructions: "") },
            set: { model.profiles[id] = $0 })
    }

    private var employeeForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("이름").font(.headline)
                    TextField("이름", text: profile.name).textFieldStyle(.roundedBorder).accessibilityLabel("이름")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("역할").font(.headline)
                    TextField("역할", text: profile.role).textFieldStyle(.roundedBorder).accessibilityLabel("역할")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("분야").font(.headline)
                    Menu("고르기") {
                        ForEach(model.crew.fields) { field in
                            Button(field.name) { profile.wrappedValue.adopt(field) }
                        }
                    }
                    .fixedSize()
                    .help("분야에 맞는 역할, 지침, 예시 질문으로 채워요. 저장해야 적용돼요.")
                }
            }
            editor("지침", detail: "내 상황, 원하는 답의 형식, 하지 말아야 할 것을 적어 주세요. 한 줄에 하나씩 적으면 잘 지켜요.", text: profile.instructions)
            ReferencePicker(
                detail: "연결한 폴더의 글을 찾아 읽고 답해요. 원본은 고치지 않아요. 넣으면 좋은 것: \(suggestedReferences).",
                folders: Binding(get: { profile.wrappedValue.references ?? [] }, set: { profile.wrappedValue.references = $0.isEmpty ? nil : $0 }))
            examplesEditor
        }
    }

    private var suggestedReferences: String {
        model.crew.fields.first { $0.role == profile.wrappedValue.role }?.references ?? "늘 찾아보는 규정, 양식, 잘 쓴 결과물"
    }

    private var examplesEditor: some View {
        let text = Binding(get: { profile.wrappedValue.examples ?? "" }, set: { profile.wrappedValue.examples = $0.isEmpty ? nil : $0 })
        let automatic = Employee.founders.first { $0.id == model.selected }?.applying(profile.wrappedValue).suggestions ?? []
        return VStack(alignment: .leading, spacing: 4) {
            Text("예시 질문").font(.headline)
            Text("빈 대화창에 보여요. 한 줄에 하나씩 \(StaffSettings.examplesLimit)개까지 적고, 비워 두면 아래 흐린 글처럼 알아서 보여 줘요.").font(.caption).foregroundStyle(.secondary)
            TextEditor(text: text)
                .font(.system(size: 13))
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(height: 66)
                .overlay(alignment: .topLeading) {
                    if text.wrappedValue.isEmpty {
                        Text(automatic.joined(separator: "\n"))
                            .font(.system(size: 13))
                            .foregroundStyle(.tertiary)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 13)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)) }
                .accessibilityLabel("예시 질문")
        }
    }

    private var commonForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            editor("모든 직원 공통 지침", detail: "세 직원 모두에게 직원별 지침과 함께 적용돼요. 말투나 답의 길이처럼 공통으로 원하는 것을 적어 주세요.", text: $model.common)
            ReferencePicker(detail: "세 직원이 모두 읽는 자료예요. 회사 소개나 용어집처럼 함께 쓰는 것을 연결하세요.", folders: $model.sharedReferences)
        }
    }

    private func editor(_ title: String, detail: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text("\(text.wrappedValue.count) / \(StaffSettings.instructionsLimit)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            Text(detail).font(.caption).foregroundStyle(.secondary)
            TextEditor(text: text)
                .font(.system(size: 13))
                .lineSpacing(3)
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(minHeight: 150)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)) }
                .accessibilityLabel(title)
            Label("지침과 직원이 읽은 자료는 Claude로 전송돼요. 비밀번호나 고객 정보는 넣지 마세요.", systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button("처음 상태로") { model.fillDefault(model.selected) }
                .disabled(model.isDefault(model.selected))
                .help("입력칸을 처음 내용으로 채워요. 저장해야 적용돼요.")
            Spacer()
            if let problem = model.saveError ?? model.problem(model.selected) {
                Text(problem).font(.callout).foregroundStyle(.red)
            } else {
                Text(model.hasEdits ? "저장하면 다음 메시지부터 적용돼요" : "저장됨").font(.callout).foregroundStyle(.secondary)
            }
            Button("취소") { model.reload() }.disabled(!model.hasEdits)
            Button("저장") { model.save() }
                .keyboardShortcut("s")
                .buttonStyle(.borderedProminent)
                .disabled(!model.hasEdits)
        }
        .padding(12)
    }
}

private struct SidebarRow<Icon: View>: View {
    let title: String
    let detail: String
    let isEdited: Bool
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let icon: Icon

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                icon.frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if isEdited { Circle().fill(.orange).frame(width: 7, height: 7) }
            }
            .padding(6)
            .background(isSelected ? Color.accentPurple.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(detail)\(isEdited ? ", 저장하지 않음" : "")")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, action)
    }
}
