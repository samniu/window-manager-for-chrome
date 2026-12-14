// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ChromeWindowManager",
    platforms: [.macOS(.v13)],
    targets: [
        // 小程序和本地通信程序共用的代码：路径、Unix socket、按行收发 JSON。
        .target(name: "CWMShared"),
        // 菜单栏小程序。
        .executableTarget(name: "ChromeWindowManager", dependencies: ["CWMShared"]),
        // Chrome 本地消息机制启动的通信程序（每个资料一个进程），把消息转给菜单栏小程序。
        .executableTarget(name: "CWMHost", dependencies: ["CWMShared"]),
    ]
)
