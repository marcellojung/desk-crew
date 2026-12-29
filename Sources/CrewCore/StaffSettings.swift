import Foundation

/// 설정에서 고친 직원 정보. 처음 상태와 다른 것만 저장합니다.
public struct StaffSettings: Codable, Hashable, Sendable {
    public struct Profile: Codable, Hashable, Sendable {
        public var name: String
        public var role: String
        public var instructions: String
        /// 빈 대화창의 예시 질문, 한 줄에 하나 (nil이면 역할과 지침에 맞춰 자동). 모델에는 보내지 않습니다.
        public var examples: String?
        /// 이 직원이 읽는 자료 폴더의 경로 (없으면 nil)
        public var references: [String]?

        public init(name: String, role: String, instructions: String, examples: String? = nil, references: [String]? = nil) {
            self.name = name
            self.role = role
            self.instructions = instructions
            self.examples = examples
            self.references = references
        }

        /// 분야에 맞는 역할·지침·예시 질문으로 바꿈. 이름과 자료 폴더는 그대로 둡니다.
        public mutating func adopt(_ field: Field) {
            role = field.role
            instructions = field.instructions
            examples = field.examples.joined(separator: "\n")
        }

        public var exampleLines: [String] {
            (examples ?? "").split(whereSeparator: \.isNewline).map { String($0).trimmed }.filter { !$0.isEmpty }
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
            if exampleLines.count > examplesLimit { return "예시 질문은 \(examplesLimit)개까지 쓸 수 있어요." }
            if exampleLines.contains(where: { $0.count > exampleLengthLimit }) { return "예시 질문은 한 줄에 \(exampleLengthLimit)자까지 쓸 수 있어요." }
            return StaffSettings.problem(instructions: instructions)
        }
    }

    public static let nameLimit = 12
    public static let instructionsLimit = 8000
    public static let examplesLimit = 3
    public static let exampleLengthLimit = 40

    public static func problem(instructions: String) -> String? {
        instructions.count > instructionsLimit ? "지침은 \(instructionsLimit)자까지 쓸 수 있어요." : nil
    }

    private var profiles: [String: Profile] = [:]
    private var customCommon: String?
    /// 모든 직원이 함께 읽는 자료 폴더의 경로 (없으면 nil)
    private var commonReferences: [String]?
    /// 고른 캐릭터 세트 (nil이면 기본 캐릭터)
    public var characterSet: String?
    /// 세트 이름 → 직원 id → 고친 이름. 역할과 지침은 모든 세트가 함께 씁니다.
    private var setNames: [String: [String: String]]?

    public init() {}

    public var common: String { customCommon ?? Employee.defaultCommon }

    public mutating func setCommon(_ text: String) {
        customCommon = text.trimmed == Employee.defaultCommon.trimmed ? nil : text.trimmed
    }

    public var sharedReferences: [String] {
        get { commonReferences ?? [] }
        set { commonReferences = newValue.isEmpty ? nil : newValue }
    }

    public func profile(of employee: Employee, in set: CharacterPack? = nil) -> Profile {
        var profile = profiles[employee.id] ?? Profile(employee)
        if let set { profile.name = setNames?[set.name]?[employee.id] ?? Profile(employee, in: set).name }
        return profile
    }

    /// 세트를 쓰는 중이면 이름은 그 세트에만 저장해, 기본 캐릭터의 이름을 지킵니다
    public mutating func set(_ profile: Profile, for employee: Employee, in set: CharacterPack? = nil) {
        var clean = Profile(
            name: profile.name.trimmed, role: profile.role.trimmed, instructions: profile.instructions.trimmed,
            examples: profile.exampleLines.isEmpty ? nil : profile.exampleLines.joined(separator: "\n"),
            references: profile.references?.isEmpty == true ? nil : profile.references)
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
        var result = employee.applying(profile)
        let own = profile.references ?? []
        result.references = own + sharedReferences.filter { !own.contains($0) }
        result.characterSet = set?.name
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
