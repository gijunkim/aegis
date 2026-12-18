import Darwin
import Foundation

/// Centralizes machine-local and user-local runtime paths so personal
/// directories and preferences remain isolated outside the repository.
///
/// Resolution priority for each field:
/// 1. Explicit process environment variable (`AEGIS_*`)
/// 2. Optional local JSON file (`$AEGIS_LOCAL_CONFIG` or
///    `~/Library/Application Support/Aegis/local-config.json`)
/// 3. Standard macOS user-directory defaults under `~/Library/` and `~/Documents/`
public struct AegisLocalConfig: Equatable, Sendable {
    public struct FileOverrides: Codable, Equatable, Sendable {
        public var subscriptionDir: String?
        public var matchStatsDir: String?
        public var tiersFile: String?
        public var debriefsDir: String?
        public var logsDir: String?
        public var additionalLogsDirs: [String]?
        public var replaysDir: String?
        public var cacheDir: String?
        public var lcuLockfile: String?
        public var preferredModel: String?
    }

    public static let defaultConfigRelativePath = "Library/Application Support/Aegis/local-config.json"

    public let subscriptionDirectory: URL
    public let matchStatsDirectory: URL
    public let tierReportsFile: URL
    public let debriefArchiveDirectory: URL
    public let liveLogsDirectory: URL
    public let additionalLogDirectories: [URL]
    public let replaysDirectory: URL
    public let iconCacheDirectory: URL
    public let lcuLockfileOverride: URL?
    public let preferredModel: String?

    public var allLogDirectories: [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        for url in [liveLogsDirectory] + additionalLogDirectories {
            let key = url.standardizedFileURL.path
            if seen.insert(key).inserted {
                result.append(url)
            }
        }
        return result
    }

    public static var current: AegisLocalConfig {
        resolve(environment: ProcessInfo.processInfo.environment,
                homeDirectory: FileManager.default.homeDirectoryForCurrentUser)
    }

    public static func resolve(
        environment: [String: String],
        configFileURL: URL? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> AegisLocalConfig {
        let configURL: URL = {
            if let configFileURL { return configFileURL }
            if let overridePath = nonEmpty(environment["AEGIS_LOCAL_CONFIG"]) {
                return expandPath(overridePath, home: homeDirectory, isDirectory: false)
            }
            return homeDirectory.appendingPathComponent(defaultConfigRelativePath, isDirectory: false)
        }()

        let file = loadOverrides(from: configURL)

        let appSupport = homeDirectory
            .appendingPathComponent("Library/Application Support/Aegis", isDirectory: true)
        let caches = homeDirectory
            .appendingPathComponent("Library/Caches/local.aegis.app", isDirectory: true)

        let subscriptionDirectory = resolveURL(
            env: environment["AEGIS_SUBSCRIPTION_DIR"],
            file: file?.subscriptionDir,
            fallback: appSupport.appendingPathComponent("subscription", isDirectory: true),
            home: homeDirectory,
            isDirectory: true
        )
        let matchStatsDirectory = resolveURL(
            env: environment["AEGIS_MATCH_STATS_DIR"],
            file: file?.matchStatsDir,
            fallback: appSupport.appendingPathComponent("aram-match-stats", isDirectory: true),
            home: homeDirectory,
            isDirectory: true
        )
        let tierReportsFile = resolveURL(
            env: environment["AEGIS_TIERS_FILE"],
            file: file?.tiersFile,
            fallback: appSupport.appendingPathComponent("aram-report-tiers-v1.json", isDirectory: false),
            home: homeDirectory,
            isDirectory: false
        )
        let debriefArchiveDirectory = resolveURL(
            env: environment["AEGIS_DEBRIEFS_DIR"],
            file: file?.debriefsDir,
            fallback: homeDirectory.appendingPathComponent("Library/Application Support/AegisMatchReview", isDirectory: true),
            home: homeDirectory,
            isDirectory: true
        )
        let liveLogsDirectory = resolveURL(
            env: environment["AEGIS_LOGS_DIR"],
            file: file?.logsDir,
            fallback: homeDirectory.appendingPathComponent("Library/Logs/Aegis-v2", isDirectory: true),
            home: homeDirectory,
            isDirectory: true
        )

        let additionalRaw: [String]
        if let envAdditional = environment["AEGIS_ADDITIONAL_LOGS_DIRS"] {
            additionalRaw = envAdditional
                .split(separator: ":")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        } else if let fileAdditional = file?.additionalLogsDirs {
            additionalRaw = fileAdditional
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        } else {
            additionalRaw = ["~/Library/Logs/Aegis"]
        }
        let additionalLogDirectories = additionalRaw.map {
            expandPath($0, home: homeDirectory, isDirectory: true)
        }

        let replaysDirectory = resolveURL(
            env: environment["AEGIS_REPLAYS_DIR"],
            file: file?.replaysDir,
            fallback: homeDirectory.appendingPathComponent("Documents/League of Legends/Replays", isDirectory: true),
            home: homeDirectory,
            isDirectory: true
        )
        let iconCacheDirectory = resolveURL(
            env: environment["AEGIS_CACHE_DIR"],
            file: file?.cacheDir,
            fallback: caches.appendingPathComponent("item-icons", isDirectory: true),
            home: homeDirectory,
            isDirectory: true
        )
        let lcuLockfileOverride: URL? = (nonEmpty(environment["AEGIS_LCU_LOCKFILE"]) ?? nonEmpty(file?.lcuLockfile))
            .map { expandPath($0, home: homeDirectory, isDirectory: false) }
        let preferredModel = nonEmpty(environment["AEGIS_PREFERRED_MODEL"]) ?? nonEmpty(file?.preferredModel)

        return AegisLocalConfig(
            subscriptionDirectory: subscriptionDirectory,
            matchStatsDirectory: matchStatsDirectory,
            tierReportsFile: tierReportsFile,
            debriefArchiveDirectory: debriefArchiveDirectory,
            liveLogsDirectory: liveLogsDirectory,
            additionalLogDirectories: additionalLogDirectories,
            replaysDirectory: replaysDirectory,
            iconCacheDirectory: iconCacheDirectory,
            lcuLockfileOverride: lcuLockfileOverride,
            preferredModel: preferredModel
        )
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func resolveURL(
        env: String?,
        file: String?,
        fallback: URL,
        home: URL,
        isDirectory: Bool
    ) -> URL {
        if let raw = nonEmpty(env) ?? nonEmpty(file) {
            return expandPath(raw, home: home, isDirectory: isDirectory)
        }
        return fallback
    }

    private static func expandPath(_ raw: String, home: URL, isDirectory: Bool) -> URL {
        if raw == "~" {
            return home
        }
        if raw.hasPrefix("~/") {
            let suffix = String(raw.dropFirst(2))
            return home.appendingPathComponent(suffix, isDirectory: isDirectory)
        }
        return URL(fileURLWithPath: raw, isDirectory: isDirectory)
    }

    private static func loadOverrides(from url: URL) -> FileOverrides? {
        let maxBytes = 65_536
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_nlink == 1,
              info.st_size > 0,
              info.st_size <= maxBytes,
              let data = try? handle.read(upToCount: maxBytes + 1),
              data.count <= maxBytes else {
            return nil
        }
        return try? JSONDecoder().decode(FileOverrides.self, from: data)
    }
}
