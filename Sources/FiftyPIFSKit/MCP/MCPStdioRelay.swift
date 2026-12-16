#if os(macOS)
import Darwin
import Foundation

/// The process an AI assistant launches: relays its stdin/stdout to the app's MCP socket,
/// launching the app (in the background) if it isn't running. All tool logic lives in the app.
/// stdout carries only MCP messages; diagnostics go to stderr.
public struct MCPStdioRelay: Sendable {
    public var name: String
    public var socketPath: String
    /// The app to `open -g` when nothing is listening (by bundle id, or a path to the .app).
    public var launch: Launch?
    public var connectTimeout: TimeInterval

    public enum Launch: Sendable {
        case bundleID(String)
        case app(URL)
    }

    public init(name: String, socketPath: String, launch: Launch?, connectTimeout: TimeInterval = 15) {
        self.name = name
        self.socketPath = socketPath
        self.launch = launch
        self.connectTimeout = connectTimeout
    }

    /// Runs until stdin closes or the app goes away. Returns the exit code.
    public func run() -> Int32 {
        guard let fd = connect() else {
            log("couldn't reach the app at \(socketPath)")
            return 1
        }
        let app = LineChannel(socket: fd)
        let stdio = LineChannel(readFD: STDIN_FILENO, writeFD: STDOUT_FILENO)

        let done = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            while let line = app.readLine() { stdio.write(line) }
            log("the app closed the connection")
            done.signal()
        }
        Thread.detachNewThread {
            while let line = stdio.readLine() {
                if !app.write(line) { break }
            }
            done.signal()
        }
        done.wait()
        app.close()
        return 0
    }

    private func connect() -> Int32? {
        if let fd = UnixSocket.connect(path: socketPath) { return fd }
        if let launch { open(launch) }
        let deadline = Date().addingTimeInterval(connectTimeout)
        while Date() < deadline {
            usleep(200_000)
            if let fd = UnixSocket.connect(path: socketPath) { return fd }
        }
        return nil
    }

    private func open(_ launch: Launch) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        switch launch {
        case .bundleID(let id): p.arguments = ["-g", "-b", id]
        case .app(let url): p.arguments = ["-g", url.path]
        }
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }

    private func log(_ s: String) {
        FileHandle.standardError.write(Data("\(name): \(s)\n".utf8))
    }
}

/// Serves an MCP backend directly on stdin/stdout, in this process (no app needed).
public enum MCPStdioServer {
    public static func run(backend: MCPServerBackend) -> Int32 {
        let stdio = LineChannel(readFD: STDIN_FILENO, writeFD: STDOUT_FILENO)
        let session = MCPServerSession(backend: backend)
        let group = DispatchGroup()
        while let line = stdio.readLine() {
            group.enter()
            Task {
                for reply in await session.handle(line) { stdio.write(reply) }
                group.leave()
            }
        }
        group.wait()
        return 0
    }
}
#endif
