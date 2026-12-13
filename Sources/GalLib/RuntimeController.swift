import AppKit
import Combine
import Foundation

enum RuntimeLaunchError: LocalizedError {
    case runtimeNotConfigured
    case runtimeNotExecutable(URL)
    case wineNotConfigured
    case wineExecutableNotExecutable(URL)
    case windowsExecutableNotConfigured
    case windowsExecutableNotFound(URL)
    case winePrefixNotFound(URL)
    case winePrefixInvalid(URL)
    case alreadyRunning
    case launchFailed(String)

    var errorDescription: String? {
        switch self {
        case .runtimeNotConfigured:
            return "请先在“运行时”页面选择 KiriKiri 运行时。"
        case .runtimeNotExecutable(let url):
            return "找不到可执行的 KiriKiri 程序：\(url.path)"
        case .wineNotConfigured:
            return "请先在“运行时”页面选择 Wine 或 CrossOver 的 wine 可执行文件。"
        case .wineExecutableNotExecutable(let url):
            return "找不到可执行的 Wine 程序：\(url.path)"
        case .windowsExecutableNotConfigured:
            return "请先为这个游戏选择 Windows .exe 程序。"
        case .windowsExecutableNotFound(let url):
            return "找不到有效的 Windows 游戏程序：\(url.path)"
        case .winePrefixNotFound(let url):
            return "找不到 Wine Prefix / CrossOver Bottle：\(url.path)"
        case .winePrefixInvalid(let url):
            return "所选目录不是已初始化的 Wine Prefix / CrossOver Bottle（缺少 drive_c、system.reg 或 user.reg）：\(url.path)"
        case .alreadyRunning:
            return "当前已有游戏正在运行。"
        case .launchFailed(let message):
            return "启动运行时失败：\(message)"
        }
    }
}

@MainActor
final class RuntimeController: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var runningGameTitle: String?
    @Published private(set) var statusMessage = "未运行"
    @Published private(set) var lastLogPath: String?

    private var process: Process?

    func launch(game: GameEntry, runtimePath: String?) throws {
        guard !isRunning else { throw RuntimeLaunchError.alreadyRunning }
        guard let runtimePath, !runtimePath.isEmpty else {
            throw RuntimeLaunchError.runtimeNotConfigured
        }

        let selectedURL = URL(fileURLWithPath: runtimePath)
        let executableURL = try Self.resolveExecutable(from: selectedURL)
        let task = Process()
        task.executableURL = executableURL
        task.arguments = [game.launchArgument]
        task.currentDirectoryURL = executableURL.deletingLastPathComponent()
        try start(task, game: game, status: "正在运行")
    }

    /// Launches the game's original Windows build through a user-installed Wine-compatible runtime.
    /// The selected prefix is passed as WINEPREFIX; no Wine distribution or game files are bundled.
    func launchWindows(game: GameEntry, wineExecutablePath: String?, winePrefixPath: String?) throws {
        guard !isRunning else { throw RuntimeLaunchError.alreadyRunning }
        guard let wineExecutablePath, !wineExecutablePath.isEmpty else {
            throw RuntimeLaunchError.wineNotConfigured
        }
        guard let windowsExecutablePath = game.windowsExecutablePath,
              !windowsExecutablePath.isEmpty else {
            throw RuntimeLaunchError.windowsExecutableNotConfigured
        }

        let wineURL = URL(fileURLWithPath: wineExecutablePath)
        guard FileManager.default.isExecutableFile(atPath: wineURL.path) else {
            throw RuntimeLaunchError.wineExecutableNotExecutable(wineURL)
        }

        let gameExecutableURL = URL(fileURLWithPath: windowsExecutablePath)
        var isDirectory: ObjCBool = false
        let executableExists = FileManager.default.fileExists(
            atPath: gameExecutableURL.path,
            isDirectory: &isDirectory
        )
        guard gameExecutableURL.pathExtension.lowercased() == "exe",
              executableExists,
              !isDirectory.boolValue else {
            throw RuntimeLaunchError.windowsExecutableNotFound(gameExecutableURL)
        }

        var environment = ProcessInfo.processInfo.environment
        if let winePrefixPath, !winePrefixPath.isEmpty {
            let prefixURL = URL(fileURLWithPath: winePrefixPath)
            var prefixIsDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: prefixURL.path, isDirectory: &prefixIsDirectory),
                  prefixIsDirectory.boolValue else {
                throw RuntimeLaunchError.winePrefixNotFound(prefixURL)
            }
            guard Self.isValidWinePrefix(at: prefixURL) else {
                throw RuntimeLaunchError.winePrefixInvalid(prefixURL)
            }
            environment["WINEPREFIX"] = winePrefixPath
        }

        let task = Process()
        task.executableURL = wineURL
        task.arguments = [gameExecutableURL.path]
        task.currentDirectoryURL = game.rootURL
        task.environment = environment
        try start(task, game: game, status: "正在通过 Wine 运行")
    }

    private func start(_ task: Process, game: GameEntry, status: String) throws {
        let logURL = try Self.makeLogFile(for: game)
        let logHandle: FileHandle
        do {
            logHandle = try FileHandle(forWritingTo: logURL)
            try logHandle.seekToEnd()
        } catch {
            throw RuntimeLaunchError.launchFailed("无法创建日志文件：\(error.localizedDescription)")
        }

        task.standardOutput = logHandle
        task.standardError = logHandle
        task.terminationHandler = { [weak self] terminatedProcess in
            try? logHandle.close()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isRunning = false
                self.runningGameTitle = nil
                let reason = terminatedProcess.terminationReason == .uncaughtSignal ? "信号终止" : "正常退出"
                self.statusMessage = "\(reason)（代码 \(terminatedProcess.terminationStatus)）"
                self.process = nil
            }
        }

        do {
            try task.run()
        } catch {
            try? logHandle.close()
            throw RuntimeLaunchError.launchFailed(error.localizedDescription)
        }

        process = task
        isRunning = true
        runningGameTitle = game.title
        statusMessage = status
        lastLogPath = logURL.path
    }

    func stop() {
        guard let process, process.isRunning else { return }
        statusMessage = "正在发送 SIGTERM…"
        process.terminate()
    }

    func openLastLog() {
        guard let lastLogPath else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: lastLogPath))
    }

    private static func resolveExecutable(from selectedURL: URL) throws -> URL {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: selectedURL.path, isDirectory: &isDirectory) else {
            throw RuntimeLaunchError.runtimeNotExecutable(selectedURL)
        }

        if isDirectory.boolValue {
            if selectedURL.pathExtension == "app",
               let bundleExecutable = Bundle(url: selectedURL)?.executableURL,
               fm.isExecutableFile(atPath: bundleExecutable.path) {
                return bundleExecutable
            }

            let conventionalExecutable = selectedURL.appendingPathComponent("Contents/MacOS/krkrz")
            if fm.isExecutableFile(atPath: conventionalExecutable.path) {
                return conventionalExecutable
            }
        } else if fm.isExecutableFile(atPath: selectedURL.path) {
            return selectedURL
        }

        throw RuntimeLaunchError.runtimeNotExecutable(selectedURL)
    }

    /// Checks the stable markers shared by initialized Wine prefixes and CrossOver bottles.
    /// This is a structural sanity check, not a guarantee that the prefix is usable for a game.
    private static func isValidWinePrefix(at url: URL) -> Bool {
        let fileManager = FileManager.default

        var driveCIsDirectory: ObjCBool = false
        let driveC = url.appendingPathComponent("drive_c", isDirectory: true)
        guard fileManager.fileExists(atPath: driveC.path, isDirectory: &driveCIsDirectory),
              driveCIsDirectory.boolValue else {
            return false
        }

        for registryFile in ["system.reg", "user.reg"] {
            var isDirectory: ObjCBool = false
            let marker = url.appendingPathComponent(registryFile)
            guard fileManager.fileExists(atPath: marker.path, isDirectory: &isDirectory),
                  !isDirectory.boolValue else {
                return false
            }
        }

        return true
    }

    private static func makeLogFile(for game: GameEntry) throws -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let directory = support
            .appendingPathComponent("GalLib", isDirectory: true)
            .appendingPathComponent("Logs", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        let timestamp = formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let safeTitle = game.title.replacingOccurrences(of: "/", with: "_")
        let url = directory.appendingPathComponent("\(safeTitle)-\(timestamp).log")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        return url
    }
}
