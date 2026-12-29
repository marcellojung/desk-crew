import Foundation

/// 직원에게 맡길 분야. `Resources/fields.json`에 있으며, 고르면 역할·지침·예시 질문을 채웁니다.
public struct Field: Codable, Hashable, Identifiable, Sendable {
    public let name: String
    public let role: String
    public let instructions: String
    /// 빈 대화창의 예시 질문
    public let examples: [String]
    /// 자료 폴더에 넣으면 좋은 것
    public let references: String

    public var id: String { name }

    public static func load(_ file: URL) throws -> [Field] { try JSONDecoder().decode([Field].self, from: Data(contentsOf: file)) }
}
