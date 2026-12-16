#if os(macOS)
import Darwin
import Foundation

/// Serves MCP on a Unix socket inside the app: one `MCPServerSession` per connection.
/// The stdio relay (`MCPStdioRelay`) is what AI assistants actually launch; it connects here.
public final class MCPSocketServer: @unchecked Sendable {
    public let path: String
    private let makeBackend: @Sendable () -> MCPServerBackend
    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var connections: [Int32: LineChannel] = [:]

    public init(path: String, backend: @escaping @Sendable () -> MCPServerBackend) {
        self.path = path
        self.makeBackend = backend
    }

    public func start() throws {
        let fd = try UnixSocket.listen(path: path)
        lock.withLock { listenFD = fd }
        Thread.detachNewThread { [weak self] in self?.acceptLoop(fd) }
    }

    public func stop() {
        lock.withLock {
            if listenFD >= 0 { Darwin.close(listenFD) }
            listenFD = -1
            for (_, channel) in connections { channel.close() }
            connections.removeAll()
        }
        unlink(path)
    }

    private func acceptLoop(_ fd: Int32) {
        while true {
            let client = accept(fd, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                return // closed by stop()
            }
            UnixSocket.noSigPipe(client)
            let channel = LineChannel(socket: client)
            lock.withLock { connections[client] = channel }
            Thread.detachNewThread { [weak self] in self?.serve(channel) }
        }
    }

    private func serve(_ channel: LineChannel) {
        let session = MCPServerSession(backend: makeBackend())
        while let line = channel.readLine() {
            // Requests run concurrently (a slow tool doesn't hold up a ping); replies carry their id.
            Task {
                for reply in await session.handle(line) { channel.write(reply) }
            }
        }
        lock.withLock { _ = connections.removeValue(forKey: channel.readFD) }
        channel.close()
    }
}
#endif
