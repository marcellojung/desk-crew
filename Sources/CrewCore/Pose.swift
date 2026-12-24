/// 직원 그림의 장면
public enum Pose: String, CaseIterable, Sendable {
    case idle, blink, work1, work2, arrived, failed

    /// 그 장면의 그림이 없을 때 대신 쓸 장면
    private var chain: [Pose] {
        switch self {
        case .idle: [.idle]
        case .blink, .arrived, .failed, .work1: [self, .idle]
        case .work2: [.work2, .work1, .idle]
        }
    }

    public struct File: Hashable, Sendable {
        public let name: String
        public let isCustom: Bool
    }

    /// 찾아볼 그림 파일 순서. 개인 그림(직원 id 이름)이 하나라도 맞으면 기본 그림과 섞이지 않습니다.
    public func files(id: String, character: String) -> [File] {
        chain.map { File(name: "\(id)-\($0.rawValue).png", isCustom: true) }
            + [File(name: "\(id).png", isCustom: true)]
            + chain.map { File(name: "\(character)-\($0.rawValue).png", isCustom: false) }
    }
}
