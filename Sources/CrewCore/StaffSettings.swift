import Foundation

/// 설정에서 고친 직원 정보. 처음 상태와 다른 것만 저장합니다.
public struct StaffSettings: Codable, Hashable, Sendable {
    public struct Profile: Codable, Hashable, Sendable {
        public var name: String
        public var role: String
        public var instructions: String

        public init(name: String, role: String, instructions: String) {
            self.name = name
            self.role = role
            self.instructions = instructions
        }

        /// 처음 상태. 캐릭터 세트에 이름이 있으면 그 이름을 씁니다.
        public init(_ employee: Employee, in set: CharacterPack? = nil) {
            self.init(name: set?.names[employee.id] ?? employee.name, role: employee.role, instructions: employee.instructions)
        }

        /// 저장할 수 없는 까닭 (nil이면 저장할 수 있음)
        public var problem: String? {
            if name.trimmed.isEmpty { return "이름을 적어 주세요." }
            if role.trimmed.isEmpty { return "역할을 적어 주세요." }
            if name.trimmed.count > nameLimit { return "이름은 \(nameLimit)자까지 쓸 수 있어요." }
            if role.trimmed.count > nameLimit { return "역할은 \(nameLimit)자까지 쓸 수 있어요." }
            return StaffSettings.problem(instructions: instructions)
        }
    }

    public static let nameLimit = 12
    public static let instructionsLimit = 8000

    public static func problem(instructions: String) -> String? {
        instructions.count > instructionsLimit ? "지침은 \(instructionsLimit)자까지 쓸 수 있어요." : nil
    }

    private var profiles: [String: Profile] = [:]
    private var customCommon: String?
    /// 고른 캐릭터 세트 (nil이면 기본 캐릭터)
    public var characterSet: String?
    /// 세트 이름 → 직원 id → 고친 이름. 역할과 지침은 모든 세트가 함께 씁니다.
    private var setNames: [String: [String: String]]?

    public init() {}

    public var common: String { customCommon ?? Employee.defaultCommon }

    public mutating func setCommon(_ text: String) {
        customCommon = text.trimmed == Employee.defaultCommon.trimmed ? nil : text.trimmed
    }

    public func profile(of employee: Employee, in set: CharacterPack? = nil) -> Profile {
        var profile = profiles[employee.id] ?? Profile(employee)
        if let set { profile.name = setNames?[set.name]?[employee.id] ?? Profile(employee, in: set).name }
        return profile
    }

    /// 세트를 쓰는 중이면 이름은 그 세트에만 저장해, 기본 캐릭터의 이름을 지킵니다
    public mutating func set(_ profile: Profile, for employee: Employee, in set: CharacterPack? = nil) {
        var clean = Profile(name: profile.name.trimmed, role: profile.role.trimmed, instructions: profile.instructions.trimmed)
        if let set {
            var all = setNames ?? [:]
            var names = all[set.name] ?? [:]
            names[employee.id] = clean.name == Profile(employee, in: set).name ? nil : clean.name
            all[set.name] = names.isEmpty ? nil : names
            setNames = all.isEmpty ? nil : all
            clean.name = self.profile(of: employee).name
        }
        profiles[employee.id] = clean == Profile(employee) ? nil : clean
    }

    /// 고친 내용을 입힌 직원
    public func apply(to employee: Employee, in set: CharacterPack? = nil) -> Employee {
        let profile = profile(of: employee, in: set)
        var result = employee
        result.characterSet = set?.name
        result.name = profile.name
        result.role = profile.role
        result.instructions = profile.instructions
        return result
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

public struct StaffSettingsStore: Sendable {
    private let file: PrivateFile

    public init(folder: URL) { file = PrivateFile(url: folder.appendingPathComponent("staff.json")) }

    public func load() -> StaffSettings { file.load() ?? StaffSettings() }

    public func save(_ settings: StaffSettings) throws { try file.save(settings) }
}
