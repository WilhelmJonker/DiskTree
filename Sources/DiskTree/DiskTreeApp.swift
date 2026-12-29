import SwiftUI

/// `DiskTree [-folder <path>]` opens the app and scans that folder; the default is the whole disk (`/`).
/// `DiskTree --print <folder>` prints sizes in the terminal instead.
@main
enum Main {
    @MainActor static func main() {
        let arguments = CommandLine.arguments
        if arguments.count == 3, arguments[1] == "--print" {
            printSizes(of: arguments[2])
        } else {
            DiskTreeApp.main()
        }
    }

    private static func printSizes(of path: String) {
        do {
            let result = try Scanner.scan(path: path)
            print("\(result.root.size)\t\(result.root.path)")
            for child in result.root.children ?? [] { print("\(child.size)\t  \(child.name)") }
            print("\(result.root.fileCount) files, \(result.unreadable) unreadable")
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}

struct DiskTreeApp: App {
    @State private var model = ScanModel()

    var body: some Scene {
        Window("DiskTree", id: "main") {
            MainView(model: model)
                .onAppear {
                    guard model.folder == nil else { return }
                    // Launch arguments of the form "-key value" land in UserDefaults.
                    let path = UserDefaults.standard.string(forKey: "folder") ?? "/"
                    model.scan(URL(filePath: path))
                }
        }
        .defaultSize(width: 820, height: 600)
    }
}
