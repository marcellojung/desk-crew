import Foundation

/// 개인 그림 폴더 안의 하위 폴더 하나. 폴더 이름이 세트 이름입니다.
/// 폴더에 `names.json`(`{"coder": "이름"}`)이 있으면 그 세트를 쓸 때 직원의 처음 이름으로 씁니다.
public struct CharacterPack: Hashable, Identifiable, Sendable {
    public let name: String
    /// 직원 id → 처음 이름
    public let names: [String: String]

    public var id: String { name }

    public init(name: String, names: [String: String] = [:]) {
        self.name = name
        self.names = names
    }

    /// 직원 그림이 하나라도 있는 하위 폴더만, 이름순으로
    public static func list(in folder: URL) -> [CharacterPack] {
        let files = FileManager.default
        let children = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return children.filter { child in
            Employee.founders.contains { founder in
                ["\(founder.id).png", "\(founder.id)-\(Pose.idle.rawValue).png"].contains { files.fileExists(atPath: child.appendingPathComponent($0).path) }
            }
        }
        .map { child in
            let data = try? Data(contentsOf: child.appendingPathComponent("names.json"))
            let names = data.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
            return CharacterPack(name: child.lastPathComponent, names: names.mapValues(\.trimmed).filter { !$0.value.isEmpty && $0.value.count <= StaffSettings.nameLimit })
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
