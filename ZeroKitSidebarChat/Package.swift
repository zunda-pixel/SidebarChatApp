// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ZeroKitSidebarChat",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "ZeroKitChatCore", targets: ["ZeroKitChatCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/OskarGroth/ZeroKit.git", revision: "5b611422f98e7ff0a13a5cc1202842df504ac5f4")
    ],
    targets: [
        .target(name: "ZeroKitChatCore", dependencies: [
            .product(name: "ZeroKitCore", package: "ZeroKit"),
            .product(name: "ZeroKitIOS", package: "ZeroKit", condition: .when(platforms: [.iOS]))
        ]),
        .testTarget(
            name: "ZeroKitChatCoreTests",
            dependencies: [
                "ZeroKitChatCore",
                .product(name: "ZeroKitCore", package: "ZeroKit"),
                .product(name: "ZeroKitMac", package: "ZeroKit", condition: .when(platforms: [.macOS])),
                .product(name: "ZeroKitTestKit", package: "ZeroKit", condition: .when(platforms: [.macOS]))
            ]
        )
    ],
    swiftLanguageModes: [.v5]
)
