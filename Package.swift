// swift-tools-version: 5.9
//
// DeskusMessenger — чат поддержки Дескуса внутри приложения iOS (iOS 15+, Mac Catalyst 15+).
// Подключение: Xcode → File → Add Package Dependencies →
// https://github.com/andy-sklv/deskus-mobile-sdk
import PackageDescription

let package = Package(
    name: "DeskusMessenger",
    defaultLocalization: "ru",
    platforms: [.iOS(.v15), .macCatalyst(.v15)],
    products: [
        .library(name: "DeskusMessenger", targets: ["DeskusMessenger"]),
    ],
    targets: [
        // PrivacyInfo.xcprivacy — privacy-манифест SDK для App Store.
        .target(name: "DeskusMessenger", path: "ios/Sources/DeskusMessenger", resources: [.process("PrivacyInfo.xcprivacy")]),
        .testTarget(name: "DeskusMessengerTests", dependencies: ["DeskusMessenger"], path: "ios/Tests/DeskusMessengerTests"),
    ]
)
