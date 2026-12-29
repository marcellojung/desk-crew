import Foundation

/// 사용자가 연결한 자료 폴더
public enum ReferenceFolder {
    public static let limit = 5
    public static let fileLimit = 3000

    /// 자료가 아닌 것이 잔뜩 든 폴더
    private static let ignored: Set<String> = ["node_modules", "Pods", "DerivedData", "__pycache__", "venv"]

    /// 연결할 수 없는 까닭 (nil이면 연결할 수 있음)
    public static func problem(_ folder: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String? {
        let path = folder.standardizedFileURL.path, home = home.standardizedFileURL.path
        if home == path || home.hasPrefix(path == "/" ? "/" : path + "/") { return "홈 폴더 전체는 연결할 수 없어요. 그 안에 자료만 모은 폴더를 골라 주세요." }
        if (path + "/").hasPrefix(home + "/Library/") { return "앱과 시스템 파일이 있는 폴더는 연결할 수 없어요." }
        return nil
    }

    /// 폴더 이름. 같은 이름이 있으면 번호를 붙입니다.
    public static func names(_ folders: [String]) -> [String] {
        var names: [String] = []
        for folder in folders {
            let base = (folder as NSString).lastPathComponent
            var name = base, number = 2
            while names.contains(name) {
                name = "\(base) \(number)"
                number += 1
            }
            names.append(name)
        }
        return names
    }

    public struct Contents: Hashable, Sendable {
        /// 폴더 안에서의 경로와 종류
        public var readable: [String: DocumentText.Kind] = [:]
        public var unreadable: [String] = []
        /// 파일이 너무 많아 일부만 봄
        public var isCut = false
    }

    /// 폴더 안의 파일. 숨긴 파일, 바로가기, 앱 같은 묶음은 보지 않습니다. 폴더를 열 수 없으면 nil.
    public static func scan(_ folder: URL, limit: Int = fileLimit) -> Contents? {
        let root = folder.resolvingSymlinksInPath()
        guard (try? FileManager.default.contentsOfDirectory(atPath: root.path)) != nil,
            let files = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey], options: [.skipsHiddenFiles, .skipsPackageDescendants, .producesRelativePathURLs])
        else { return nil }
        var contents = Contents()
        for case let file as URL in files {
            if Task.isCancelled { break }
            let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
            if values?.isDirectory == true, ignored.contains(file.lastPathComponent) { files.skipDescendants() }
            guard values?.isRegularFile == true else { continue }
            guard contents.readable.count + contents.unreadable.count < limit else {
                contents.isCut = true
                break
            }
            let path = file.relativePath
            if let kind = DocumentText.kind(of: file) { contents.readable[path] = kind } else { contents.unreadable.append(path) }
        }
        contents.unreadable.sort()
        return contents
    }
}

/// 직원 한 명이 읽는 자료함: 연결한 폴더를 글자로 바꿔 둔 사본입니다. 직원은 이 사본만 읽으므로 원본을 고칠 수 없습니다.
public struct ReferenceLibrary: Sendable {
    public let folder: URL
    static let notes = "_읽지 못한 파일.txt"

    public init(folder: URL) { self.folder = folder }

    /// 연결한 자료가 없어지면 사본도 남기지 않습니다
    public func clear() { try? FileManager.default.removeItem(at: folder) }

    /// 바뀐 파일만 다시 바꾸고, 없어지거나 연결을 끊은 자료는 지웁니다.
    /// - Returns: 지금 열 수 없는 폴더의 이름
    @discardableResult
    public func sync(_ sources: [String], progress: (Int, Int) -> Void = { _, _ in }) throws -> [String] {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let names = ReferenceFolder.names(sources)
        for old in try manager.contentsOfDirectory(atPath: folder.path) where !names.contains(old) {
            try manager.removeItem(at: folder.appendingPathComponent(old))
        }
        var missing: [String] = []
        for (name, source) in zip(names, sources) {
            let source = URL(fileURLWithPath: source).resolvingSymlinksInPath(), copy = folder.appendingPathComponent(name)
            guard let contents = ReferenceFolder.scan(source) else {
                missing.append(name)
                try? manager.removeItem(at: copy)
                continue
            }
            try Task.checkCancellation()
            try sync(contents, from: source, to: copy, progress: progress)
        }
        return missing
    }

    private func sync(_ contents: ReferenceFolder.Contents, from source: URL, to copy: URL, progress: (Int, Int) -> Void) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: copy, withIntermediateDirectories: true)
        var expected: Set<String> = [Self.notes], stale: [(from: URL, to: URL, kind: DocumentText.Kind, date: Date)] = []
        for (path, kind) in contents.readable {
            // 바꾼 사본에는 .txt를 덧붙여 원본과 구분합니다
            let name = kind == .plain ? path : path + ".txt"
            expected.insert(name)
            let from = source.appendingPathComponent(path), to = copy.appendingPathComponent(name)
            guard let date = Self.date(from) else { continue }
            if let known = Self.date(to), abs(known.timeIntervalSince(date)) < 0.01 { continue }
            stale.append((from, to, kind, date))
        }
        for (index, file) in stale.enumerated() {
            try Task.checkCancellation()
            progress(index, stale.count)
            var text: String
            do {
                text = try DocumentText.read(file.from, as: file.kind)
            } catch let error as DocumentText.Unreadable {
                text = "[읽지 못한 파일] \(error.reason)"  // 다음에 또 바꿔 보지 않고, 직원이 까닭을 알려 줄 수 있게
            } catch {
                continue
            }
            try manager.createDirectory(at: file.to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file.to, options: .atomic)
            try manager.setAttributes([.modificationDate: file.date, .posixPermissions: 0o600], ofItemAtPath: file.to.path)
        }
        var note = contents.unreadable.prefix(200).joined(separator: "\n")
        if contents.isCut { note += "\n(파일이 \(ReferenceFolder.fileLimit)개를 넘어 나머지는 보지 못했습니다.)" }
        let noteFile = copy.appendingPathComponent(Self.notes)
        if note.isEmpty {
            try? manager.removeItem(at: noteFile)
        } else {
            try Data("이 폴더에 있지만 형식 때문에 읽지 못한 파일:\n\(note)\n".utf8).write(to: noteFile, options: .atomic)
        }
        for case let path as String in manager.enumerator(atPath: copy.path) ?? .init() where !expected.contains(path) {
            var isFolder: ObjCBool = false
            let file = copy.appendingPathComponent(path)
            if manager.fileExists(atPath: file.path, isDirectory: &isFolder), !isFolder.boolValue { try? manager.removeItem(at: file) }
        }
    }

    private static func date(_ file: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    }

    /// 직원이 읽은 사본의 원본. 자료함 밖이거나 원본이 없으면 nil.
    public func original(of path: String, in sources: [String]) -> String? {
        let root = folder.resolvingSymlinksInPath().path + "/"
        let file = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        guard file.hasPrefix(root) else { return nil }
        let relative = String(file.dropFirst(root.count))
        for (name, source) in zip(ReferenceFolder.names(sources), sources) where relative.hasPrefix(name + "/") {
            let candidate = (source as NSString).appendingPathComponent(String(relative.dropFirst(name.count + 1)))
            return [candidate, String(candidate.dropLast(candidate.hasSuffix(".txt") ? 4 : 0))].first(where: FileManager.default.fileExists)
        }
        return nil
    }
}
