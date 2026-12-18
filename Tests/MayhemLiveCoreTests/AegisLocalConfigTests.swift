import Foundation
import MayhemLiveCore
import Testing

struct AegisLocalConfigTests {
    @Test func defaultsUseCleanAegisPathsUnderHome() {
        let home = URL(fileURLWithPath: "/tmp/aegis-config-home-\(UUID().uuidString)", isDirectory: true)
        let config = AegisLocalConfig.resolve(environment: [:], homeDirectory: home)
        #expect(config.subscriptionDirectory.path == home.appendingPathComponent("Library/Application Support/Aegis/subscription").path)
        #expect(config.matchStatsDirectory.path == home.appendingPathComponent("Library/Application Support/Aegis/aram-match-stats").path)
        #expect(config.tierReportsFile.path == home.appendingPathComponent("Library/Application Support/Aegis/aram-report-tiers-v1.json").path)
        #expect(config.debriefArchiveDirectory.path == home.appendingPathComponent("Library/Application Support/AegisMatchReview").path)
        #expect(config.liveLogsDirectory.path == home.appendingPathComponent("Library/Logs/Aegis-v2").path)
        #expect(config.additionalLogDirectories.map(\.path) == [home.appendingPathComponent("Library/Logs/Aegis").path])
        #expect(config.replaysDirectory.path == home.appendingPathComponent("Documents/League of Legends/Replays").path)
        #expect(config.iconCacheDirectory.path == home.appendingPathComponent("Library/Caches/local.aegis.app/item-icons").path)
        #expect(config.lcuLockfileOverride == nil)
        #expect(config.preferredModel == nil)
    }

    @Test func localConfigFileAndEnvironmentPrecedence() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("aegis-cfg-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let configFile = root.appendingPathComponent("local-config.json")
        let payload = """
        {
          "subscriptionDir": "~/custom/sub",
          "matchStatsDir": "/var/tmp/stats",
          "logsDir": "~/custom/logs-main",
          "additionalLogsDirs": ["~/custom/logs-old"],
          "lcuLockfile": "~/custom/LoL/lockfile",
          "preferredModel": "model-from-file"
        }
        """
        try Data(payload.utf8).write(to: configFile)

        let config = AegisLocalConfig.resolve(
            environment: [
                "AEGIS_LOCAL_CONFIG": configFile.path,
                "AEGIS_SUBSCRIPTION_DIR": "/var/tmp/env-sub",
                "AEGIS_PREFERRED_MODEL": "model-from-env",
            ],
            homeDirectory: root
        )
        #expect(config.subscriptionDirectory.path == "/var/tmp/env-sub")
        #expect(config.matchStatsDirectory.path == "/var/tmp/stats")
        #expect(config.liveLogsDirectory.path == root.appendingPathComponent("custom/logs-main").path)
        #expect(config.additionalLogDirectories.map(\.path) == [root.appendingPathComponent("custom/logs-old").path])
        #expect(config.lcuLockfileOverride?.path == root.appendingPathComponent("custom/LoL/lockfile").path)
        #expect(config.preferredModel == "model-from-env")
    }

    @Test func symlinkConfigFileIsIgnored() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("aegis-sym-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let target = root.appendingPathComponent("real.json")
        try Data(#"{"preferredModel":"symlink-model"}"#.utf8).write(to: target)
        let link = root.appendingPathComponent("link.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        let config = AegisLocalConfig.resolve(
            environment: ["AEGIS_LOCAL_CONFIG": link.path],
            homeDirectory: root
        )
        #expect(config.preferredModel == nil)
    }
}
