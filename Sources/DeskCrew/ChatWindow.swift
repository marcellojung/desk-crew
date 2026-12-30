import AppKit
import CrewCore
import SwiftUI

@MainActor
final class ChatWindow: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let crew: Crew

    init(crew: Crew, openSettings: @escaping (String) -> Void) {
        self.crew = crew
        window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 820, height: 580), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: true)
        super.init()
        window.title = "Desk Crew"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.contentMinSize = CGSize(width: 640, height: 420)
        window.contentView = NSHostingView(rootView: ChatView(crew: crew, openSettings: openSettings))
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("chat")
        for conversation in crew.conversations {
            conversation.isOnScreen = { [weak self] in self?.window.isKeyWindow == true && crew.selected == conversation.id }
        }
    }

    /// 자체 점검용
    var content: NSView? { window.contentView }

    func open(_ employee: String) {
        crew.selected = employee
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        crew.current.markSeen()
    }

    func windowDidBecomeKey(_ notification: Notification) { crew.current.markSeen() }
}

struct ChatView: View {
    @Bindable var crew: Crew
    let openSettings: (String) -> Void

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 8) {
                ForEach(crew.conversations) { conversation in
                    StaffCard(conversation: conversation, isSelected: crew.selected == conversation.id) {
                        crew.selected = conversation.id
                        conversation.markSeen()
                    }
                }
                Spacer()
            }
            .padding(12)
            .padding(.top, 28)
            .frame(width: 212)
            .background(.black.opacity(0.22))
            ConversationView(conversation: crew.current, openSettings: openSettings).id(crew.selected)
        }
        .background(.ultraThinMaterial)
        .ignoresSafeArea()
    }
}

private struct StaffCard: View {
    let conversation: Conversation
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let person = conversation.employee
        Button(action: action) {
            HStack(spacing: 8) {
                CharacterView(employee: person, status: conversation.status).frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(person.name).font(.system(size: 14, weight: .bold))
                    Text(person.role).font(.system(size: 11)).foregroundStyle(.secondary)
                    StatusPill(status: conversation.status)
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .background(isSelected ? Color.accentPurple.opacity(0.42) : .white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(person.name), \(person.role), \(conversation.status.label)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, action)
    }
}

extension Color {
    static let accentPurple = Color(red: 0.46, green: 0.4, blue: 0.93)
}

private struct ConversationView: View {
    @Bindable var conversation: Conversation
    let openSettings: (String) -> Void
    @State private var confirmingReset = false
    @State private var composerHeight: CGFloat = 20

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.4)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if conversation.log.messages.isEmpty { welcome }
                    ForEach(conversation.log.messages) { Bubble(message: $0) }
                    if conversation.isWorking {
                        if conversation.reply.isEmpty {
                            Label(conversation.activity ?? "생각하고 있어요", systemImage: conversation.activity == nil ? "ellipsis.bubble" : "doc.text.magnifyingglass")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        } else {
                            Bubble(message: ChatMessage(author: .employee, text: conversation.reply), isLive: true)
                        }
                    }
                    if let notice = conversation.notice {
                        Label(notice, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                            .textSelection(.enabled)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(conversation.log.messages.isEmpty ? .top : .bottom)
            composer
        }
        .confirmationDialog("\(conversation.employee.name) 대화를 지울까요?", isPresented: $confirmingReset) {
            Button("지우고 새로 시작", role: .destructive) { conversation.reset() }
            Button("취소", role: .cancel) {}
        } message: {
            Text("이 창의 대화 기록이 지워지고 되돌릴 수 없어요.")
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(conversation.employee.name).font(.system(size: 15, weight: .bold))
            Text(conversation.employee.role).font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer()
            Button("지침", systemImage: "slider.horizontal.3") { openSettings(conversation.id) }
                .labelStyle(.titleAndIcon)
                .buttonStyle(.borderless)
                .help("이름, 분야, 지침, 참고 자료 고치기")
            Button("새 대화", systemImage: "square.and.pencil") { confirmingReset = true }
                .labelStyle(.titleAndIcon)
                .buttonStyle(.borderless)
                .disabled(conversation.log.messages.isEmpty)
        }
        .padding(.horizontal, 16)
        .frame(height: 46)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 10) {
            CharacterView(employee: conversation.employee).frame(width: 132, height: 132)
            Text(conversation.employee.greeting).font(.system(size: 14))
            ForEach(conversation.employee.suggestions, id: \.self) { text in
                Button(text) { conversation.draft = text + "\n" }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            }
            references
        }
    }

    @ViewBuilder private var references: some View {
        let folders = ReferenceFolder.names(conversation.employee.references)
        if folders.isEmpty {
            Button("내 자료 폴더를 연결하면 그 자료로 답해요", systemImage: "folder.badge.plus") { openSettings(conversation.id) }
                .buttonStyle(.link)
                .font(.system(size: 12))
        } else {
            Label("연결한 자료: \(folders.joined(separator: ", "))", systemImage: "folder")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Composer(text: $conversation.draft, height: $composerHeight, label: "\(conversation.employee.name)에게 보낼 메시지") {
                conversation.send(conversation.draft)
            }
            .frame(height: composerHeight)
            .overlay(alignment: .topLeading) {
                if conversation.draft.isEmpty {
                    Text("메시지를 입력하세요. 줄바꿈은 ⇧↩").font(.system(size: 13)).foregroundStyle(.tertiary).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .padding(10)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            if conversation.isWorking {
                Button("중지", systemImage: "stop.fill") { conversation.stop() }.controlSize(.large)
            } else {
                Button("전송") { conversation.send(conversation.draft) }
                    .buttonStyle(.borderedProminent)
                    .tint(.accentPurple)
                    .controlSize(.large)
                    .disabled(conversation.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(12)
    }
}

private struct Bubble: View {
    let message: ChatMessage
    var isLive = false

    var body: some View {
        let mine = message.author == .user
        VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 8) {
                if mine {
                    Text(message.text).textSelection(.enabled)
                } else {
                    ForEach(Array(MessagePart.split(message.text).enumerated()), id: \.offset) { _, part in
                        switch part {
                        case .text(let text): Text(Self.styled(text)).textSelection(.enabled)
                        case .code(let language, let code): CodeBlock(language: language, code: code)
                        }
                    }
                }
            }
            .font(.system(size: 13))
            .lineSpacing(3)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(mine ? Color.accentPurple.opacity(0.75) : .white.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            if let sources = message.sources {
                SourceList(paths: sources)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
            if !mine, !isLive {
                HStack(spacing: 8) {
                    if message.isPartial { Text("끝까지 받지 못한 답이에요") }
                    CopyButton(text: message.text)
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: 560, alignment: mine ? .trailing : .leading)
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }

    /// 굵게·코드 같은 줄 안 서식과 목록 점만 보여 줍니다
    static func styled(_ text: String) -> AttributedString {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            let indent = line.prefix { $0 == " " }
            let rest = line.dropFirst(indent.count)
            return rest.hasPrefix("- ") || rest.hasPrefix("* ") ? indent + "• " + rest.dropFirst(2) : String(line)
        }
        let joined = lines.joined(separator: "\n")
        return (try? AttributedString(markdown: joined, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(joined)
    }
}

private struct CodeBlock: View {
    let language: String?
    let code: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(language ?? "코드").foregroundStyle(.secondary)
                Spacer()
                CopyButton(text: code)
            }
            .font(.system(size: 11))
            ScrollView(.horizontal) {
                Text(code).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).fixedSize()
            }
        }
        .padding(10)
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct CopyButton: View {
    let text: String
    @State private var copied = false

    var body: some View {
        Button(copied ? "복사했어요" : "복사", systemImage: copied ? "checkmark" : "doc.on.doc") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        }
        .buttonStyle(.borderless)
    }
}

/// 여러 줄 입력창: ↩ 전송, ⇧↩ 줄바꿈. 한글 조합 중에도 마지막 글자를 잃지 않게 NSTextView를 씁니다.
private struct Composer: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    let label: String
    let send: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        let view = scroll.documentView as! NSTextView
        view.delegate = context.coordinator
        view.drawsBackground = false
        view.font = .systemFont(ofSize: 13)
        view.textColor = .white
        view.insertionPointColor = .white
        view.isRichText = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.setAccessibilityLabel(label)
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        let view = scroll.documentView as! NSTextView
        if view.string != text, !view.hasMarkedText() || text.isEmpty {
            if view.hasMarkedText() { view.inputContext?.discardMarkedText() }
            view.string = text
            context.coordinator.measure(view)
            view.window?.makeFirstResponder(view)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: Composer
        init(_ parent: Composer) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
            measure(view)
        }

        func textView(_ view: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                view.insertNewlineIgnoringFieldEditor(nil)
            } else {
                parent.text = view.string
                parent.send()
            }
            return true
        }

        func measure(_ view: NSTextView) {
            guard let container = view.textContainer, let layout = view.layoutManager else { return }
            layout.ensureLayout(for: container)
            let height = min(120, max(18, ceil(layout.usedRect(for: container).height)))
            DispatchQueue.main.async { if self.parent.height != height { self.parent.height = height } }
        }
    }
}
