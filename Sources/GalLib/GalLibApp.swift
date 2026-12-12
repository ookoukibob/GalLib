import AppKit
import SwiftUI
import UniformTypeIdentifiers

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
    @StateObject private var library = GameLibraryStore()
    @StateObject private var runtime = RuntimeController()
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
            case .library:
                LibraryView(library: library, runtime: runtime)
            case .runtime:
                RuntimeSettingsView(library: library, runtime: runtime)
            case .settings:
                SettingsView()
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

private struct LibraryView: View {
    @ObservedObject var library: GameLibraryStore
    @ObservedObject var runtime: RuntimeController
    @State private var selectedGameID: UUID?
    @State private var alertMessage: String?

    private var selectedGame: GameEntry? {
        library.games.first { $0.id == selectedGameID }
    }

    var body: some View {
        HStack(spacing: 0) {
            List(selection: $selectedGameID) {
                ForEach(library.games) { game in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(game.title)
                            .font(.headline)
                            .lineLimit(1)
                        Text(game.detectedLayout)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    .tag(game.id)
                    .contextMenu {
                        Button("从游戏库移除", role: .destructive) {
                            library.remove(game)
                            if selectedGameID == game.id { selectedGameID = nil }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .frame(minWidth: 250, idealWidth: 280)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        importGame()
                    } label: {
                        Label("导入游戏", systemImage: "plus")
                    }
                }
            }

            Divider()

            Group {
                if let game = selectedGame {
                    gameDetail(game)
                } else if library.games.isEmpty {
                    ContentUnavailableView(
                        "游戏库为空",
                        systemImage: "gamecontroller",
                        description: Text("导入包含 data.xp3 或 startup.tjs 的本地游戏目录。")
                    )
                } else {
                    ContentUnavailableView(
                        "选择一个游戏",
                        systemImage: "rectangle.stack",
                        description: Text("从左侧列表选择游戏以查看信息或启动。")
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("游戏库")
        .alert("GalLib", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("确定", role: .cancel) { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }

    @ViewBuilder
    private func gameDetail(_ game: GameEntry) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(game.title)
                    .font(.largeTitle.weight(.semibold))
                Text(game.rootPath)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 10) {
                GridRow {
                    Text("识别入口")
                        .foregroundStyle(.secondary)
                    Text(game.detectedLayout)
                }
                GridRow {
                    Text("Windows 程序")
                        .foregroundStyle(.secondary)
                    Text(game.windowsExecutablePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "未选择")
                }
                GridRow {
                    Text("导入时间")
                        .foregroundStyle(.secondary)
                    Text(game.importedAt.formatted(date: .abbreviated, time: .shortened))
                }
                GridRow {
                    Text("上次游玩")
                        .foregroundStyle(.secondary)
                    Text(game.lastPlayedAt?.formatted(date: .abbreviated, time: .shortened) ?? "从未启动")
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Button {
                        chooseWindowsExecutable(for: game)
                    } label: {
                        Label("选择 Windows EXE…", systemImage: "doc.badge.plus")
                    }
                    .disabled(runtime.isRunning)

                    Button {
                        do {
                            try runtime.launchWindows(
                                game: game,
                                wineExecutablePath: library.wineExecutablePath,
                                winePrefixPath: library.winePrefixPath
                            )
                            library.markPlayed(game)
                        } catch {
                            alertMessage = error.localizedDescription
                        }
                    } label: {
                        Label("通过 Wine 启动", systemImage: "play.rectangle")
                    }
                    .disabled(runtime.isRunning || game.windowsExecutablePath == nil || library.wineExecutablePath == nil)
                }

                HStack(spacing: 12) {
                    Button {
                        do {
                            try runtime.launch(game: game, runtimePath: library.runtimePath)
                            library.markPlayed(game)
                        } catch {
                            alertMessage = error.localizedDescription
                        }
                    } label: {
                        Label("启动游戏", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(runtime.isRunning)

                    Button(role: .destructive) {
                        library.remove(game)
                        selectedGameID = nil
                    } label: {
                        Label("移除", systemImage: "trash")
                    }
                }
            }

            if runtime.isRunning {
                Label("正在运行：\(runtime.runningGameTitle ?? "游戏")", systemImage: "gamecontroller.fill")
                    .foregroundStyle(.green)
            }

            Spacer()
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func chooseWindowsExecutable(for game: GameEntry) {
        let panel = NSOpenPanel()
        panel.title = "选择 Windows 游戏程序"
        panel.message = "选择 Windows .exe 文件（建议位于该游戏目录中）。"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = game.rootURL
        panel.allowedContentTypes = [UTType(filenameExtension: "exe") ?? .data]

        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard url.pathExtension.lowercased() == "exe" else {
            alertMessage = "请选择 .exe 文件。"
            return
        }
        library.setWindowsExecutable(url.path, for: game)
    }

    private func importGame() {
        let panel = NSOpenPanel()
        panel.title = "选择 Galgame 文件夹"
        panel.message = "选择包含 data.xp3、data/startup.tjs 或 startup.tjs 的游戏目录。"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try library.importGame(from: url)
        } catch {
            alertMessage = error.localizedDescription
        }
    }
}

private struct RuntimeSettingsView: View {
    @ObservedObject var library: GameLibraryStore
    @ObservedObject var runtime: RuntimeController
    @State private var alertMessage: String?

    var body: some View {
        Form {
            Section("KiriKiri 运行时") {
                LabeledContent("当前运行时") {
                    Text(library.runtimePath ?? "尚未配置")
                        .foregroundStyle(library.runtimePath == nil ? .secondary : .primary)
                        .textSelection(.enabled)
                }

                HStack {
                    Button("选择运行时…") {
                        chooseRuntime()
                    }
                    if library.runtimePath != nil {
                        Button("清除") {
                            library.runtimePath = nil
                        }
                    }
                }

                Text("选择 Wamsoft KiriKiri Z 构建的 krkrz.app，或其中 Contents/MacOS/krkrz 可执行文件。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Windows 运行时（Wine / CrossOver）") {
                LabeledContent("Wine 可执行文件", value: library.wineExecutablePath ?? "尚未配置")
                HStack {
                    Button("选择 Wine 程序…") {
                        chooseWineExecutable()
                    }
                    if library.wineExecutablePath != nil {
                        Button("清除") {
                            library.wineExecutablePath = nil
                        }
                    }
                }

                LabeledContent("Wine Prefix / Bottle", value: library.winePrefixPath ?? "使用默认 Prefix")
                HStack {
                    Button("选择 Prefix…") {
                        chooseWinePrefix()
                    }
                    if library.winePrefixPath != nil {
                        Button("清除") {
                            library.winePrefixPath = nil
                        }
                    }
                }

                Text("选择 Wine 或 CrossOver 内的 wine 命令。Prefix 可留空使用默认环境；使用 CrossOver 时，可选择对应 Bottle 目录。GalLib 不内置 Wine，也不保证所有 Windows 插件或游戏均可运行。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("进程状态") {
                LabeledContent("状态", value: runtime.statusMessage)
                if let game = runtime.runningGameTitle {
                    LabeledContent("当前游戏", value: game)
                }
                HStack {
                    Button("终止进程") {
                        runtime.stop()
                    }
                    .disabled(!runtime.isRunning)

                    Button("打开最近日志") {
                        runtime.openLastLog()
                    }
                    .disabled(runtime.lastLogPath == nil)
                }
            }

            Section("运行时策略") {
                LabeledContent("原生后端", value: "Wamsoft KiriKiri Z / SDL3")
                LabeledContent("Windows 后端", value: library.wineExecutablePath == nil ? "未配置" : "Wine / CrossOver")
                Text("按游戏选择执行路径：原生后端运行 macOS KiriKiri Z；Windows 后端通过用户安装的 Wine 兼容层启动原版 .exe。GalLib 不重写 TJS、KAG 或 XP3。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
        .navigationTitle("运行时")
        .alert("GalLib", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("确定", role: .cancel) { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private func chooseWineExecutable() {
        let panel = NSOpenPanel()
        panel.title = "选择 Wine 可执行文件"
        panel.message = "选择 Wine / CrossOver 安装目录中的 wine 命令。"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        library.wineExecutablePath = url.path
    }

    private func chooseWinePrefix() {
        let panel = NSOpenPanel()
        panel.title = "选择 Wine Prefix / CrossOver Bottle"
        panel.message = "选择已有 Prefix 或 Bottle 文件夹；不会自动创建或修改它。"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        library.winePrefixPath = url.path
    }

    private func chooseRuntime() {
        let panel = NSOpenPanel()
        panel.title = "选择 KiriKiri 运行时"
        panel.message = "选择 krkrz.app，或直接选择 krkrz 可执行文件。"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false

        guard panel.runModal() == .OK, let url = panel.url else { return }
        library.runtimePath = url.path
    }
}

private struct SettingsView: View {
    var body: some View {
        Form {
            LabeledContent("应用版本", value: "0.1.0-dev")
            LabeledContent("最低系统版本", value: "macOS 14+")
            LabeledContent("客户端语言", value: "Swift / SwiftUI")
            LabeledContent("引擎策略", value: "Upstream-first")
        }
        .formStyle(.grouped)
        .padding()
        .navigationTitle("设置")
    }
}
