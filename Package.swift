// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Aegis",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "MayhemCoach", targets: ["MayhemCoach"]),
               .executable(name: "Aegis", targets: ["Aegis"]),
               .executable(name: "MayhemHistoryEval", targets: ["MayhemHistoryEval"])],
    targets: [
        .target(name: "RiftCore", path: "App/RiftCore", resources: [.process("Resources")]),
        .target(name: "MayhemLiveCore", path: "App/MayhemLiveCore"),
        .target(name: "MayhemDomainCore", dependencies: ["MayhemLiveCore", "RiftCore"],
                path: "App/MayhemDomainCore", resources: [.process("Resources")]),
        .target(name: "MayhemSubscriptionAI", dependencies: ["MayhemLiveCore"], path: "App/MayhemSubscriptionAI"),
        .target(name: "MayhemHistoryEvaluation", dependencies: ["MayhemLiveCore", "RiftCore"], path: "App/MayhemHistoryEvaluation"),
        .executableTarget(name: "MayhemHistoryEval", dependencies: ["MayhemHistoryEvaluation"], path: "App/MayhemHistoryEval"),
        .executableTarget(name: "Aegis", dependencies: ["RiftCore", "MayhemLiveCore", "MayhemDomainCore", "MayhemSubscriptionAI"],
            path: "App/RiftOverlay",
            resources: [.process("Resources")]),
        .target(name: "MayhemCore", path: "App/MayhemCore"),
        .target(name: "MayhemAI", path: "App/MayhemAI"),
        .executableTarget(name: "MayhemCoach", dependencies: ["MayhemCore", "MayhemAI"], path: "App/MayhemCoach"),
        .testTarget(name: "RiftCoreTests", dependencies: ["RiftCore"]),
        .testTarget(name: "MayhemCoreTests", dependencies: ["MayhemCore"]),
        .testTarget(name: "MayhemAITests", dependencies: ["MayhemAI"]),
        .testTarget(name: "MayhemLiveCoreTests", dependencies: ["MayhemLiveCore"]),
        .testTarget(name: "MayhemDomainCoreTests", dependencies: ["MayhemDomainCore", "MayhemLiveCore"]),
        .testTarget(name: "MayhemSubscriptionAITests", dependencies: ["MayhemSubscriptionAI"]),
        .testTarget(name: "MayhemHistoryEvaluationTests", dependencies: ["MayhemHistoryEvaluation", "MayhemLiveCore"]),
        .testTarget(name: "MayhemAppTests", dependencies: ["Aegis", "RiftCore", "MayhemLiveCore", "MayhemDomainCore", "MayhemSubscriptionAI"],
                    resources: [.copy("Fixtures/roster-shop-16.23.json")])
    ]
)
