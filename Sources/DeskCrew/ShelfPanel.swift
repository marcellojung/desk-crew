import AppKit
import CrewCore
import SwiftUI

/// 선반의 자리 (창 왼쪽 아래가 원점)
enum ShelfLayout {
    static let slot: CGFloat = 122
    static let side: CGFloat = 18
    static let gear: CGFloat = 40
    static let shelfHeight: CGFloat = 74
    static let resting: CGFloat = 116
    static let hovered: CGFloat = 164
    static let margin: CGFloat = 24

    static func size(count: Int) -> CGSize {
        CGSize(width: margin * 2 + side * 2 + slot * CGFloat(count) + gear, height: 262)
    }

    static func shelf(count: Int) -> CGRect {
        CGRect(x: margin, y: 14, width: size(count: count).width - margin * 2, height: shelfHeight)
    }

    /// 마우스를 받는 캐릭터 자리
    static func person(_ index: Int, hovered isHovered: Bool) -> CGRect {
        let width: CGFloat = isHovered ? 118 : 92
        let center = margin + side + slot * (CGFloat(index) + 0.5)
        return CGRect(x: center - width / 2, y: 20, width: width, height: isHovered ? hovered : resting)
    }
}

@MainActor
@Observable
final class ShelfState {
    var hovered: Int?
}

/// 화면 아래에 떠 있는 선반. 다른 앱의 포커스를 빼앗지 않고, 빈 곳의 클릭은 뒤로 흘려보냅니다.
@MainActor
final class ShelfPanel: NSObject, NSWindowDelegate {
    private let panel: NSPanel
    private let state = ShelfState()
    private let count: Int
    private var monitors: [Any] = []
    private static let originKey = "shelf.origin"

    init(crew: Crew, open: @escaping (String) -> Void, openSettings: @escaping () -> Void, chooseSet: @escaping (String?) -> Void, hide: @escaping () -> Void) {
        count = crew.conversations.count
        panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: ShelfLayout.size(count: count)), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        super.init()
        panel.title = "Desk Crew 선반"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.contentView = ShelfHostingView(rootView: ShelfView(crew: crew, state: state, open: open, openSettings: openSettings, chooseSet: chooseSet, hide: hide))
        panel.delegate = self
        place()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    /// 자체 점검용
    var content: NSView? { panel.contentView }
    func pointOut(_ index: Int?) {
        isPinned = index != nil
        state.hovered = index
    }
    private var isPinned = false

    func show() {
        place()
        panel.orderFrontRegardless()
        guard monitors.isEmpty else { return }
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.followPointer() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.followPointer() }
            return event
        }) { monitors.append(local) }
    }

    func hide() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        state.hovered = nil
        panel.orderOut(nil)
    }

    /// 캐릭터나 선반 위에서만 마우스를 받습니다
    private func followPointer() {
        guard NSEvent.pressedMouseButtons == 0, !isPinned else { return }  // 끄는 중에는 그대로
        let mouse = NSEvent.mouseLocation
        let point = CGPoint(x: mouse.x - panel.frame.minX, y: mouse.y - panel.frame.minY)
        let hovered = (0..<count).first { ShelfLayout.person($0, hovered: state.hovered == $0).contains(point) }
        if hovered != state.hovered { state.hovered = hovered }
        let ignores = hovered == nil && !ShelfLayout.shelf(count: count).contains(point)
        if panel.ignoresMouseEvents != ignores { panel.ignoresMouseEvents = ignores }
    }

    @objc private func screensChanged() { place() }

    func windowDidMove(_ notification: Notification) {
        UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: Self.originKey)
    }

    /// 옮겨 둔 자리로. 그 자리가 화면 밖이면 주 화면의 아래 가운데로.
    private func place() {
        let size = ShelfLayout.size(count: count)
        if let saved = UserDefaults.standard.string(forKey: Self.originKey) {
            let origin = NSPointFromString(saved)
            let shelf = ShelfLayout.shelf(count: count).offsetBy(dx: origin.x, dy: origin.y)
            if NSScreen.screens.contains(where: { $0.visibleFrame.insetBy(dx: -8, dy: -8).contains(shelf) }) {
                panel.setFrame(CGRect(origin: origin, size: size), display: true)
                return
            }
        }
        guard let area = NSScreen.main?.visibleFrame else { return }
        panel.setFrame(CGRect(x: area.midX - size.width / 2, y: area.minY, width: size.width, height: size.height), display: true)
    }
}

/// 앱이 뒤에 있어도 첫 클릭이 바로 듣게
private final class ShelfHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// 바탕화면이 비치는 흐린 유리
private struct Frost: NSViewRepresentable {
    let radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        let side = radius * 2 + 1
        let mask = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: self.radius, yRadius: self.radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        view.maskImage = mask
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct ShelfView: View {
    let crew: Crew
    let state: ShelfState
    let open: (String) -> Void
    let openSettings: () -> Void
    let chooseSet: (String?) -> Void
    let hide: () -> Void

    var body: some View {
        let size = ShelfLayout.size(count: crew.conversations.count)
        let shelf = ShelfLayout.shelf(count: crew.conversations.count)
        ZStack(alignment: .bottomLeading) {
            Frost(radius: 26)
                .overlay {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(LinearGradient(colors: [Color(red: 0.72, green: 0.66, blue: 1).opacity(0.6), Color(red: 0.55, green: 0.48, blue: 0.95).opacity(0.55)], startPoint: .top, endPoint: .bottom))
                }
                .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.35)) }
                .contentShape(Rectangle())
                .frame(width: shelf.width, height: shelf.height)
                .gesture(WindowDragGesture())
                .offset(x: shelf.minX, y: -shelf.minY)
                .accessibilityHidden(true)

            ForEach(Array(crew.conversations.enumerated()), id: \.element.id) { index, conversation in
                ShelfPerson(conversation: conversation, isHovered: state.hovered == index) { open(conversation.id) }
                    .frame(width: ShelfLayout.slot + 40, height: size.height, alignment: .bottom)
                    .offset(x: ShelfLayout.margin + ShelfLayout.side + ShelfLayout.slot * CGFloat(index) - 20, y: -20)
                    .zIndex(state.hovered == index ? 2 : 1)
            }

            Menu {
                Button("대화창 열기") { open(crew.selected) }
                CharacterPackPicker(crew: crew, choose: chooseSet).pickerStyle(.menu)
                Button("설정…", action: openSettings)
                Button("선반 숨기기", action: hide)
                Divider()
                Button("Desk Crew 종료") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "gearshape.fill").foregroundStyle(.white)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .tint(.white)
            .frame(width: 26, height: 26)
            .background(.white.opacity(0.18), in: Circle())
            .accessibilityLabel("선반 메뉴")
            .offset(x: shelf.maxX - 40, y: -(shelf.maxY - 38))
        }
        .frame(width: size.width, height: size.height, alignment: .bottomLeading)
        .environment(\.colorScheme, .dark)
    }
}

private struct ShelfPerson: View {
    let conversation: Conversation
    let isHovered: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let person = conversation.employee
        let status = conversation.status
        Button(action: action) {
            VStack(spacing: 2) {
                if isHovered {
                    VStack(spacing: 2) {
                        Text(person.name).font(.system(size: 17, weight: .bold))
                        Text(person.role).font(.system(size: 11, weight: .medium)).opacity(0.9)
                        StatusPill(status: status)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .transition(.opacity)
                } else if status != .ready {
                    Image(systemName: symbol(status))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 24)
                        .background(tint(status), in: Capsule())
                        .symbolEffect(.variableColor.iterative, isActive: status == .working && !reduceMotion)
                }
                CharacterView(employee: person, status: status)
                    .frame(width: height, height: height)
                    .shadow(color: .black.opacity(0.22), radius: 5, y: 3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.3), value: isHovered)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(person.name), \(person.role), \(status.label)")
        .accessibilityAction(.default, action)
    }

    private var height: CGFloat { isHovered ? ShelfLayout.hovered : ShelfLayout.resting }

    private func symbol(_ status: WorkStatus) -> String {
        switch status {
        case .arrived: "checkmark"
        case .failed: "exclamationmark"
        default: "ellipsis"
        }
    }

    private func tint(_ status: WorkStatus) -> Color {
        switch status {
        case .arrived: Color(red: 0.16, green: 0.55, blue: 0.9)
        case .failed: Color(red: 0.85, green: 0.28, blue: 0.27)
        default: Color(red: 0.36, green: 0.3, blue: 0.75)
        }
    }
}
