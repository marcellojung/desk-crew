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

        public init(_ employee: Employee) {
            self.init(name: employee.name, role: employee.role, instructions: employee.instructions)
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

    public init() {}

    public var common: String { customCommon ?? Employee.defaultCommon }

    public mutating func setCommon(_ text: String) {
        customCommon = text.trimmed == Employee.defaultCommon.trimmed ? nil : text.trimmed
    }

    public func profile(of employee: Employee) -> Profile { profiles[employee.id] ?? Profile(employee) }

    public mutating func set(_ profile: Profile, for employee: Employee) {
        let clean = Profile(name: profile.name.trimmed, role: profile.role.trimmed, instructions: profile.instructions.trimmed)
        profiles[employee.id] = clean == Profile(employee) ? nil : clean
    }

    /// 고친 내용을 입힌 직원
    public func apply(to employee: Employee) -> Employee {
        let profile = profile(of: employee)
        var result = employee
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
