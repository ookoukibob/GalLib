import SwiftUI

@main
struct GalLibApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 900, minHeight: 600)
        }
        .windowStyle(.automatic)
    }
}

private struct ContentView: View {
    @State private var selection: SidebarItem? = .library

    var body: some View {
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $selection) { item in
                Label(item.title, systemImage: item.symbol)
                    .tag(item)
            }
            .listStyle(.sidebar)
            .navigationTitle("GalLib")
        } detail: {
            switch selection ?? .library {
            case .library: LibraryPlaceholder()
            case .runtime: RuntimePlaceholder()
            case .settings: SettingsPlaceholder()
            }
        }
    }
}

private enum SidebarItem: String, CaseIterable, Identifiable {
    case library, runtime, settings
    var id: Self { self }

    var title: String {
        switch self {
        case .library: "游戏库"
        case .runtime: "运行时"
        case .settings: "设置"
        }
    }

    var symbol: String {
        switch self {
        case .library: "books.vertical"
        case .runtime: "cpu"
        case .settings: "gearshape"
        }
    }
}

private struct LibraryPlaceholder: View {
    var body: some View {
        ContentUnavailableView(
            "还没有游戏",
            systemImage: "gamecontroller",
            description: Text("导入本地 Galgame 文件夹后，它们会显示在这里。")
        )
        .navigationTitle("游戏库")
    }
}

private struct RuntimePlaceholder: View {
    var body: some View {
        ContentUnavailableView(
            "尚未配置运行时",
            systemImage: "shippingbox",
            description: Text("这里将管理上游 KiriKiri 运行时及其版本。")
        )
        .navigationTitle("运行时")
    }
}

private struct SettingsPlaceholder: View {
    var body: some View {
        Form {
            LabeledContent("应用版本", value: "0.1.0-dev")
            LabeledContent("目标平台", value: "macOS 14+")
            LabeledContent("运行时策略", value: "Upstream-first")
        }
        .padding()
        .navigationTitle("设置")
    }
}
