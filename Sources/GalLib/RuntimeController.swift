import AppKit
import Combine
import Foundation

enum RuntimeLaunchError: LocalizedError {
    case runtimeNotConfigured
    case runtimeNotExecutable(URL)
    case alreadyRunning
    case launchFailed(String)

    var errorDescription: String? {
        switch self {
        case .runtimeNotConfigured:
            return "请先在“运行时”页面选择 KiriKiri 运行时。"
        case .runtimeNotExecutable(let url):
            return "找不到可执行的 KiriKiri 程序：\(url.path)"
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
        let logURL = try Self.makeLogFile(for: game)

        guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
            throw RuntimeLaunchError.runtimeNotExecutable(executableURL)
        }

        let logHandle: FileHandle
        do {
            logHandle = try FileHandle(forWritingTo: logURL)
            try logHandle.seekToEnd()
        } catch {
            throw RuntimeLaunchError.launchFailed("无法创建日志文件：\(error.localizedDescription)")
        }

        let task = Process()
        task.executableURL = executableURL
        task.arguments = [game.launchArgument]
        task.currentDirectoryURL = executableURL.deletingLastPathComponent()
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
        statusMessage = "正在运行"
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
