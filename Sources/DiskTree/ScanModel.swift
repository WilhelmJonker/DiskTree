import Foundation
import Observation

@MainActor @Observable
final class ScanModel {
    enum State: Sendable {
        case idle
        case scanning(ScanProgress)
        case done(ScanResult)
        case failed(String)
    }

    private(set) var state = State.idle
    private(set) var folder: URL?
    var deleteError: String?
    private var cancelFlag = CancelFlag()
    private var scanID = 0

    var isScanning: Bool {
        if case .scanning = state { true } else { false }
    }

    func scan(_ url: URL) {
        cancelFlag.set()
        scanID += 1
        let id = scanID
        folder = url
        state = .scanning(ScanProgress())
        let path = url.path(percentEncoded: false)

        let flag = CancelFlag()
        cancelFlag = flag

        DispatchQueue.global(qos: .userInitiated).async {
            let outcome: State
            do {
                let result = try Scanner.scan(path: path, cancelFlag: flag) { progress in
                    Task { @MainActor in self.report(progress, id: id) }
                }
                outcome = .done(result)
            } catch is CancellationError {
                return
            } catch {
                outcome = .failed(error.localizedDescription)
            }
            Task { @MainActor in self.finish(outcome, id: id) }
        }
    }

    func rescan() {
        if let folder { scan(folder) }
    }

    func cancel() {
        cancelFlag.set()
        scanID += 1
        state = .idle
    }

    func moveToTrash(_ node: Node) async {
        let id = scanID
        do {
            try await Trash.move(node.path)
        } catch CocoaError.userCancelled {
            return
        } catch {
            deleteError = error.localizedDescription
            return
        }
        // Skip the update if another scan was started in the meantime.
        if id == scanID, case .done(let result) = state, let root = result.root.removing(node) {
            state = .done(ScanResult(root: root, unreadable: result.unreadable))
        }
    }

    // The id check drops late messages from a scan that was replaced or cancelled.
    private func report(_ progress: ScanProgress, id: Int) {
        if id == scanID, isScanning { state = .scanning(progress) }
    }

    private func finish(_ outcome: State, id: Int) {
        if id == scanID { state = outcome }
    }
}
