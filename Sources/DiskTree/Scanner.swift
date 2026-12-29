import Darwin
import Foundation
import os

/// One row in the tree. Mutated only while scanning, read-only afterwards.
final class Node: Identifiable, @unchecked Sendable {
    enum Kind { case folder, file, smallFiles }

    let name: String
    /// For `.smallFiles` this is the containing folder.
    let path: String
    let kind: Kind
    fileprivate(set) var size: Int64 = 0
    fileprivate(set) var fileCount = 0
    fileprivate(set) var children: [Node]?
    /// Share of the parent folder's size, 0...1.
    fileprivate(set) var fraction: Double = 0

    /// Based on the path, so a row stays expanded when `removing` replaces its node.
    struct ID: Hashable {
        let path: String
        let kind: Kind
    }

    var id: ID { ID(path: path, kind: kind) }

    fileprivate init(name: String, path: String, kind: Kind) {
        self.name = name
        self.path = path
        self.kind = kind
    }

    /// A copy of this tree without `target`, with sizes updated up to the root.
    /// Untouched subtrees are shared. Returns nil if `target` is not in the tree.
    func removing(_ target: Node) -> Node? {
        guard let children else { return nil }
        var remaining = children
        if let index = children.firstIndex(where: { $0.id == target.id }) {
            remaining.remove(at: index)
        } else if let index = children.firstIndex(where: {
            $0.kind == .folder && Trash.isInside(target.path, $0.path)
        }), let updated = children[index].removing(target) {
            remaining[index] = updated
        } else {
            return nil
        }

        let copy = Node(name: name, path: path, kind: kind)
        let oldSize = children.reduce(0) { $0 + $1.size }
        copy.size = size - oldSize + remaining.reduce(0) { $0 + $1.size }
        copy.fileCount = remaining.reduce(0) { $0 + $1.fileCount }
        copy.children = remaining.isEmpty ? nil : remaining
            .sorted { $0.size > $1.size }
            .map { child in
                let row = Node(name: child.name, path: child.path, kind: child.kind)
                row.size = child.size
                row.fileCount = child.fileCount
                row.children = child.children
                row.fraction = copy.size > 0 ? Double(child.size) / Double(copy.size) : 0
                return row
            }
        copy.fraction = fraction
        return copy
    }
}

struct ScanResult: Sendable {
    let root: Node
    /// Items that could not be read, usually because of macOS privacy protection.
    let unreadable: Int
}

struct ScanProgress: Sendable {
    var files = 0
    var bytes: Int64 = 0
    var currentPath = ""
}

/// Lets the UI stop a running scan from another thread.
final class CancelFlag: Sendable {
    private let flag = OSAllocatedUnfairLock(initialState: false)
    var isSet: Bool { flag.withLock { $0 } }
    func set() { flag.withLock { $0 = true } }
}

enum ScanError: LocalizedError {
    case cannotOpen(String)

    var errorDescription: String? {
        switch self {
        case .cannotOpen(let path): "Could not read “\(path)”."
        }
    }
}

/// Measures a folder using several threads. Sizes are space used on disk, like `du`.
final class Scanner: @unchecked Sendable {
    /// Files below this size are grouped into one row per folder, which keeps
    /// memory use reasonable on disks with millions of files.
    static let smallFileLimit: Int64 = 1_000_000
    private static let workerCount = 8

    private struct FileID: Hashable {
        let device: dev_t
        let inode: UInt64
    }

    private struct HardLink {
        let id: FileID
        let name: String
        let size: Int64
    }

    /// A folder that is waiting for its own listing or for its subfolders.
    private final class Folder {
        let node: Node
        let parent: Folder?
        var pending = 1
        var children: [Node] = []
        var smallSize: Int64 = 0
        var smallCount = 0

        init(path: String, name: String, parent: Folder?) {
            node = Node(name: name, path: path, kind: .folder)
            self.parent = parent
        }

        func path(of name: String) -> String {
            node.path.hasSuffix("/") ? node.path + name : node.path + "/" + name
        }

        func addFile(name: String, size: Int64) {
            node.size += size
            node.fileCount += 1
            if size >= Scanner.smallFileLimit {
                let file = Node(name: name, path: path(of: name), kind: .file)
                file.size = size
                file.fileCount = 1
                children.append(file)
            } else {
                smallSize += size
                smallCount += 1
            }
        }
    }

    private struct Listing {
        var subfolders: [Folder] = []
        var hardLinks: [HardLink] = []
        var unreadable = 0
    }

    private let rootPath: String
    private let devices: Set<dev_t>
    private let cancelFlag: CancelFlag
    private let onProgress: @Sendable (ScanProgress) -> Void

    // Everything below is guarded by `condition`.
    private let condition = NSCondition()
    private var queue: [Folder]
    private var active = 0
    private var seenHardLinks: Set<FileID> = []
    private var unreadable = 0
    private var progress = ScanProgress()
    private var lastReport = ContinuousClock.now

    /// Blocking; call it off the main thread.
    static func scan(
        path: String,
        cancelFlag: CancelFlag = CancelFlag(),
        onProgress: @escaping @Sendable (ScanProgress) -> Void = { _ in }
    ) throws -> ScanResult {
        // Resolves symlinks in the starting path; links found later are not followed.
        guard let resolved = realpath(path, nil) else { throw ScanError.cannotOpen(path) }
        defer { free(resolved) }
        let rootPath = String(cString: resolved)

        let descriptor = open(rootPath, O_RDONLY | O_DIRECTORY)
        guard descriptor >= 0 else { throw ScanError.cannotOpen(path) }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw ScanError.cannotOpen(path) }

        // Stay on the starting disk. "/" is really two volumes joined together:
        // the system volume and the Data volume that holds /Users and the rest.
        var devices: Set<dev_t> = [info.st_dev]
        if rootPath == "/", stat("/System/Volumes/Data", &info) == 0 { devices.insert(info.st_dev) }

        let root = Folder(path: rootPath, name: (rootPath as NSString).lastPathComponent, parent: nil)
        let scanner = Scanner(root, devices, cancelFlag, onProgress)
        DispatchQueue.concurrentPerform(iterations: workerCount) { _ in scanner.work() }
        if cancelFlag.isSet { throw CancellationError() }
        return ScanResult(root: root.node, unreadable: scanner.unreadable)
    }

    private init(
        _ root: Folder, _ devices: Set<dev_t>, _ cancelFlag: CancelFlag,
        _ onProgress: @escaping @Sendable (ScanProgress) -> Void
    ) {
        rootPath = root.node.path
        queue = [root]
        self.devices = devices
        self.cancelFlag = cancelFlag
        self.onProgress = onProgress
    }

    private func work() {
        let bufferSize = 128 * 1024
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 8)
        defer { buffer.deallocate() }

        while let folder = nextFolder() {
            let listing = autoreleasepool { read(folder, buffer, bufferSize) }
            complete(folder, listing)
        }
    }

    private func nextFolder() -> Folder? {
        condition.lock()
        defer { condition.unlock() }
        while queue.isEmpty, active > 0 { condition.wait() }
        guard !cancelFlag.isSet, let folder = queue.popLast() else { return nil }
        active += 1
        return folder
    }

    private func complete(_ folder: Folder, _ listing: Listing) {
        condition.lock()
        defer { condition.unlock() }
        // Count a file with several hard links only once.
        for link in listing.hardLinks where seenHardLinks.insert(link.id).inserted {
            folder.addFile(name: link.name, size: link.size)
        }
        unreadable += listing.unreadable
        progress.files += folder.node.fileCount
        progress.bytes += folder.node.size
        folder.pending += listing.subfolders.count
        queue.append(contentsOf: listing.subfolders)
        active -= 1

        // Close this folder, then every parent that was only waiting for it.
        var current: Folder? = folder
        while let done = current {
            done.pending -= 1
            guard done.pending == 0 else { break }
            Self.finish(done)
            if let parent = done.parent {
                parent.children.append(done.node)
                parent.node.size += done.node.size
                parent.node.fileCount += done.node.fileCount
            }
            current = done.parent
        }

        let now = ContinuousClock.now
        if now - lastReport > .milliseconds(100) {
            lastReport = now
            progress.currentPath = folder.node.path
            onProgress(progress)
        }
        condition.broadcast()
    }

    /// Lists one folder. Only touches `folder`, which no other thread uses yet.
    private func read(_ folder: Folder, _ buffer: UnsafeMutableRawPointer, _ bufferSize: Int) -> Listing {
        var listing = Listing()
        let descriptor = open(folder.node.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else {
            // A folder deleted during the scan is not a problem worth reporting.
            if errno != ENOENT { listing.unreadable = 1 }
            return listing
        }
        defer { close(descriptor) }

        var info = stat()
        guard fstat(descriptor, &info) == 0, devices.contains(info.st_dev) else { return listing }

        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.commonattr = Attr.returned | Attr.error | Attr.name | Attr.device
            | Attr.type | Attr.flags | Attr.fileID
        request.dirattr = Attr.mountStatus
        request.fileattr = Attr.linkCount | Attr.allocatedSize

        while !cancelFlag.isSet {
            let count = getattrlistbulk(descriptor, &request, buffer, bufferSize, 0)
            if count == 0 { break }
            if count < 0 {
                if errno == EINTR { continue }
                listing.unreadable += 1
                break
            }
            var entry = UnsafeRawPointer(buffer)
            for _ in 0..<count {
                add(entry, to: folder, &listing)
                entry += Int(entry.loadUnaligned(as: UInt32.self))
            }
        }
        return listing
    }

    /// Decodes one getattrlistbulk record: a length, the set of attributes that
    /// are present, then those attributes in a fixed order.
    private func add(_ entry: UnsafeRawPointer, to folder: Folder, _ listing: inout Listing) {
        var cursor = entry + MemoryLayout<UInt32>.size
        func next<T: BitwiseCopyable>(_ type: T.Type) -> T {
            defer { cursor += MemoryLayout<T>.size }
            return cursor.loadUnaligned(as: type)
        }

        let present = next(attribute_set_t.self)
        if present.commonattr & Attr.error != 0, next(UInt32.self) != 0 {
            listing.unreadable += 1
            return
        }
        var name = ""
        if present.commonattr & Attr.name != 0 {
            let start = cursor
            let reference = next(attrreference_t.self)
            name = String(cString: (start + Int(reference.attr_dataoffset)).assumingMemoryBound(to: CChar.self))
        }
        let device = present.commonattr & Attr.device != 0 ? next(dev_t.self) : 0
        let type = present.commonattr & Attr.type != 0 ? next(UInt32.self) : 0
        let flags = present.commonattr & Attr.flags != 0 ? next(UInt32.self) : 0
        let inode = present.commonattr & Attr.fileID != 0 ? next(UInt64.self) : 0

        if type == 2 /* VDIR */ {
            let mountStatus = present.dirattr & Attr.mountStatus != 0 ? next(UInt32.self) : 0
            let path = folder.path(of: name)
            // Skip automount triggers, the Data volume's second mount point, and
            // cloud folders whose contents have not been downloaded.
            if mountStatus & 2 /* DIR_MNTSTATUS_TRIGGER */ != 0
                || (rootPath == "/" && path == "/System/Volumes")
                || flags & 0x4000_0000 /* SF_DATALESS */ != 0 { return }
            listing.subfolders.append(Folder(path: path, name: name, parent: folder))
        } else {
            let links = present.fileattr & Attr.linkCount != 0 ? next(UInt32.self) : 1
            let size = present.fileattr & Attr.allocatedSize != 0 ? next(Int64.self) : 0
            if links > 1 {
                listing.hardLinks.append(
                    HardLink(id: FileID(device: device, inode: inode), name: name, size: size))
            } else {
                folder.addFile(name: name, size: size)
            }
        }
    }

    /// Attribute bits from <sys/attr.h>, as the unsigned type `attrlist` needs.
    private enum Attr {
        static let returned: attrgroup_t = 0x8000_0000
        static let error: attrgroup_t = 0x2000_0000
        static let name: attrgroup_t = 0x0000_0001
        static let device: attrgroup_t = 0x0000_0002
        static let type: attrgroup_t = 0x0000_0008
        static let flags: attrgroup_t = 0x0004_0000
        static let fileID: attrgroup_t = 0x0200_0000
        static let mountStatus: attrgroup_t = 0x0000_0004
        static let linkCount: attrgroup_t = 0x0000_0001
        static let allocatedSize: attrgroup_t = 0x0000_0004
    }

    private static func finish(_ folder: Folder) {
        var children = folder.children
        if folder.smallCount > 0 {
            let count = folder.smallCount
            let name = count == 1 ? "1 small file" : "\(count.formatted()) small files"
            let node = Node(name: name, path: folder.node.path, kind: .smallFiles)
            node.size = folder.smallSize
            node.fileCount = count
            children.append(node)
        }
        guard !children.isEmpty else { return }
        children.sort { $0.size > $1.size }
        if folder.node.size > 0 {
            for child in children {
                child.fraction = Double(child.size) / Double(folder.node.size)
            }
        }
        folder.node.children = children
    }
}
