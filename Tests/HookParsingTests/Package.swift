// swift-tools-version:5.9
// Uygulamanın Xcode projesinde test hedefi yok; bu paket hook ucunun saf
// parçalarını (boringNotch/extras/HookParsing.swift, sembolik bağlantı) test eder.
// Çalıştırma: cd Tests/HookParsingTests && swift test
import PackageDescription

let package = Package(
    name: "HookParsingTests",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "HookParsing", path: "Sources/HookParsing"),
        .testTarget(name: "HookParsingTests", dependencies: ["HookParsing"], path: "Tests/HookParsingTests"),
    ]
)
