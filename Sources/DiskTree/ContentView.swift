import AppKit
import SwiftUI

struct ContentView: View {
    @Bindable var model: ScanModel
    @State private var nodeToDelete: Node?
    @State private var choosingFolder = false
    @State private var selection: Node.ID?

    var body: some View {
        content
            .frame(minWidth: 560, minHeight: 400)
            .navigationTitle(model.folder?.lastPathComponent ?? "DiskTree")
            .toolbar {
                Button("Choose Folder", systemImage: "folder") { choosingFolder = true }
                    .help("Choose a folder to measure")
                    .keyboardShortcut("o")
                Button("Rescan", systemImage: "arrow.clockwise") { model.rescan() }
                    .help("Scan this folder again")
                    .keyboardShortcut("r")
                    .disabled(model.folder == nil || model.isScanning)
            }
            .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
                if case .success(let url) = result { model.scan(url) }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first(where: \.hasDirectoryPath) else { return false }
                model.scan(url)
                return true
            }
            .confirmationDialog(
                "Move “\(nodeToDelete?.name ?? "")” to the Trash?",
                isPresented: Binding(get: { nodeToDelete != nil }, set: { if !$0 { nodeToDelete = nil } }),
                presenting: nodeToDelete
            ) { node in
                Button("Move to Trash", role: .destructive) {
                    Task { await model.moveToTrash(node) }
                }
            } message: { node in
                Text("\(node.path)\n\(node.size.fileSize). The space is freed when you empty the Trash.")
            }
            .alert(
                "Could not move to the Trash",
                isPresented: Binding(
                    get: { model.deleteError != nil }, set: { if !$0 { model.deleteError = nil } }),
                presenting: model.deleteError
            ) { _ in
            } message: { Text($0) }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .idle:
            ContentUnavailableView {
                Label("See what’s using your disk", systemImage: "internaldrive")
            } description: {
                Text("Choose a folder, or drop one here.")
            } actions: {
                Button("Scan Home Folder") { model.scan(.homeDirectory) }
                    .buttonStyle(.borderedProminent)
                Button("Scan Whole Disk") { model.scan(URL(filePath: "/")) }
                Button("Choose Folder…") { choosingFolder = true }
            }
        case .scanning(let progress):
            VStack(spacing: 12) {
                ProgressView()
                Text("\(progress.files.formatted()) files, \(progress.bytes.fileSize)")
                    .monospacedDigit()
                Text(progress.currentPath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Button("Cancel") { model.cancel() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()
            .frame(maxWidth: 480, maxHeight: .infinity)
            .frame(maxWidth: .infinity)
        case .done(let result):
            results(result)
        case .failed(let message):
            ContentUnavailableView {
                Label("Scan failed", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Choose Folder…") { choosingFolder = true }
            }
        }
    }

    private func results(_ result: ScanResult) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(result.root.size.fileSize).font(.title2.bold())
                Text("in \(result.root.fileCount.formatted()) files")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(result.root.path)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding()

            if result.unreadable > 0 { UnreadableBanner(count: result.unreadable) }
            Divider()

            if let children = result.root.children {
                List(children, children: \.children, selection: $selection) { node in
                    NodeRow(node: node) { nodeToDelete = node }
                }
                    .id(result.root.id)
            } else {
                ContentUnavailableView("This folder is empty", systemImage: "folder")
            }
        }
    }
}

private struct UnreadableBanner: View {
    let count: Int

    var body: some View {
        HStack {
            Image(systemName: "lock.fill").foregroundStyle(.orange)
            Text("\(count == 1 ? "1 item" : "\(count.formatted()) items") could not be read, so sizes may be too low.")
            Spacer()
            Button("Full Disk Access Settings…") {
                NSWorkspace.shared.open(
                    URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
            }
            .help("Allow DiskTree here, then quit and reopen it")
        }
        .font(.callout)
        .padding(.horizontal)
        .padding(.bottom, 10)
    }
}

private struct NodeRow: View {
    let node: Node
    let onDelete: () -> Void

    var body: some View {
        let canDelete = Trash.canDelete(node)
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(node.kind == .folder ? Color.accentColor : .secondary)
                .frame(width: 18)
            Text(node.name)
                .foregroundStyle(node.kind == .smallFiles ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 12)
            SizeBar(fraction: node.fraction)
            Text(node.fraction, format: .percent.precision(.fractionLength(0)))
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .trailing)
            Text(node.size.fileSize)
                .frame(width: 80, alignment: .trailing)
            // Kept in the layout when unavailable so the columns stay aligned.
            Button("Move to Trash", systemImage: "trash", action: onDelete)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Move “\(node.name)” to the Trash")
                .opacity(canDelete ? 1 : 0)
                .disabled(!canDelete)
                .accessibilityHidden(!canDelete)
        }
        .monospacedDigit()
        .help(node.path)
        .contextMenu {
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: node.path)])
            }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(node.path, forType: .string)
            }
            if canDelete {
                Divider()
                Button("Move to Trash…", role: .destructive, action: onDelete)
            }
        }
    }

    private var icon: String {
        switch node.kind {
        case .folder: "folder.fill"
        case .file: "doc"
        case .smallFiles: "doc.on.doc"
        }
    }
}

private struct SizeBar: View {
    let fraction: Double

    var body: some View {
        Capsule()
            .fill(.quaternary)
            .overlay(alignment: .leading) {
                Capsule().fill(Color.accentColor).frame(width: 110 * fraction)
            }
            .frame(width: 110, height: 6)
            .accessibilityHidden(true)
    }
}

extension Int64 {
    var fileSize: String { formatted(.byteCount(style: .file)) }
}
