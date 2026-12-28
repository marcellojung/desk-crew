import AppKit
import CrewCore
import SwiftUI

/// 직원 그림. 개인 폴더(`~/Library/Application Support/DeskCrew/Characters`)에 넣은 그림을 먼저 씁니다.
/// 캐릭터 세트를 골랐으면 그 하위 폴더에서 찾습니다.
@MainActor
enum Portraits {
    static var customFolder: URL?
    private static var cache: [String: NSImage] = [:]

    static func image(_ employee: Employee, _ pose: Pose) -> NSImage {
        let key = "\(employee.characterSet ?? "")/\(employee.id)-\(pose.rawValue)"
        if let image = cache[key] { return image }
        let custom = employee.characterSet.flatMap { customFolder?.appendingPathComponent($0) } ?? customFolder
        let image = pose.files(id: employee.id, character: employee.character).lazy.compactMap { file -> NSImage? in
            let folder = file.isCustom ? custom : Bundle.main.resourceURL?.appendingPathComponent("Characters")
            return folder.flatMap { NSImage(contentsOf: $0.appendingPathComponent(file.name)) }
        }.first ?? NSImage(systemSymbolName: "person.crop.circle.fill", accessibilityDescription: nil)!
        cache[key] = image
        return image
    }
}

/// 상태에 맞는 그림. 기본 그림은 쉴 때 눈을 깜빡이고 일할 때 고개를 까딱입니다. 개인 그림에 그 장면이 없으면 한 장으로 가만히 있습니다.
struct CharacterView: View {
    let employee: Employee
    var status = WorkStatus.ready
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAlternate = false

    var body: some View {
        Image(nsImage: Portraits.image(employee, pose))
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .accessibilityHidden(true)
            .task(id: "\(status)\(reduceMotion)") {
                isAlternate = false
                guard !reduceMotion, status == .ready || status == .working else { return }
                while !Task.isCancelled {
                    let pause = status == .working ? 320 : isAlternate ? 140 : Int.random(in: 2500...6500)
                    try? await Task.sleep(for: .milliseconds(pause))
                    if Task.isCancelled { return }
                    isAlternate.toggle()
                }
            }
    }

    private var pose: Pose {
        switch status {
        case .ready: isAlternate ? .blink : .idle
        case .working: isAlternate ? .work2 : .work1
        case .arrived: .arrived
        case .failed: .failed
        }
    }
}

extension WorkStatus {
    /// 선반에서 머리 위 표시와 점의 색
    var tint: Color {
        switch self {
        case .arrived: Color(red: 0.16, green: 0.55, blue: 0.9)
        case .failed: Color(red: 0.85, green: 0.28, blue: 0.27)
        default: Color(red: 0.36, green: 0.3, blue: 0.75)
        }
    }
}

struct StatusPill: View {
    let status: WorkStatus

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(status.label).font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(.white.opacity(0.18), in: Capsule())
    }

    private var color: Color {
        switch status {
        case .ready: Color(red: 0.47, green: 0.87, blue: 0.62)
        case .working: Color(red: 1, green: 0.82, blue: 0.3)
        case .arrived: Color(red: 0.4, green: 0.78, blue: 1)
        case .failed: Color(red: 1, green: 0.5, blue: 0.45)
        }
    }
}
