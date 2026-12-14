// cwm-host：Chrome 本地消息机制的通信程序。
//
// Chrome 为每个资料里的插件各启动一个这样的进程，通过标准输入输出说话
// （每条消息前面 4 字节长度，本机字节序，后面是 UTF-8 JSON）。
// 这个程序只做转发：把插件的消息按行转给菜单栏小程序的 Unix socket，
// 把小程序的回复转回给插件。小程序没运行时，记住最新的身份和窗口信息，
// 每秒重试连接，连上后补发。
//
// 只在本机通信，不碰任何密码。

import Foundation
import CWMShared

signal(SIGPIPE, SIG_IGN)

let stdoutLock = NSLock()
let stateLock = NSLock()
var appSocket: LineSocket?
var pendingHello: Data?
var pendingState: Data?

/// 发给 Chrome 插件。
func writeToChrome(_ json: Data) {
    // Chrome 规定从通信程序发往插件的单条消息不能超过 1MB。
    guard json.count < 1_000_000 else { return }
    var length = UInt32(json.count).littleEndian
    var packet = Data(bytes: &length, count: 4)
    packet.append(json)
    stdoutLock.lock()
    let ok = CWMIO.writeAll(fd: STDOUT_FILENO, data: packet)
    stdoutLock.unlock()
    if !ok { exit(0) } // Chrome 那头已经关了
}

func writeToChrome(_ object: [String: Any]) {
    if let data = CWMJSON.encode(object) { writeToChrome(data) }
}

/// 收到插件的一条消息。
func handleFromChrome(_ body: Data) {
    // 重新序列化一次，保证是单行紧凑 JSON。
    guard let object = CWMJSON.decode(body), let line = CWMJSON.encode(object) else { return }
    let type = object["type"] as? String
    stateLock.lock()
    if type == "hello" { pendingHello = line }
    if type == "state" { pendingState = line }
    let sock = appSocket
    stateLock.unlock()
    sock?.sendLine(line)
}

// 连接菜单栏小程序的后台线程。
Thread.detachNewThread {
    var announcedOffline = false
    while true {
        if let fd = UnixSocket.connect(path: CWMPaths.socketPath) {
            let sock = LineSocket(fd: fd)
            stateLock.lock()
            appSocket = sock
            let hello = pendingHello
            let state = pendingState
            stateLock.unlock()
            if let hello { sock.sendLine(hello) }
            if let state { sock.sendLine(state) }
            writeToChrome(["type": "hostStatus", "appConnected": true])
            announcedOffline = false

            while let line = sock.readLine() {
                if !line.isEmpty { writeToChrome(line) }
            }

            stateLock.lock()
            appSocket = nil
            stateLock.unlock()
            sock.close()
        }
        if !announcedOffline {
            writeToChrome(["type": "hostStatus", "appConnected": false])
            announcedOffline = true
        }
        Thread.sleep(forTimeInterval: 1.0)
    }
}

// 主线程：读 Chrome 发来的消息，标准输入关闭就退出。
while true {
    guard let header = CWMIO.readExactly(fd: STDIN_FILENO, count: 4) else { exit(0) }
    let length = header.withUnsafeBytes { raw -> UInt32 in
        var value: UInt32 = 0
        withUnsafeMutableBytes(of: &value) { $0.copyBytes(from: raw.prefix(4)) }
        return UInt32(littleEndian: value)
    }
    guard length < 64 * 1024 * 1024,
          let body = CWMIO.readExactly(fd: STDIN_FILENO, count: Int(length))
    else { exit(0) }
    handleFromChrome(body)
}
