import Foundation
import Combine

/// Keeps GlassMac up to date by itself: checks for a newer version, then downloads,
/// rebuilds and restarts in the background (using update.sh in the source folder).
final class Updater: ObservableObject {
    static let shared = Updater()

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(Int)
        case installing
        case notSetUp
        case failed(String)
    }

    @Published var state: State = .idle
    @Published var lastChecked: Date?

    /// Called when an update is about to install (to show a "restarting" message).
    var onInstallStarting: (() -> Void)?

    private var timer: Timer?

    /// The folder GlassMac was built from (written into the app by build.sh).
    var sourceFolder: String? {
        guard let path = Bundle.main.path(forResource: "source-path", ofType: "txt"),
              let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        let folder = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return FileManager.default.fileExists(atPath: folder + "/update.sh") ? folder : nil
    }

    /// Check shortly after launch and then every 6 hours.
    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.check(autoInstall: true) }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            self?.check(autoInstall: true)
        }
    }

    func check(autoInstall: Bool = false) {
        guard state != .checking, state != .installing else { return }
        guard let folder = sourceFolder else { state = .notSetUp; return }
        state = .checking
        DispatchQueue.global(qos: .utility).async {
            let out = Updater.runScript(folder: folder, mode: "--check")
            DispatchQueue.main.async {
                self.lastChecked = Date()
                let line = out.split(separator: "\n").last.map(String.init) ?? ""
                if line.hasPrefix("UP_TO_DATE") {
                    self.state = .upToDate
                } else if line.hasPrefix("UPDATE_AVAILABLE") {
                    let n = Int(line.split(separator: " ").last ?? "1") ?? 1
                    self.state = .available(n)
                    if autoInstall && Prefs.shared.autoUpdate { self.install() }
                } else if line.hasPrefix("NO_SOURCE") {
                    self.state = .notSetUp
                } else {
                    self.state = .failed("Couldn't reach the update source yet (offline, or the GitHub repo isn't public yet).")
                }
            }
        }
    }

    /// Downloads, rebuilds and restarts. Runs detached so it survives GlassMac quitting.
    func install() {
        guard let folder = sourceFolder else { state = .notSetUp; return }
        state = .installing
        onInstallStarting?()
        let logDir = NSHomeDirectory() + "/Library/Logs"
        let log = logDir + "/GlassMac-update.log"
        try? FileManager.default.createDirectory(atPath: logDir, withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", "nohup /bin/bash \"$0\" --install > \"$1\" 2>&1 &", folder + "/update.sh", log]
        do {
            try p.run()
        } catch {
            state = .failed("Couldn't start the updater.")
        }
        // If the build fails, GlassMac keeps running; tell the user after a while.
        DispatchQueue.main.asyncAfter(deadline: .now() + 300) { [weak self] in
            if self?.state == .installing {
                self?.state = .failed("The update didn't finish. Details are in ~/Library/Logs/GlassMac-update.log")
            }
        }
    }

    private static func runScript(folder: String, mode: String) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [folder + "/update.sh", mode]
        p.currentDirectoryURL = URL(fileURLWithPath: folder)
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    var isAvailable: Bool {
        if case .available = state { return true }
        return false
    }

    var statusText: String {
        switch state {
        case .idle: return "Not checked yet"
        case .checking: return "Checking for updates…"
        case .upToDate: return "You're on the newest version ✨"
        case .available(let n): return (n == 1 ? "1 update" : "\(n) updates") + " ready. Click \"Install update now\"."
        case .installing: return "Updating… GlassMac will restart by itself"
        case .notSetUp: return "Updates aren't connected yet (no update source set)"
        case .failed(let why): return why
        }
    }
}
