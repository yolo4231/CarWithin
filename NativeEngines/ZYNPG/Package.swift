// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ZYNPG",
    platforms: [.iOS(.v16)],
    products: [.library(name: "ZYNPGEngine", targets: ["ZYNPGEngine"])],
    targets: [
        .target(name: "ZYNPGCrypto", path: "Crypto"),
        .target(name: "ZYNPGObjC", path: "ObjC", cSettings: [.unsafeFlags(["-fobjc-arc"])]),
        .target(name: "ZYNPGEngine", dependencies: ["ZYNPGCrypto", "ZYNPGObjC"], path: "Engine")
    ]
)
