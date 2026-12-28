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

    static let foldedSlot: CGFloat = 36

    /// 접은 선반. 펼친 선반의 아래 가운데에 놓입니다.
    static func folded(count: Int) -> CGRect {
        let width = foldedSlot * CGFloat(count) + 24
        return CGRect(x: shelf(count: count).midX - width / 2, y: 14, width: width, height: 44)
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
    var isFolded = false
    /// 마우스가 떠나면 저절로 접기
    var autoFolds = true
}

/// 화면 아래에 떠 있는 선반. 다른 앱의 포커스를 빼앗지 않고, 빈 곳의 클릭은 뒤로 흘려보냅니다.
@MainActor
final class ShelfPanel: NSObject, NSWindowDelegate {
    private let panel: NSPanel
    private let state = ShelfState()
    private let count: Int
    private var monitors: [Any] = []
    private static let originKey = "shelf.origin"
    private static let autoFoldKey = "shelf.autoFold"
    private let defaults: UserDefaults
    /// 사용자가 놓아둔 자리. 펼칠 때 화면 안으로 밀려도 접으면 여기로 돌아옵니다.
    private var home = CGPoint.zero
    /// 앱이 스스로 옮긴 자리 (사용자가 끈 것과 구분)
    private var placed = CGPoint.zero
    private var foldTask: Task<Void, Never>?

    init(crew: Crew, defaults: UserDefaults, open: @escaping (String) -> Void, openSettings: @escaping () -> Void, chooseSet: @escaping (String?) -> Void, hide: @escaping () -> Void) {
        count = crew.conversations.count
        self.defaults = defaults
        state.autoFolds = defaults.object(forKey: Self.autoFoldKey) as? Bool ?? true
        state.isFolded = state.autoFolds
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
        panel.contentView = ShelfHostingView(rootView: ShelfView(crew: crew, state: state, open: open, openSettings: openSettings, chooseSet: chooseSet, hide: hide,
            setFolded: { [weak self] in self?.setFolded($0) }, setAutoFolds: { [weak self] in self?.setAutoFolds($0) }))
        panel.delegate = self
        place()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    /// 자체 점검용
    var content: NSView? { panel.contentView }
    var isFolded: Bool { state.isFolded }
    func hold(folded: Bool, pointing index: Int? = nil) {
        isHeld = true
        setFolded(folded)
        state.hovered = index
    }
    func letGo() {
        isHeld = false
        followPointer()
    }
    /// 마우스를 따르지 않고 그대로 둠
    private var isHeld = false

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
        foldTask?.cancel()
        foldTask = nil
        panel.orderOut(nil)
    }

    func setFolded(_ folded: Bool) {
        foldTask?.cancel()
        foldTask = nil
        if state.isFolded != folded {
            state.hovered = nil
            withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeOut(duration: 0.18)) { state.isFolded = folded }
            settle()
        }
        followPointer()
    }

    private func setAutoFolds(_ autoFolds: Bool) {
        state.autoFolds = autoFolds
        defaults.set(autoFolds, forKey: Self.autoFoldKey)
        if !autoFolds { foldTask?.cancel(); foldTask = nil }
    }

    /// 마우스가 떠나고 잠시 뒤에 접습니다. 메뉴가 열려 있으면 닫힐 때까지 기다립니다.
    private func foldSoon() {
        guard foldTask == nil, !NSWorkspace.shared.isVoiceOverEnabled else { return }
        foldTask = Task { [weak self] in
            repeat { try? await Task.sleep(for: .seconds(2)) } while !Task.isCancelled && RunLoop.main.currentMode == .eventTracking
            guard !Task.isCancelled else { return }
            self?.setFolded(true)
        }
    }

    /// 캐릭터나 선반 위에서만 마우스를 받습니다
    private func followPointer() {
        guard NSEvent.pressedMouseButtons == 0, !isHeld else { return }  // 끄는 중에는 그대로
        let mouse = NSEvent.mouseLocation
        let point = CGPoint(x: mouse.x - panel.frame.minX, y: mouse.y - panel.frame.minY)
        if state.isFolded { return ignoreMouse(!ShelfLayout.folded(count: count).contains(point)) }
        let hovered = (0..<count).first { ShelfLayout.person($0, hovered: state.hovered == $0).contains(point) }
        if hovered != state.hovered { state.hovered = hovered }
        let isOutside = hovered == nil && !ShelfLayout.shelf(count: count).contains(point)
        ignoreMouse(isOutside)
        if !isOutside {
            foldTask?.cancel()
            foldTask = nil
        } else if state.autoFolds {
            foldSoon()
        }
    }

    private func ignoreMouse(_ ignores: Bool) {
        if panel.ignoresMouseEvents != ignores { panel.ignoresMouseEvents = ignores }
    }

    @objc private func screensChanged() { place() }

    func windowDidMove(_ notification: Notification) {
        guard panel.frame.origin != placed else { return }
        home = panel.frame.origin
        placed = home
        defaults.set(NSStringFromPoint(home), forKey: Self.originKey)
    }

    /// 옮겨 둔 자리로. 그 자리가 화면 밖이면 주 화면의 아래 가운데로.
    private func place() {
        let size = ShelfLayout.size(count: count)
        if let saved = defaults.string(forKey: Self.originKey).map(NSPointFromString), screen(at: saved) != nil {
            home = saved
        } else if let area = NSScreen.main?.visibleFrame {
            home = CGPoint(x: area.midX - size.width / 2, y: area.minY)
        }
        settle()
    }

    /// 보이는 부분(접은 선반이나 펼친 선반)이 화면 안에 다 들어오게 놓습니다
    private func settle() {
        let visible = state.isFolded ? ShelfLayout.folded(count: count) : ShelfLayout.shelf(count: count)
        var origin = home
        if let area = (screen(at: home) ?? NSScreen.main)?.visibleFrame {
            let shift = visible.offsetBy(dx: home.x, dy: home.y).shift(into: area)
            origin = CGPoint(x: home.x + shift.dx, y: home.y + shift.dy)
        }
        placed = origin
        panel.setFrame(CGRect(origin: origin, size: ShelfLayout.size(count: count)), display: true)
        placed = panel.frame.origin
    }

    /// 접은 선반이 놓이는 화면
    private func screen(at origin: CGPoint) -> NSScreen? {
        let folded = ShelfLayout.folded(count: count).offsetBy(dx: origin.x, dy: origin.y)
        return NSScreen.screens.first { $0.frame.contains(CGPoint(x: folded.midX, y: folded.midY)) }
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

private struct ShelfBackground: View {
    let radius: CGFloat

    var body: some View {
        Frost(radius: radius)
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.72, green: 0.66, blue: 1).opacity(0.6), Color(red: 0.55, green: 0.48, blue: 0.95).opacity(0.55)], startPoint: .top, endPoint: .bottom))
            }
            .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.35)) }
    }
}

struct ShelfView: View {
    let crew: Crew
    let state: ShelfState
    let open: (String) -> Void
    let openSettings: () -> Void
    let chooseSet: (String?) -> Void
    let hide: () -> Void
    let setFolded: (Bool) -> Void
    let setAutoFolds: (Bool) -> Void

    var body: some View {
        let size = ShelfLayout.size(count: crew.conversations.count)
        ZStack(alignment: .bottomLeading) {
            if state.isFolded {
                let folded = ShelfLayout.folded(count: crew.conversations.count)
                FoldedShelf(crew: crew) { setFolded(false) }
                    .frame(width: folded.width, height: folded.height)
                    .offset(x: folded.minX, y: -folded.minY)
                    .transition(.opacity)
            } else {
                unfolded.transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .bottomLeading)
        .environment(\.colorScheme, .dark)
    }

    private var unfolded: some View {
        let size = ShelfLayout.size(count: crew.conversations.count)
        let shelf = ShelfLayout.shelf(count: crew.conversations.count)
        return ZStack(alignment: .bottomLeading) {
            ShelfBackground(radius: 26)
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
                CharacterPackMenu(crew: crew, choose: chooseSet)
                Button("설정…", action: openSettings)
                Divider()
                Button("선반 접기") { setFolded(true) }
                Toggle("자동으로 접기", isOn: Binding(get: { state.autoFolds }, set: { setAutoFolds($0) }))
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
    }
}

/// 접은 선반: 작은 얼굴과 상태 점만. 누르면 펼치고 끌면 옮깁니다.
private struct FoldedShelf: View {
    let crew: Crew
    let unfold: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(crew.conversations) { conversation in
                CharacterView(employee: conversation.employee, status: conversation.status)
                    .frame(width: 34, height: 34)
                    .overlay(alignment: .topTrailing) {
                        if conversation.status != .ready {
                            Circle().fill(conversation.status.tint).strokeBorder(.white, lineWidth: 1.5).frame(width: 12, height: 12)
                        }
                    }
                    .frame(width: ShelfLayout.foldedSlot)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ShelfBackground(radius: 22) }
        .contentShape(Rectangle())
        .gesture(WindowDragGesture())
        .simultaneousGesture(TapGesture().onEnded(unfold))
        .help("누르면 펼치고, 끌면 옮겨요")
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("선반 펼치기, " + crew.conversations.map { "\($0.employee.name) \($0.status.label)" }.joined(separator: ", "))
        .accessibilityAction(.default, unfold)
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
                        .background(status.tint, in: Capsule())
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
}
