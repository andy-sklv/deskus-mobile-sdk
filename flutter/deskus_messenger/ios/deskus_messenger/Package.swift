// swift-tools-version: 5.9
// Плагин для Swift Package Manager (Flutter 3.24+); CocoaPods — ../deskus_messenger.podspec.
// Исходники SDK — Sources/deskus_messenger/sdk, кладёт tool/sync-sdk.sh.
import PackageDescription

let package = Package(
    name: "deskus_messenger",
    platforms: [
        .iOS("15.0")
    ],
    products: [
        .library(name: "deskus-messenger", targets: ["deskus_messenger"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "deskus_messenger",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ],
            // Privacy-манифест SDK для App Store (копия из integrations/mobile-sdk/ios).
            resources: [
                .process("sdk/PrivacyInfo.xcprivacy")
            ]
        )
    ]
)
