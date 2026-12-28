import AppKit
import CrewCore
import SwiftUI

@main
struct DeskCrewApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("Desk Crew", systemImage: "person.3.fill") {
            ForEach(delegate.crew.conversations) { conversation in
                Button("\(conversation.employee.name) · \(conversation.employee.role) (\(conversation.status.label))") {
                    delegate.chat.open(conversation.id)
                }
            }
            Divider()
            CharacterPackPicker(crew: delegate.crew, choose: { delegate.settings.chooseSet($0) }).pickerStyle(.menu)
            Button("설정…") { delegate.settings.open(nil) }
            Button("선반 보이기") { delegate.showShelf() }
            Button("선반 숨기기") { delegate.hideShelf() }
            Divider()
            Button("Desk Crew 종료") { NSApp.terminate(nil) }
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("설정…") { delegate.settings.open(nil) }.keyboardShortcut(",")
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let crew = Crew()
    lazy var settings = SettingsWindow(crew: crew)
    lazy var chat = ChatWindow(crew: crew, openSettings: { [weak self] in self?.settings.open($0) })
    private lazy var shelf = ShelfPanel(crew: crew, open: { [weak self] in self?.chat.open($0) }, openSettings: { [weak self] in self?.settings.open(nil) },
        chooseSet: { [weak self] in self?.settings.chooseSet($0) }, hide: { [weak self] in self?.hideShelf() })
    private static let hiddenKey = "shelf.hidden"

    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGPIPE, SIG_IGN)  // Claude가 먼저 끝나도 앱이 함께 꺼지지 않게
        _ = chat
        if !UserDefaults.standard.bool(forKey: Self.hiddenKey) { shelf.show() }
        if let folder = SelfTest.folder {
            Task { await SelfTest.run(crew: crew, shelf: shelf, chat: chat, settings: settings, folder: folder) }
        }
    }

    func showShelf() {
        UserDefaults.standard.set(false, forKey: Self.hiddenKey)
        shelf.show()
    }

    func hideShelf() {
        UserDefaults.standard.set(true, forKey: Self.hiddenKey)
        shelf.hide()
    }

    /// 앱을 다시 열면 숨긴 선반을 다시 보여 줍니다
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showShelf()
        return false
    }

    /// 저장하지 않은 지침이 있으면 먼저 묻습니다
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        settings.confirmDiscard() ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        crew.conversations.forEach { $0.stop() }
    }
}
