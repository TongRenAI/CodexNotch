import Foundation
import Darwin

/// Ask the existing signed-in Codex client. No access to auth.json, cookies, prompts, or browser state.
final class QuotaClient {
    private let lock = NSLock()
    private var stopping = false
    private var child: Process?

    static let clients = [
        "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
        "/Applications/Codex.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
        "/Applications/Codex.app/Contents/Resources/codex",
        "/opt/homebrew/bin/codex", "/usr/local/bin/codex"
    ]
    static let request = """
    {"id":1,"method":"initialize","params":{"clientInfo":{"name":"local_codex_notch","title":"Codex Notch","version":"1.0.0"}}}
    {"method":"initialized"}
    {"id":2,"method":"account/rateLimits/read"}

    """
    func cancel() {
        lock.lock()
        stopping = true
        let current = child
        lock.unlock()
        if let current, current.isRunning { current.terminate() }
    }
    private var cancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopping
    }
    func fetch() -> Result<QuotaSnapshot, QuotaError> {
        guard let path = Self.clients.first(where: { FileManager.default.isExecutableFile(atPath: $0) })
        else { return .failure(.noClient) }
        do { return .success(try query(URL(fileURLWithPath: path))) }
        catch let error as QuotaError { return .failure(error) }
        catch { return .failure(.unavailable) }
    }
    private func query(_ executable: URL) throws -> QuotaSnapshot {
        let input = Pipe(), output = Pipe(), server = Process()
        server.executableURL = executable
        server.arguments = ["app-server", "--listen", "stdio://"]
        server.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        server.standardInput = input
        server.standardOutput = output
        server.standardError = FileHandle.nullDevice
        guard !cancelled else { throw QuotaError.unavailable }
        try server.run()
        lock.lock()
        child = server
        lock.unlock()
        defer {
            try? input.fileHandleForWriting.close()
            // Only stop our own short-lived stdio client. Never signal the desktop app or its daemon.
            if server.isRunning { server.terminate() }
            try? output.fileHandleForReading.close()
            lock.lock()
            child = nil
            lock.unlock()
        }
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try input.fileHandleForWriting.write(contentsOf: Data(Self.request.utf8))
        let deadline = ProcessInfo.processInfo.systemUptime + 18
        let fd = output.fileHandleForReading.fileDescriptor
        var partial = Data()
        var bytes = [UInt8](repeating: 0, count: 16384)
        while !cancelled && ProcessInfo.processInfo.systemUptime < deadline {
            var poller = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let success = poll(&poller, 1, 200)
            if success == 0 || (success < 0 && errno == EINTR) { continue }
            guard success > 0 else { throw QuotaError.unavailable }
            let size = Darwin.read(fd, &bytes, bytes.count)
            guard size > 0 else { throw QuotaError.unavailable }
            partial.append(contentsOf: bytes.prefix(size))
            while let boundary = partial.firstIndex(of: 10) {
                let line = Data(partial[..<boundary])
                partial.removeSubrange(...boundary)
                guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                      let id = object["id"] as? Int else { continue }
                if id == 1 && object["error"] != nil { throw QuotaError.unavailable }
                guard id == 2 else { continue }
                if let detail = object["error"] as? [String: Any],
                   let message = detail["message"] as? String,
                   ["not logged", "not authenticated", "sign in", "unauthorized"].contains(where: { message.lowercased().contains($0) }) {
                    throw QuotaError.notSignedIn
                }
                return try QuotaSnapshot.decode(object, now: Date())
            }
            guard partial.count < 2_097_152 else { throw QuotaError.unavailable }
        }
        throw QuotaError.timeout
    }
}
