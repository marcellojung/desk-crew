import AppKit
import CrewCore
import SwiftUI

/// 설정에서 자료 폴더를 연결하고 끊는 칸
struct ReferencePicker: View {
    let detail: String
    @Binding var folders: [String]
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("참고 자료").font(.headline)
                Spacer()
                Button("폴더 추가…", action: add)
                    .controlSize(.small)
                    .disabled(folders.count >= ReferenceFolder.limit)
                    .help("자료 폴더는 \(ReferenceFolder.limit)개까지 연결할 수 있어요.")
            }
            Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !folders.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(zip(folders, ReferenceFolder.names(folders))), id: \.0) { path, name in
                        if path != folders.first { Divider() }
                        ReferenceRow(path: path, name: name) { folders.removeAll { $0 == path } }
                    }
                }
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)) }
            }
            if let problem { Text(problem).font(.caption).foregroundStyle(.red) }
        }
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "연결"
        panel.message = "직원이 읽을 자료가 든 폴더를 고르세요."
        guard panel.runModal() == .OK else { return }
        problem = nil
        for url in panel.urls where !folders.contains(url.path) {
            if let reason = ReferenceFolder.problem(url) {
                problem = reason
            } else if folders.count < ReferenceFolder.limit {
                folders.append(url.path)
            } else {
                problem = "자료 폴더는 \(ReferenceFolder.limit)개까지 연결할 수 있어요."
            }
        }
    }
}

private struct ReferenceRow: View {
    let path: String
    let name: String
    let remove: () -> Void
    @State private var status = Status.checking

    private enum Status {
        case checking, missing
        case ready(ReferenceFolder.Contents)
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "folder.fill").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 13)).lineLimit(1)
                summary.font(.caption)
            }
            Spacer(minLength: 8)
            Button("Finder에서 보기", systemImage: "arrow.up.forward.square") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
            Button("\(name) 연결 끊기", systemImage: "xmark.circle.fill", action: remove).help("연결만 끊어요. 원본 폴더는 그대로 있어요.")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .help(path)
        .task(id: path) {
            let folder = URL(fileURLWithPath: path)
            let scan = Task.detached(priority: .userInitiated) { ReferenceFolder.scan(folder) }
            status = await scan.value.map(Status.ready) ?? .missing
        }
    }

    @ViewBuilder private var summary: some View {
        switch status {
        case .checking: Text("확인하고 있어요").foregroundStyle(.secondary)
        case .missing: Text("폴더를 열 수 없어요. 옮겼거나 권한이 없을 수 있어요.").foregroundStyle(.red)
        case .ready(let contents):
            let skipped = contents.unreadable.isEmpty ? "" : " · 읽을 수 없는 파일 \(contents.unreadable.count)개"
            let cut = contents.isCut ? " · 파일이 많아 \(ReferenceFolder.fileLimit)개까지만 읽어요" : ""
            Text("읽을 수 있는 파일 \(contents.readable.count)개\(skipped)\(cut)")
                .foregroundStyle(contents.readable.isEmpty ? .orange : .secondary)
                .help(contents.unreadable.prefix(20).joined(separator: "\n"))
        }
    }
}

/// 답 아래에 보이는, 열어 본 자료
struct SourceList: View {
    let paths: [String]
    private static let shown = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("읽은 자료")
            ForEach(paths.prefix(Self.shown), id: \.self) { path in
                Button((path as NSString).lastPathComponent, systemImage: "doc.text") { Self.open(path) }
                    .buttonStyle(.link)
                    .help(path)
            }
            if paths.count > Self.shown { Text("외 \(paths.count - Self.shown)개").help(paths.dropFirst(Self.shown).joined(separator: "\n")) }
        }
    }

    /// 문서는 열고, 스크립트처럼 열면 실행될 수 있는 파일은 Finder에서 자리만 보여 줍니다
    static func open(_ path: String) {
        let file = URL(fileURLWithPath: path)
        let documents: Set<String> = ["pdf", "docx", "doc", "rtf", "odt", "pptx", "xlsx", "hwpx", "txt", "md", "csv"]
        if documents.contains(file.pathExtension.lowercased()), NSWorkspace.shared.open(file) { return }
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }
}
