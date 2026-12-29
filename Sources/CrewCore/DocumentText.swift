import Foundation
import PDFKit

/// 자료 파일에서 글자만 꺼냅니다
public enum DocumentText {
    public enum Kind: Hashable, Sendable {
        /// 그대로 읽을 수 있는 글 (메모, 코드, CSV …)
        case plain
        case pdf, word, slides, sheets, hangul
        /// macOS의 textutil이 읽는 예전 문서
        case rich
    }

    /// 읽을 수 없는 까닭. 직원이 사용자에게 그대로 알려 줄 수 있는 말로 씁니다.
    public struct Unreadable: Error, Hashable {
        public let reason: String
    }

    static let sizeLimit = 100_000_000
    static let textLimit = 20_000_000

    private static let documents: [String: Kind] = [
        "pdf": .pdf, "docx": .word, "pptx": .slides, "xlsx": .sheets, "xlsm": .sheets, "hwpx": .hangul, "rtf": .rich, "doc": .rich, "odt": .rich,
    ]
    /// 비밀 열쇠로 보이는 파일은 자료로 쓰지 않습니다
    private static let secrets: Set<String> = ["pem", "key", "p12", "pfx", "jks", "keystore", "ppk", "kdbx"]

    /// 읽을 수 있는 종류 (nil이면 읽지 못함). 모르는 확장자는 앞부분에 글자만 있는지 봅니다.
    public static func kind(of file: URL) -> Kind? {
        let type = file.pathExtension.lowercased()
        if secrets.contains(type) || file.lastPathComponent.hasPrefix("id_") && type.isEmpty { return nil }
        if let kind = documents[type] { return kind }
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 4096), !head.isEmpty else { return nil }
        if head.starts(with: [0xFF, 0xFE]) || head.starts(with: [0xFE, 0xFF]) { return .plain }
        return head.contains(0) || head.starts(with: Data("%PDF".utf8)) ? nil : .plain
    }

    public static func read(_ file: URL, as kind: Kind) throws -> String {
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= (kind == .plain ? textLimit : sizeLimit) else { throw Unreadable(reason: "파일이 너무 큽니다.") }
        let text =
            switch kind {
            case .plain: try decode(Data(contentsOf: file))
            case .pdf: try pdf(file)
            case .word: try paragraphs(file, entries: ["word/document.xml", "word/footnotes.xml"])
            case .hangul: try paragraphs(file, entries: numbered("Contents/section", in: file))
            case .slides: try slides(file)
            case .sheets: try sheets(file)
            case .rich: String(decoding: try run("/usr/bin/textutil", ["-convert", "txt", "-encoding", "UTF-8", "-stdout", file.path]), as: UTF8.self)
            }
        guard text.contains(where: { !$0.isWhitespace }) else { throw Unreadable(reason: "글자가 없는 문서입니다.") }
        return kind == .plain ? text : wrap(text)
    }

    /// UTF-8이 아니면 윈도우에서 만든 한글 파일(CP949)로 읽습니다
    static func decode(_ data: Data) throws -> String {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]), let text = String(data: data, encoding: .utf16) { return text }
        if let text = String(data: data, encoding: .utf8) { return text }
        let korean = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosKorean.rawValue))
        if let text = String(data: data, encoding: .init(rawValue: korean)) { return text }
        throw Unreadable(reason: "글자 인코딩을 알 수 없습니다.")
    }

    /// 한 줄이 너무 길면 찾은 줄이 생략되므로 낱말 사이에서 나눕니다
    static func wrap(_ text: String, width: Int = 300) -> String {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).flatMap { line -> [Substring] in
            var rest = line, lines: [Substring] = []
            while let limit = rest.index(rest.startIndex, offsetBy: width, limitedBy: rest.endIndex), limit < rest.endIndex {
                let cut = rest[..<limit].lastIndex(of: " ") ?? limit
                lines.append(rest[..<cut])
                rest = rest[cut...].drop { $0 == " " }
            }
            return lines + [rest]
        }.joined(separator: "\n")
    }

    private static func pdf(_ file: URL) throws -> String {
        guard let document = PDFDocument(url: file) else { throw Unreadable(reason: "PDF를 열지 못했습니다.") }
        guard !document.isLocked else { throw Unreadable(reason: "암호가 걸린 PDF입니다.") }
        var pages: [String] = [], hasText = false
        for index in 0..<document.pageCount {
            autoreleasepool {
                let text = document.page(at: index)?.string ?? ""
                hasText = hasText || text.contains { !$0.isWhitespace }
                pages.append("[\(index + 1)쪽]\n\(text)")
            }
        }
        guard hasText else { throw Unreadable(reason: "글자가 없는 PDF입니다. 스캔한 문서로 보입니다.") }
        return pages.joined(separator: "\n\n")
    }

    // MARK: 압축된 XML 문서 (docx, pptx, xlsx, hwpx)

    /// 프로그램을 실행해 표준 출력을 받습니다. 너무 많이 나오면 멈춥니다.
    private static func run(_ tool: String, _ arguments: [String]) throws -> Data {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        var data = Data()
        while data.count <= sizeLimit {
            let chunk = output.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            data.append(chunk)
        }
        let isTooBig = data.count > sizeLimit
        if isTooBig { process.terminate() }
        process.waitUntilExit()
        guard !isTooBig else { throw Unreadable(reason: "문서 안의 내용이 너무 큽니다.") }
        guard process.terminationStatus == 0 else { throw Unreadable(reason: "문서를 열지 못했습니다. 깨졌거나 암호가 걸려 있을 수 있습니다.") }
        return data
    }

    private static func entry(_ name: String, in file: URL) throws -> Data { try run("/usr/bin/unzip", ["-p", file.path, name]) }

    private static func names(in file: URL) throws -> [String] {
        String(decoding: try run("/usr/bin/unzip", ["-Z1", file.path]), as: UTF8.self).split(separator: "\n").map(String.init)
    }

    /// `<앞부분><번호>.xml`을 번호 순서로
    private static func numbered(_ prefix: String, in file: URL) throws -> [String] {
        try names(in: file)
            .compactMap { name -> (Int, String)? in
                guard name.hasPrefix(prefix), name.hasSuffix(".xml") else { return nil }
                return Int(name.dropFirst(prefix.count).dropLast(4)).map { ($0, name) }
            }
            .sorted { $0.0 < $1.0 }
            .map(\.1)
    }

    private static func paragraphs(_ file: URL, entries: [String]) throws -> String {
        let existing = Set(try names(in: file))
        return try entries.filter(existing.contains).map { ParagraphReader.text(try entry($0, in: file)) }.joined(separator: "\n")
    }

    private static func slides(_ file: URL) throws -> String {
        try numbered("ppt/slides/slide", in: file).enumerated().map { index, name in
            "[슬라이드 \(index + 1)]\n" + ParagraphReader.text(try entry(name, in: file))
        }.joined(separator: "\n\n")
    }

    private static func sheets(_ file: URL) throws -> String {
        let existing = Set(try names(in: file))
        func nodes(_ name: String) throws -> SheetNode? { existing.contains(name) ? SheetNode.parse(try entry(name, in: file)) : nil }
        guard let workbook = try nodes("xl/workbook.xml") else { throw Unreadable(reason: "엑셀 문서를 열지 못했습니다.") }
        let targets = Dictionary(
            (try nodes("xl/_rels/workbook.xml.rels")?.all("Relationship") ?? []).compactMap { node in
                node.attributes["Id"].flatMap { id in node.attributes["Target"].map { (id, $0) } }
            }, uniquingKeysWith: { first, _ in first })
        let book = SheetReader(
            strings: (try nodes("xl/sharedStrings.xml")?.all("si") ?? []).map(\.visibleText),
            dateStyles: SheetReader.dateStyles(try nodes("xl/styles.xml")),
            startsIn1904: ["1", "true"].contains(workbook.all("workbookPr").first?.attributes["date1904"]))
        return try workbook.all("sheet").compactMap { sheet -> String? in
            guard let target = sheet.attributes["id"].flatMap({ targets[$0] }) else { return nil }
            let path = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target
            guard let rows = try nodes(path)?.all("row") else { return nil }
            return "[시트 \(sheet.attributes["name"] ?? "")]\n" + rows.map(book.line).filter { !$0.isEmpty }.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}

/// 문단과 표가 있는 문서(docx, pptx, hwpx)의 글자. 표는 한 행을 한 줄로 씁니다.
private final class ParagraphReader: NSObject, XMLParserDelegate {
    private var result = ""
    private var isText = false
    private var cells = 0

    static func text(_ data: Data) -> String {
        let reader = ParagraphReader(), parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = reader
        parser.parse()
        return reader.result
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        switch name {
        case "t": isText = true
        case "tab": if !isText { result += "\t" }
        case "br", "lineBreak": result += cells > 0 ? " " : "\n"
        case "tc": cells += 1
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters text: String) { if isText { result += text } }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "t": isText = false
        case "p": result += cells > 0 ? " " : "\n"
        case "tc":
            cells -= 1
            result += "| "
        case "tr": result += "\n"
        default: break
        }
    }
}

/// 엑셀처럼 자리와 속성이 필요한 XML
private final class SheetNode {
    let name: String
    let attributes: [String: String]
    var children: [SheetNode] = []
    var text = ""

    init(name: String, attributes: [String: String] = [:]) {
        self.name = name
        self.attributes = attributes
    }

    static func parse(_ data: Data) -> SheetNode {
        let builder = Builder(), parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = builder
        parser.parse()
        return builder.root
    }

    func all(_ name: String) -> [SheetNode] { children.flatMap { ($0.name == name ? [$0] : []) + $0.all(name) } }

    /// 읽는 법(rPh)을 뺀 글자
    var visibleText: String { name == "t" ? text : children.filter { $0.name != "rPh" }.map(\.visibleText).joined() }

    private final class Builder: NSObject, XMLParserDelegate {
        let root = SheetNode(name: "")
        private lazy var stack = [root]

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            // 속성에는 접두사(r:id)가 남으므로 떼어 냅니다
            let plain = Dictionary(attributes.map { (String($0.key.split(separator: ":").last ?? ""), $0.value) }, uniquingKeysWith: { first, _ in first })
            let node = SheetNode(name: name, attributes: plain)
            stack.last?.children.append(node)
            stack.append(node)
        }

        func parser(_ parser: XMLParser, foundCharacters text: String) { stack.last?.text += text }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { stack.removeLast() }
    }
}

/// 엑셀 한 행을 `값 | 값` 한 줄로 바꿉니다. 날짜는 일련번호로 저장되므로 날짜로 되돌립니다.
private struct SheetReader {
    let strings: [String]
    let dateStyles: Set<Int>
    let startsIn1904: Bool

    static func dateStyles(_ styles: SheetNode?) -> Set<Int> {
        guard let styles else { return [] }
        let custom = styles.all("numFmt").filter { node in
            // 따옴표와 대괄호 안의 글자는 서식이 아님
            let code = (node.attributes["formatCode"] ?? "").replacingOccurrences(of: #""[^"]*"|\[[^\]]*\]"#, with: "", options: .regularExpression)
            return code.lowercased().contains { "ymdh".contains($0) }
        }.compactMap { $0.attributes["numFmtId"].flatMap(Int.init) }
        let dates = Set(custom).union(14...22).union(27...36).union(45...47).union(50...58)
        let cells = styles.all("cellXfs").first?.children ?? []
        return Set(cells.indices.filter { cells[$0].attributes["numFmtId"].flatMap(Int.init).map(dates.contains) ?? false })
    }

    func line(_ row: SheetNode) -> String {
        var cells: [String] = []
        for cell in row.children where cell.name == "c" {
            // 빈칸을 건너뛴 자리도 채워야 열이 맞습니다
            let letters = (cell.attributes["r"] ?? "").prefix { $0.isLetter }
            let column = letters.unicodeScalars.reduce(0) { $0 * 26 + Int($1.value) - 64 }
            while cells.count < min(column - 1, 1000) { cells.append("") }
            cells.append(value(cell).replacingOccurrences(of: "\n", with: " "))
        }
        while cells.last?.isEmpty == true { cells.removeLast() }
        return cells.joined(separator: " | ")
    }

    private func value(_ cell: SheetNode) -> String {
        let raw = cell.children.first { $0.name == "v" }?.text ?? ""
        switch cell.attributes["t"] {
        case "s": return Int(raw).flatMap { strings.indices.contains($0) ? strings[$0] : nil } ?? ""
        case "inlineStr": return cell.visibleText
        case "b": return raw == "1" ? "참" : "거짓"
        case "str", "e", "d": return raw
        default:
            guard let style = cell.attributes["s"].flatMap(Int.init), dateStyles.contains(style), let serial = Double(raw), serial >= 0, serial < 2_958_466 else { return raw }
            return date(serial)
        }
    }

    private func date(_ serial: Double) -> String {
        let seconds = (serial * 86400).rounded()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = serial < 1 ? "HH:mm" : seconds.truncatingRemainder(dividingBy: 86400) == 0 ? "yyyy-MM-dd" : "yyyy-MM-dd HH:mm"
        // 엑셀의 1일은 1900-01-01이고, 없는 날(1900-02-29)이 끼어 있어 1899-12-30부터 셉니다
        return formatter.string(from: Date(timeIntervalSince1970: seconds + (startsIn1904 ? -2_082_844_800 : -2_209_161_600)))
    }
}
