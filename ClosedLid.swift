import Foundation

func systemSleepIsDisabled() throws -> Bool {
    let result = try runCommand("/usr/bin/pmset", ["-g"])
    guard result.status == 0, result.output.contains("Currently in use:") else {
        throw AwakeError.message("Could not read the macOS sleep setting.")
    }
    for line in result.output.split(separator: "\n") {
        let fields = line.split(whereSeparator: \.isWhitespace)
        guard fields.first == "SleepDisabled" else { continue }
        switch fields.dropFirst().first {
        case "0": return false
        case "1": return true
        default: throw AwakeError.message("macOS returned an unknown sleep setting.")
        }
    }
    return false
}

private func runCommand(_ executable: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    var environment = ProcessInfo.processInfo.environment
    environment["LC_ALL"] = "C"
    process.environment = environment
    let output = Pipe()
    process.standardOutput = output
    process.standardError = output
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

struct ClosedLidSession {
    private static let marker = URL.applicationSupportDirectory
        .appending(path: "com.mihajlo.keepmacawake/closed-lid-session")
    private var lease: FileHandle?
    private var restoreProcess: Process?
    var isActive: Bool { restoreProcess != nil }

    static func hasPermission() -> Bool {
        guard let result = try? runCommand("/usr/bin/sudo", ["-n", "-k", "-ll"]),
              result.status == 0 else { return false }
        return result.output.components(separatedBy: "Sudoers entry:").contains { entry in
            let lines = entry.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            return lines.first == "/private/etc/sudoers.d/keep-mac-awake"
                && lines.contains("RunAsUsers: root")
                && lines.contains("Options: !authenticate")
                && lines.contains("/usr/bin/pmset -a disablesleep 0")
                && lines.contains("/usr/bin/pmset -a disablesleep 1")
        }
    }

    mutating func start() throws {
        guard !isActive else { return }
        guard let executable = Bundle.main.executableURL else {
            throw AwakeError.message("Could not find Keep Mac Awake.")
        }
        let input = Pipe()
        let output = Pipe()
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--closed-lid-session"]
        process.standardInput = input
        process.standardOutput = output
        try process.run()

        let response = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard response == "on" else {
            try? input.fileHandleForWriting.close()
            process.waitUntilExit()
            throw AwakeError.message(response.isEmpty ? "Could not start closed-lid mode." : response)
        }
        lease = input.fileHandleForWriting
        restoreProcess = process
    }

    mutating func stop() throws {
        guard let process = restoreProcess else { return }
        try? lease?.close()
        lease = nil
        process.waitUntilExit()
        if process.terminationStatus != 0 || FileManager.default.fileExists(atPath: Self.marker.path) {
            try Self.recover()
        }
        restoreProcess = nil
    }

    static func serve() -> Int32 {
        signal(SIGPIPE, SIG_IGN)
        var ownsSession = false
        var reportedStart = false
        do {
            guard try !systemSleepIsDisabled() else {
                throw AwakeError.message("Another app has already disabled system sleep. Restore sleep there first.")
            }
            try FileManager.default.createDirectory(at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: marker, options: .withoutOverwriting)
            ownsSession = true
            try setSystemSleepDisabled(true)
            // pipe closes even if the app is force quit
            try FileHandle.standardOutput.write(contentsOf: Data("on\n".utf8))
            reportedStart = true
            _ = try FileHandle.standardInput.readToEnd()
            try recover()
            return 0
        } catch {
            if ownsSession { try? recover() }
            let destination = reportedStart ? FileHandle.standardError : FileHandle.standardOutput
            try? destination.write(contentsOf: Data((error.localizedDescription + "\n").utf8))
            return 1
        }
    }

    static func recover() throws {
        guard FileManager.default.fileExists(atPath: marker.path) else { return }
        if try systemSleepIsDisabled() {
            try setSystemSleepDisabled(false)
        }
        do {
            try FileManager.default.removeItem(at: marker)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        }
    }

    private static func setSystemSleepDisabled(_ disabled: Bool) throws {
        let result = try runCommand("/usr/bin/sudo", ["-n", "-k", "/usr/bin/pmset", "-a", "disablesleep", disabled ? "1" : "0"])
        guard result.status == 0, try systemSleepIsDisabled() == disabled else {
            throw AwakeError.message("macOS could not \(disabled ? "start closed-lid mode" : "restore normal sleep").")
        }
    }
}
