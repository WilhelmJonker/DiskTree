import AppKit
import SwiftUI

struct MainView: View {
    enum Page { case usage, credits }

    let model: ScanModel
    @State var page = Page.usage

    var body: some View {
        TabView(selection: $page) {
            ContentView(model: model)
                .tabItem { Text("Disk Usage") }
                .tag(Page.usage)
            CreditsView()
                .tabItem { Text("Credits") }
                .tag(Page.credits)
        }
        .frame(minWidth: 600, minHeight: 460)
    }
}

struct CreditsView: View {
    private let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
                .accessibilityHidden(true)
            Text("DiskTree").font(.largeTitle.bold())
            if let version {
                Text("Version \(version)").foregroundStyle(.secondary)
            }
            Text("Created by Wilhelm Jonker").font(.title3)
            Link("www.wilhelmjonker.com", destination: URL(string: "https://www.wilhelmjonker.com")!)
            Text("© 2026 Wilhelm Jonker. Open source under the MIT License.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 8)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
