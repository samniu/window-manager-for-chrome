import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// 两个程序共用的路径。所有数据都放在本机用户目录里。
public enum CWMPaths {
    public static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    /// ~/Library/Application Support/ChromeWindowManager
    public static var supportDir: URL {
        home.appendingPathComponent("Library/Application Support/ChromeWindowManager", isDirectory: true)
    }

    /// 菜单栏小程序监听的 Unix socket。
    public static var socketPath: String { supportDir.appendingPathComponent("cwm.sock").path }

    /// 用户给每个资料设的名称、颜色、图标。
    public static var stylesFile: URL { supportDir.appendingPathComponent("profile-styles.json") }

    /// Chrome 的用户数据目录。
    public static var chromeDir: URL {
        home.appendingPathComponent("Library/Application Support/Google/Chrome", isDirectory: true)
    }

    public static func ensureSupportDir() throws {
        try FileManager.default.createDirectory(
            at: supportDir, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
    }
}

/// 一个按行收发 JSON 的 socket 连接（每行一条 JSON，紧凑格式，不含换行）。
public final class LineSocket {
    public let fd: Int32
    private let writeLock = NSLock()
    private let closeLock = NSLock()
    private var closed = false
    private var buffer = Data()

    public init(fd: Int32) {
        self.fd = fd
        var one: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    }

    /// 发送一条字典消息。
    @discardableResult
    public func send(_ object: [String: Any]) -> Bool {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [])
        else { return false }
        return sendLine(data)
    }

    /// 发送一条已经序列化好的 JSON（不能含换行）。
    @discardableResult
    public func sendLine(_ json: Data) -> Bool {
        var payload = json
        payload.append(0x0A)
        writeLock.lock()
        defer { writeLock.unlock() }
        return CWMIO.writeAll(fd: fd, data: payload)
    }

    /// 阻塞读一行；连接断开时返回 nil。
    public func readLine() -> Data? {
        while true {
            if let idx = buffer.firstIndex(of: 0x0A) {
                let line = buffer.subdata(in: buffer.startIndex..<idx)
                buffer.removeSubrange(buffer.startIndex...idx)
                return line
            }
            if buffer.count > 16 * 1024 * 1024 { return nil } // 防止异常数据撑爆内存
            var chunk = [UInt8](repeating: 0, count: 65536)
            let n = chunk.withUnsafeMutableBytes { raw -> Int in
                Darwin.read(fd, raw.baseAddress, raw.count)
            }
            if n < 0 && errno == EINTR { continue }
            if n <= 0 { return nil }
            buffer.append(contentsOf: chunk[0..<n])
        }
    }

    public func close() {
        closeLock.lock()
        defer { closeLock.unlock() }
        if closed { return }
        closed = true
        Darwin.shutdown(fd, SHUT_RDWR)
        Darwin.close(fd)
    }
}

public enum CWMIO {
    /// 把数据完整写进文件描述符。
    public static func writeAll(fd: Int32, data: Data) -> Bool {
        return data.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return true }
            var offset = 0
            while offset < raw.count {
                let n = Darwin.write(fd, base + offset, raw.count - offset)
                if n < 0 && errno == EINTR { continue }
                if n <= 0 { return false }
                offset += n
            }
            return true
        }
    }

    /// 阻塞读满 count 个字节；读到文件结尾返回 nil。
    public static func readExactly(fd: Int32, count: Int) -> Data? {
        if count == 0 { return Data() }
        var result = Data(capacity: count)
        var chunk = [UInt8](repeating: 0, count: min(count, 65536))
        while result.count < count {
            let want = min(chunk.count, count - result.count)
            let n = chunk.withUnsafeMutableBytes { raw -> Int in
                Darwin.read(fd, raw.baseAddress, want)
            }
            if n < 0 && errno == EINTR { continue }
            if n <= 0 { return nil }
            result.append(contentsOf: chunk[0..<n])
        }
        return result
    }
}

/// Unix socket 的建立、监听、连接。
public enum UnixSocket {
    private static func makeAddress(_ path: String) -> sockaddr_un? {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard path.utf8.count < capacity else { return nil }
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: capacity) { cptr in
                _ = strncpy(cptr, path, capacity - 1)
            }
        }
        return addr
    }

    /// 连接到已在监听的 socket；失败返回 nil。
    public static func connect(path: String) -> Int32? {
        guard var addr = makeAddress(path) else { return nil }
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        if fd < 0 { return nil }
        let len = socklen_t(MemoryLayout<sockaddr_un>.size)
        let result = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, len) }
        }
        if result != 0 {
            Darwin.close(fd)
            return nil
        }
        return fd
    }

    public enum SocketError: Error, CustomStringConvertible {
        case pathTooLong, socket(Int32), bind(Int32), listen(Int32)
        public var description: String {
            switch self {
            case .pathTooLong: return "socket 路径太长"
            case .socket(let e): return "socket() 失败：\(String(cString: strerror(e)))"
            case .bind(let e): return "bind() 失败：\(String(cString: strerror(e)))"
            case .listen(let e): return "listen() 失败：\(String(cString: strerror(e)))"
            }
        }
    }

    /// 在 path 上监听（会先删除残留的旧 socket 文件）。
    public static func listen(path: String) throws -> Int32 {
        guard var addr = makeAddress(path) else { throw SocketError.pathTooLong }
        unlink(path)
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        if fd < 0 { throw SocketError.socket(errno) }
        let len = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, len) }
        }
        if bound != 0 {
            let e = errno
            Darwin.close(fd)
            throw SocketError.bind(e)
        }
        chmod(path, 0o600) // 只有当前用户能连
        if Darwin.listen(fd, 16) != 0 {
            let e = errno
            Darwin.close(fd)
            throw SocketError.listen(e)
        }
        return fd
    }

    /// 阻塞等待一个新连接。
    public static func accept(_ listenFD: Int32) -> Int32? {
        while true {
            let fd = Darwin.accept(listenFD, nil, nil)
            if fd >= 0 { return fd }
            if errno == EINTR { continue }
            return nil
        }
    }
}

public enum CWMJSON {
    public static func decode(_ data: Data) -> [String: Any]? {
        return (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any]
    }

    public static func encode(_ object: [String: Any]) -> Data? {
        guard JSONSerialization.isValidJSONObject(object) else { return nil }
        return try? JSONSerialization.data(withJSONObject: object, options: [])
    }
}
