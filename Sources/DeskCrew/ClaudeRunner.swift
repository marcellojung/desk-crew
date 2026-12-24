import CrewCore
import Foundation

/// Claude Code를 한 번 실행해 답 하나를 받습니다
final class ClaudeRunner: @unchecked Sendable {
    private let process = Process()

    /// - Parameters:
    ///   - onEvent: 읽은 순서대로 메인에서 부릅니다
    ///   - onExit: 출력을 모두 읽은 뒤 한 번 부릅니다 (종료 코드, 표준 오류의 끝부분)
    func start(
        executable: String, arguments: [String], prompt: String, folder: URL,
        onEvent: @escaping @MainActor (StreamEvent) -> Void, onExit: @escaping @MainActor (Int32, String) -> Void
    ) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let input = Pipe(), output = Pipe(), errors = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = ClaudeCommand.environment(from: ProcessInfo.processInfo.environment, executable: executable)
        process.currentDirectoryURL = folder
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        try process.run()

        let group = DispatchGroup()
        let queue = DispatchQueue.global(qos: .userInitiated)
        queue.async {
            try? input.fileHandleForWriting.write(contentsOf: Data(prompt.utf8))
            try? input.fileHandleForWriting.close()
        }
        var errorText = Data()
        queue.async(group: group) { errorText = errors.fileHandleForReading.readDataToEndOfFile() }
        queue.async(group: group) {
            var buffer = LineBuffer()
            func emit(_ line: Data) {
                guard let event = StreamEvent.parse(line) else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { onEvent(event) } }
            }
            while true {
                let chunk = output.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk).forEach(emit)
            }
            if let last = buffer.flush() { emit(last) }
        }
        group.notify(queue: queue) { [process] in
            process.waitUntilExit()
            let code = process.terminationStatus
            let text = String(decoding: errorText.suffix(2000), as: UTF8.self)
            DispatchQueue.main.async { MainActor.assumeIsolated { onExit(code, text) } }
        }
    }

    func stop() {
        if process.isRunning { process.terminate() }
    }
}
