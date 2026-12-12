import Foundation
import Combine

struct GameEntry: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var rootPath: String
    var launchArgument: String
    var windowsExecutablePath: String?
    var detectedLayout: String
    var importedAt: Date
    var lastPlayedAt: Date?

    var rootURL: URL {
        URL(fileURLWithPath: rootPath, isDirectory: true)
    }

    static func inspect(folder url: URL) throws -> GameEntry {
        let root = url.standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw GameLibraryError.notDirectory
        }

        let fm = FileManager.default
        let dataArchive = root.appendingPathComponent("data.xp3")
        let dataStartup = root.appendingPathComponent("data/startup.tjs")
        let rootStartup = root.appendingPathComponent("startup.tjs")

        let launchArgument: String
        let layout: String

        if fm.fileExists(atPath: dataStartup.path) {
            launchArgument = root.appendingPathComponent("data", isDirectory: true).path
            layout = "data/startup.tjs"
        } else if fm.fileExists(atPath: rootStartup.path) {
            launchArgument = root.path
            layout = "startup.tjs"
        } else if fm.fileExists(atPath: dataArchive.path) {
            // Kirikiri's archive-root notation. The runtime's own auto-discovery
            // uses the same data.xp3> form when the archive sits beside its binary.
            launchArgument = dataArchive.path + ">"
            layout = "data.xp3"
        } else {
            throw GameLibraryError.noRecognizedEntry
        }

        return GameEntry(
            id: UUID(),
            title: root.lastPathComponent,
            rootPath: root.path,
            launchArgument: launchArgument,
            windowsExecutablePath: nil,
            detectedLayout: layout,
            importedAt: Date(),
            lastPlayedAt: nil
        )
    }
}

enum GameLibraryError: LocalizedError {
    case notDirectory
    case noRecognizedEntry

    var errorDescription: String? {
        switch self {
        case .notDirectory:
            return "请选择游戏文件夹。"
        case .noRecognizedEntry:
            return "没有找到已识别的入口。当前支持 data.xp3、data/startup.tjs 或 startup.tjs。"
        }
    }
}

@MainActor
final class GameLibraryStore: ObservableObject {
    @Published private(set) var games: [GameEntry] = []
    @Published var runtimePath: String? {
        didSet { persist() }
    }
    @Published var wineExecutablePath: String? {
        didSet { persist() }
    }
    @Published var winePrefixPath: String? {
        didSet { persist() }
    }

    private let fileManager = FileManager.default
    private let dataFileURL: URL

    init() {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appDirectory = base.appendingPathComponent("GalLib", isDirectory: true)
        try? fileManager.createDirectory(at: appDirectory, withIntermediateDirectories: true)
        dataFileURL = appDirectory.appendingPathComponent("library.json")
        load()

        // Prefer a bundled runtime in release builds when the user has not
        // configured an external one. Explicit user selection always wins.
        if runtimePath == nil,
           let bundledRuntime = Bundle.main.resourceURL?
                .appendingPathComponent("Runtimes/krkrz.app", isDirectory: true),
           fileManager.fileExists(atPath: bundledRuntime.path) {
            runtimePath = bundledRuntime.path
        }
    }

    func importGame(from folder: URL) throws {
        let entry = try GameEntry.inspect(folder: folder)
        guard !games.contains(where: { $0.rootPath == entry.rootPath }) else {
            throw GameLibraryImportError.alreadyImported
        }
        games.append(entry)
        games.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        persist()
    }

    func remove(_ game: GameEntry) {
        games.removeAll { $0.id == game.id }
        persist()
    }

    func setWindowsExecutable(_ path: String?, for game: GameEntry) {
        guard let index = games.firstIndex(where: { $0.id == game.id }) else { return }
        games[index].windowsExecutablePath = path
        persist()
    }

    func markPlayed(_ game: GameEntry) {
        guard let index = games.firstIndex(where: { $0.id == game.id }) else { return }
        games[index].lastPlayedAt = Date()
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: dataFileURL),
              let saved = try? JSONDecoder.iso8601.decode(LibrarySnapshot.self, from: data) else {
            return
        }
        games = saved.games
        runtimePath = saved.runtimePath
        wineExecutablePath = saved.wineExecutablePath
        winePrefixPath = saved.winePrefixPath
    }

    private func persist() {
        let snapshot = LibrarySnapshot(
            games: games,
            runtimePath: runtimePath,
            wineExecutablePath: wineExecutablePath,
            winePrefixPath: winePrefixPath
        )
        guard let data = try? JSONEncoder.pretty.encode(snapshot) else { return }
        try? data.write(to: dataFileURL, options: .atomic)
    }
}

private struct LibrarySnapshot: Codable {
    var games: [GameEntry]
    var runtimePath: String?
    var wineExecutablePath: String?
    var winePrefixPath: String?
}

private enum GameLibraryImportError: LocalizedError {
    case alreadyImported

    var errorDescription: String? {
        "这个游戏已经在库中了。"
    }
}

private extension JSONDecoder {
    static var iso8601: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

private extension JSONEncoder {
    static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}
