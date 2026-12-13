// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Jauge",
  platforms: [.macOS(.v14)],
  products: [
    .executable(name: "jauge-releve", targets: ["JaugeReleve"]),
    .executable(name: "jauge-calcul", targets: ["JaugeCalcul"]),
    .executable(name: "jauge-reglages", targets: ["JaugeReglages"]),
    .executable(name: "Jauge", targets: ["Jauge"]),
  ],
  targets: [
    .target(name: "JaugeMoteur"),
    .target(name: "JaugeSources", dependencies: ["JaugeMoteur"], linkerSettings: [.linkedLibrary("sqlite3")]),
    .target(name: "JaugeEtat", dependencies: ["JaugeSources", "JaugeMoteur"]),
    .target(name: "JaugeAppli", dependencies: ["JaugeEtat", "JaugeSources", "JaugeMoteur"]),
    .executableTarget(name: "JaugeReleve", dependencies: ["JaugeSources"]),
    .executableTarget(name: "JaugeCalcul", dependencies: ["JaugeEtat", "JaugeSources", "JaugeMoteur"]),
    .executableTarget(name: "JaugeReglages", dependencies: ["JaugeEtat", "JaugeMoteur"]),
    .executableTarget(name: "Jauge", dependencies: ["JaugeAppli", "JaugeEtat", "JaugeMoteur"]),
    .testTarget(name: "JaugeSourcesTests", dependencies: ["JaugeSources", "JaugeMoteur"]),
    .testTarget(name: "JaugeMoteurTests", dependencies: ["JaugeMoteur"]),
    .testTarget(name: "JaugeEtatTests", dependencies: ["JaugeAppli", "JaugeEtat", "JaugeSources", "JaugeMoteur"]),
  ]
)
