// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ezy3D",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "Ezy3DCore", targets: ["Ezy3DCore"]),
        .executable(name: "ezy3D", targets: ["Ezy3DApp"])
    ],
    targets: [
        .target(
            name: "CManifold",
            path: "Sources/CManifold",
            exclude: [
                "vendor/LICENSE"
            ],
            publicHeadersPath: "include",
            cxxSettings: [
                .headerSearchPath("vendor/include"),
                .headerSearchPath("vendor/src"),
                .define("MANIFOLD_PAR", to: "-1"),
                .unsafeFlags([
                    "-std=c++17",
                    "-ffp-contract=off",
                    "-Wno-unused",
                    "-Wno-sign-compare",
                    "-Wno-shorten-64-to-32"
                ])
            ]
        ),
        .target(
            name: "Ezy3DCore",
            dependencies: ["CManifold"],
            path: "Sources/Ezy3DCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "Ezy3DApp",
            dependencies: ["Ezy3DCore"],
            path: "Sources/Ezy3DApp",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "Ezy3DCoreTests",
            dependencies: ["Ezy3DCore"],
            path: "Tests/Ezy3DCoreTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ],
    cxxLanguageStandard: .cxx17
)
