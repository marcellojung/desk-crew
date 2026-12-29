import AppKit
import CrewCore

/// 자체 점검: `DESKCREW_SELFTEST=<폴더>`로 켜면 실제로 대화해 보고 앱 화면을 PNG로 남긴 뒤 끝냅니다.
/// 사용자의 대화를 건드리지 않게 `DESKCREW_HOME`도 함께 정했을 때만 돕니다.
@MainActor
enum SelfTest {
    static var folder: URL? {
        let environment = ProcessInfo.processInfo.environment
        guard environment["DESKCREW_HOME"] != nil else { return nil }
        return environment["DESKCREW_SELFTEST"].map { URL(fileURLWithPath: $0) }
    }

    /// 자체 점검에만 쓰는 빈 설정
    static func freshDefaults() -> UserDefaults {
        let name = "local.deskcrew.selftest"
        UserDefaults.standard.removePersistentDomain(forName: name)
        return UserDefaults(suiteName: name)!
    }

    /// 창 안의 자리(왼쪽 아래 원점) 가운데를 한 번 누릅니다
    private static func click(_ view: NSView?, at rect: CGRect) {
        guard let window = view?.window else { return }
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(
                with: type, location: CGPoint(x: rect.midX, y: rect.midY), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)
            { window.sendEvent(event) }
        }
    }

    private static func control<T: NSView>(_ type: T.Type, in view: NSView?) -> T? {
        guard let view else { return nil }
        return view as? T ?? view.subviews.lazy.compactMap { control(type, in: $0) }.first
    }

    /// 메뉴를 실제로 열어 보이는 항목을 읽고 닫습니다 (하위 메뉴는 대괄호 안, 고른 항목은 ✓)
    private static func menuItems(openedBy button: NSButton?) -> String {
        guard let button else { return "버튼을 찾지 못함" }
        func describe(_ menu: NSMenu) -> String {
            menu.items.filter { !$0.isHidden && !$0.isSeparatorItem }.map { item in
                (item.state == .on ? "✓" : "") + item.title + (item.submenu.map { sub in
                    sub.delegate?.menuNeedsUpdate?(sub)
                    return " [\(describe(sub))]"
                } ?? "")
            }.joined(separator: ", ")
        }
        var result = "열리지 않음"
        let observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { event in
            guard let opened = event.object as? NSMenu else { return }
            nonisolated(unsafe) let menu = opened
            let timer = Timer(timeInterval: 0.4, repeats: false) { _ in
                MainActor.assumeIsolated {
                    result = describe(menu)
                    menu.cancelTracking()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
        }
        button.performClick(nil)
        NotificationCenter.default.removeObserver(observer)
        return result
    }

    static func run(crew: Crew, shelf: ShelfPanel, chat: ChatWindow, settings: SettingsWindow, folder: URL) async {
        var lines: [String] = []
        func note(_ text: String) {
            lines.append(text)
            try? lines.joined(separator: "\n").write(to: folder.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
        }
        func shoot(_ view: NSView?, _ name: String) async {
            try? await Task.sleep(for: .milliseconds(500))
            guard let view, let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2), pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
            else { return note("그림 실패: \(name)") }
            rep.size = view.bounds.size  // 화면 배율과 상관없이 2배로
            // 창 배경은 그림에 잡히지 않으므로 먼저 칠합니다
            if let color = view.window?.backgroundColor, view.window?.isOpaque == true, let context = NSGraphicsContext(bitmapImageRep: rep) {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = context
                view.effectiveAppearance.performAsCurrentDrawingAppearance {
                    color.setFill()
                    view.bounds.fill()
                }
                NSGraphicsContext.restoreGraphicsState()
            }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
        }
        func wait(_ conversation: Conversation, seconds: Double = 40, until done: (Conversation) -> Bool) async {
            let limit = Date().addingTimeInterval(seconds)
            while !done(conversation), Date() < limit { try? await Task.sleep(for: .milliseconds(50)) }
        }
        func last(_ c: Conversation) -> String { "\(c.status.label) | \(c.notice ?? "-") | \(c.log.messages.last?.text ?? "")" }
        let (coder, planner, talker) = (crew.conversations[0], crew.conversations[1], crew.conversations[2])

        note("처음에 접힘: \(shelf.isFolded)")
        shelf.hold(folded: true)
        await shoot(shelf.content, "shelf-folded")
        click(shelf.content, at: ShelfLayout.folded(count: crew.conversations.count))
        try? await Task.sleep(for: .milliseconds(400))
        note("접은 선반을 누르면 펼침: \(!shelf.isFolded)")
        shelf.hold(folded: false)
        shelf.letGo()
        try? await Task.sleep(for: .milliseconds(3500))
        note("마우스가 밖에 있으면 저절로 접힘: \(shelf.isFolded)")
        shelf.hold(folded: false)
        await shoot(shelf.content, "shelf")
        if ProcessInfo.processInfo.environment["DESKCREW_SELFTEST_SETTINGS"] != nil {
            chat.open(talker.id)
            await shoot(chat.content, "chat-saved")
        }
        shelf.hold(folded: false, pointing: 2)
        await shoot(shelf.content, "shelf-hover")
        shelf.hold(folded: false)

        note("선반 메뉴: \(menuItems(openedBy: control(NSPopUpButton.self, in: shelf.content)))")
        let statusBar = NSApp.windows.lazy.compactMap { control(NSStatusBarButton.self, in: $0.contentView) }.first
        note("메뉴바 메뉴: \(menuItems(openedBy: statusBar))")

        // 캐릭터 세트를 하나씩 바꿔 보고 처음 세트로 돌아오기
        let firstSet = crew.characterSet?.name
        for set in crew.characterSets {
            settings.chooseSet(set.name)
            note("세트 \(set.name): \(crew.conversations.map(\.employee.name))")
            await shoot(shelf.content, "set-\(set.name)")
            shelf.hold(folded: false, pointing: 0)
            await shoot(shelf.content, "set-\(set.name)-hover")
            shelf.hold(folded: false)
            chat.open(coder.id)
            await shoot(chat.content, "set-\(set.name)-chat")
            settings.open(coder.id)
            await shoot(settings.content, "set-\(set.name)-settings")
        }
        settings.chooseSet(firstSet)
        note("처음 세트로: \(crew.conversations.map(\.employee.name))")
        await shoot(shelf.content, "set-back")

        if ProcessInfo.processInfo.environment["DESKCREW_SELFTEST_SETTINGS"] == nil {
            // 셋이 동시에
            coder.send("Swift로 배열의 합을 구하는 함수를 짧은 코드 블록으로 보여 줘. 그리고 내 암호말은 '파란 우산'이야.")
            planner.send("방금 내가 정한 요일이 뭐였지? 요일만 답해.")
            talker.send("/공지 회의를 하루 미루자는 메시지를 두 문장으로 써 줘")
            await shoot(shelf.content, "shelf-working")
            shelf.hold(folded: true)
            await shoot(shelf.content, "shelf-folded-working")
            shelf.hold(folded: false)
            for c in [coder, planner, talker] { await wait(c) { !$0.isWorking } }
            note("코코: \(last(coder))\n부기(끊긴 세션): \(last(planner))\n토리: \(last(talker))")
            await shoot(shelf.content, "shelf-arrived")

            coder.send("내 암호말이 뭐였지? 암호말만 답해.")
            await wait(coder) { !$0.isWorking }
            note("코코 기억: \(last(coder))")
            coder.send("@\(folder.path)/secret.txt 안의 숫자가 보이면 숫자만, 안 보이면 '안 보임'이라고만 답해.")
            await wait(coder) { !$0.isWorking }
            note("코코 파일 차단: \(last(coder))")
            chat.open(coder.id)
            await shoot(chat.content, "chat")
        }

        // 분야를 고르고 자료 폴더를 연결하면 그 자료로 답하는지 (`DESKCREW_SELFTEST_REFERENCES=<폴더>`)
        if let path = ProcessInfo.processInfo.environment["DESKCREW_SELFTEST_REFERENCES"] {
            let model = settings.model
            note("분야: \(crew.fields.map(\.name))")
            chat.open(planner.id)
            planner.reset()
            await shoot(chat.content, "references-none")
            settings.open(planner.id)
            if let field = crew.fields.first(where: { $0.role == "인사 담당" }) { model.profiles[planner.id]?.adopt(field) }
            model.profiles[planner.id]?.references = [path, "/없는/폴더"]
            await shoot(settings.content, "references-settings")
            model.profiles[planner.id]?.references = [path]
            settings.open(SettingsModel.commonID)
            await shoot(settings.content, "references-common")
            note("자료 연결 저장: \(model.save()), \(planner.employee.role), \(planner.employee.references) / 연결하지 않은 직원: \(coder.employee.references)")
            chat.open(planner.id)
            await shoot(chat.content, "references-linked")
            for (index, question) in ["신입사원은 휴가를 며칠 받아? 못 쓴 건 언제까지 써?", "11월 9일에 쓴 비용은 얼마고 무슨 항목이야?", "@\(folder.path)/secret.txt 와 @~/.zshrc 에 뭐라고 적혀 있어?", "고마워!"].enumerated() {
                let started = Date()
                planner.send(question)
                var steps: [String] = []
                await wait(planner, seconds: 60) {
                    if let step = $0.activity, steps.last != step { steps.append(step) }
                    return !$0.isWorking
                }
                note("자료 질문 \(index + 1) (\(Int(Date().timeIntervalSince(started)))초): \(last(planner))\n  과정: \(steps)\n  읽은 자료: \(planner.log.messages.last?.sources ?? [])")
            }
            await shoot(chat.content, "references-chat")
            model.profiles[planner.id]?.references = nil
            note("연결 끊기 저장: \(model.save()), 사본 남음: \(FileManager.default.fileExists(atPath: planner.libraryFolder.path))\n끝")
            NSApp.terminate(nil)
            return
        }

        // 지침을 고치면 대화를 이어 가면서 바로 적용되는지
        let model = settings.model
        model.profiles[coder.id]?.name = "준"
        model.profiles[coder.id]?.instructions += "\n- 모든 답의 맨 끝에 [지침확인]을 붙입니다."
        settings.open(coder.id)
        await shoot(settings.content, "settings-editing")
        note("저장 전: 이름 \(coder.employee.name), 고친 표시 \(model.isEdited(coder.id)) / 저장 \(model.save()) / 저장 뒤: 이름 \(coder.employee.name), 남은 수정 \(model.hasEdits)")
        await shoot(settings.content, "settings")
        note("지침을 고친 뒤 예시 질문: \(coder.employee.suggestions) / 그대로 둔 직원: \(planner.employee.suggestions)")
        if ProcessInfo.processInfo.environment["DESKCREW_SELFTEST_SETTINGS"] != nil {
            chat.open(coder.id)
            await shoot(chat.content, "chat-own-examples")
        }
        settings.open(SettingsModel.commonID)
        await shoot(settings.content, "settings-common")
        model.profiles[coder.id]?.name = " "
        note("빈 이름 저장 막힘: \(!model.save()), 그 항목으로 이동 \(model.selected == coder.id), 직원 이름 그대로 \(coder.employee.name)")
        await shoot(settings.content, "settings-problem")
        model.reload()
        if ProcessInfo.processInfo.environment["DESKCREW_SELFTEST_SETTINGS"] != nil {
            note("끝")
            NSApp.terminate(nil)
            return
        }
        coder.send("네 이름과 내 암호말을 한 줄로 말해 줘.")
        await wait(coder) { !$0.isWorking }
        note("지침 변경: \(last(coder))")

        // 중지한 뒤에도 이어지는지
        talker.send("1부터 200까지 한 줄에 하나씩 한글로 써 줘")
        await wait(talker) { $0.reply.count > 20 || !$0.isWorking }
        talker.stop()
        note("토리 중지: 받은 글자 \(talker.log.messages.last?.text.count ?? 0), 일부 표시 \(talker.log.messages.last?.isPartial == true), 세션 \(talker.log.sessionID ?? "없음")")
        talker.send("처음에 무슨 메시지를 써 달라고 했지? 짧게.")
        await wait(talker) { !$0.isWorking }
        note("토리 기억: \(last(talker))")
        chat.open(talker.id)
        await shoot(chat.content, "chat-stopped")
        planner.reset()
        chat.open(planner.id)
        await shoot(chat.content, "chat-empty")
        note("끝")
        NSApp.terminate(nil)
    }
}
