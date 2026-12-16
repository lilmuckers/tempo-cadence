#if os(macOS)
import Darwin
import Foundation

/// Newline-delimited I/O over a file descriptor (a Unix socket, a pipe, stdin/stdout).
/// Reads on the caller's thread; writes are serialised, so any thread may write.
public final class LineChannel: @unchecked Sendable {
    public let readFD: Int32
    public let writeFD: Int32
    private let writeLock = NSLock()
    private var buffer = Data()

    public init(readFD: Int32, writeFD: Int32) {
        self.readFD = readFD
        self.writeFD = writeFD
    }

    public convenience init(socket fd: Int32) {
        self.init(readFD: fd, writeFD: fd)
    }

    /// Blocks until a whole line arrives. Nil at end of input.
    public func readLine() -> String? {
        while true {
            if let nl = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<nl]
                buffer.removeSubrange(buffer.startIndex...nl)
                return String(decoding: line, as: UTF8.self)
            }
            var chunk = [UInt8](repeating: 0, count: 64 * 1024)
            let n = Darwin.read(readFD, &chunk, chunk.count)
            if n < 0, errno == EINTR { continue }
            guard n > 0 else {
                guard !buffer.isEmpty else { return nil }
                defer { buffer.removeAll() }
                return String(decoding: buffer, as: UTF8.self)
            }
            buffer.append(contentsOf: chunk[0..<n])
        }
    }

    /// Writes `line` and a newline. False if the other end has gone.
    @discardableResult
    public func write(_ line: String) -> Bool {
        writeLock.lock(); defer { writeLock.unlock() }
        var bytes = Array(line.utf8)
        bytes.append(0x0A)
        var offset = 0
        while offset < bytes.count {
            let n = bytes[offset...].withUnsafeBytes { Darwin.write(writeFD, $0.baseAddress, $0.count) }
            if n < 0, errno == EINTR { continue }
            guard n > 0 else { return false }
            offset += n
        }
        return true
    }

    public func close() {
        Darwin.close(readFD)
        if writeFD != readFD { Darwin.close(writeFD) }
    }
}

/// Unix-domain socket helpers.
public enum UnixSocket {
    /// Connects to the socket at `path`, or nil if nothing is listening.
    public static func connect(path: String) -> Int32? {
        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        guard s >= 0 else { return nil }
        guard var addr = address(path) else { Darwin.close(s); return nil }
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
            }
        }
        guard ok else { Darwin.close(s); return nil }
        noSigPipe(s)
        return s
    }

    /// Binds and listens on `path`, replacing a stale socket file. Only the user can connect (0600).
    public static func listen(path: String) throws -> Int32 {
        try FileManager.default.createDirectory(at: URL(fileURLWithPath: path).deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        unlink(path)
        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        guard s >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        guard var addr = address(path) else { Darwin.close(s); throw POSIXError(.ENAMETOOLONG) }
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
            }
        }
        guard bound, chmod(path, 0o600) == 0, Darwin.listen(s, 16) == 0 else {
            let code = errno
            Darwin.close(s)
            throw POSIXError(.init(rawValue: code) ?? .EIO)
        }
        return s
    }

    static func noSigPipe(_ fd: Int32) {
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    private static func address(_ path: String) -> sockaddr_un? {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            for (i, b) in bytes.enumerated() { buf[i] = b }
            buf[bytes.count] = 0
        }
        return addr
    }
}
#endif
