// swift-tools-version:5.9
// 只給 Linux（Docker swift:6.2）測試核心邏輯用：tools/core_test.sh。App 本身用 project.yml（XcodeGen）建置。
import PackageDescription

let package = Package(
  name: "TTGCore",
  platforms: [.macOS(.v14)],
  targets: [
    .executableTarget(name: "CoreCheck", path: ".", exclude: ["Sources/App", "Resources", "tools", "project.yml", "README.md", "store"],
                      sources: ["Sources/Core", "Tests/CoreCheck"]),
  ]
)
