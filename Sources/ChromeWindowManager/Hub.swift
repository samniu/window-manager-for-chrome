import Foundation
import CWMShared

/// 本机 Unix socket 服务：每个 cwm-host 进程（也就是每个资料里的插件）连一条。
/// 只监听用户目录下的 socket 文件，权限 0600，不开任何网络端口。
final class Hub {
    typealias MessageHandler = @MainActor (_ connectionID: Int, _ message: [String: Any]) -> Void
    typealias DisconnectHandler = @MainActor (_ connectionID: Int) -> Void

    private var listenFD: Int32 = -1
    private let lock = NSLock()
    private var connections: [Int: LineSocket] = [:]
    private var nextID = 1

    var onMessage: MessageHandler?
    var onDisconnect: DisconnectHandler?

    /// 检查是不是已经有一个小程序在运行。
    static func anotherInstanceIsRunning() -> Bool {
        if let fd = UnixSocket.connect(path: CWMPaths.socketPath) {
            close(fd)
            return true
        }
        return false
    }

    func start() throws {
        try CWMPaths.ensureSupportDir()
        listenFD = try UnixSocket.listen(path: CWMPaths.socketPath)
        let fd = listenFD
        Thread.detachNewThread { [weak self] in
            while let client = UnixSocket.accept(fd) {
                self?.handleNewConnection(client)
            }
        }
    }

    private func handleNewConnection(_ fd: Int32) {
        let socket = LineSocket(fd: fd)
        lock.lock()
        let id = nextID
        nextID += 1
        connections[id] = socket
        lock.unlock()

        Thread.detachNewThread { [weak self] in
            while let line = socket.readLine() {
                guard !line.isEmpty, let message = CWMJSON.decode(line) else { continue }
                let handler = self?.onMessage
                Task { @MainActor in handler?(id, message) }
            }
            socket.close()
            self?.removeConnection(id)
            let handler = self?.onDisconnect
            Task { @MainActor in handler?(id) }
        }
    }

    private func removeConnection(_ id: Int) {
        lock.lock()
        connections[id] = nil
        lock.unlock()
    }

    /// 发消息给某个资料的插件。
    func send(_ connectionID: Int, _ message: [String: Any]) {
        lock.lock()
        let socket = connections[connectionID]
        lock.unlock()
        socket?.send(message)
    }

    func stop() {
        lock.lock()
        let all = Array(connections.values)
        connections.removeAll()
        lock.unlock()
        all.forEach { $0.close() }
        if listenFD >= 0 {
            close(listenFD)
            listenFD = -1
        }
        unlink(CWMPaths.socketPath)
    }
}
