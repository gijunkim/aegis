import Darwin
import MayhemDomainCore
import Foundation
import MayhemLiveCore

/// Callers enqueue small telemetry snapshots in observation order. All encoding,
/// file management and mutable writer state are confined to the utility queue.
final class MayhemSessionLogger: @unchecked Sendable {
    typealias Fields = MayhemReviewFields
    static let defaultMaxFiles = 120
    static let disabled = MayhemSessionLogger(directory: nil)

    static var liveDirectory: URL { MayhemMatchReviewReader.liveDirectory }

    static func live(maxFiles: Int = MayhemSessionLogger.defaultMaxFiles, maxBytesPerFile: Int = 2 * 1024 * 1024) -> MayhemSessionLogger {
        return MayhemSessionLogger(directory: liveDirectory, maxFiles: maxFiles, maxBytesPerFile: maxBytesPerFile)
    }

    private let directory: URL?
    private let maxFiles: Int
    private let maxBytesPerFile: Int
    var isEnabled: Bool { directory != nil && maxFiles > 0 && maxBytesPerFile > 0 }
    var recoveryDirectory: URL? { isEnabled ? directory : nil }

    private let queue = DispatchQueue(label: "Aegis.session-logger", qos: .utility)
    private var handle: FileHandle?
    private var activeFile: URL?
    private var remaining = 0
    private var skippedScans = 0
    // A full or unwritable session stays closed until explicitly replaced.
    private var sessionStarted = false
    private lazy var timestamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    init(directory: URL?, maxFiles: Int = MayhemSessionLogger.defaultMaxFiles, maxBytesPerFile: Int = 2 * 1024 * 1024) {
        self.directory = directory
        self.maxFiles = maxFiles
        self.maxBytesPerFile = maxBytesPerFile
    }

    func beginSession(label: String) {
        guard isEnabled else { return }
        let now = Date()
        queue.async { self.open(label: label, at: now) }
    }

    func log(_ event: String, intent: MayhemBuildIntent, fields: Fields = [:]) {
        var snapshot = fields
        if intent != .auto || event == "build_intent_changed" { snapshot["buildIntent"] = intent.rawValue }
        log(event, fields: snapshot)
    }

    func log(_ event: String, at date: Date = Date(), fields: Fields = [:]) {
        guard isEnabled else { return }
        queue.async {
            if !self.sessionStarted { self.open(label: "session", at: date) }
            guard let handle = self.handle else { return }
            var record = fields.mapValues { $0 as Any }
            if event == "match_end", self.skippedScans > 0 { record["skippedScans"] = self.skippedScans }
            record["ts"] = self.timestamp.string(from: date)
            record["event"] = event
            guard var line = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) else { return }
            line.append(0x0a)
            // A long scoreboard or a repeated OCR miss must not consume
            // the space for final purchases, shop returns and the debrief.
            if (event == "ocr_scan" || event == "scoreboard_scan" || event == "squad_vision"),
               self.remaining - line.count < self.maxBytesPerFile / 5 {
                self.skippedScans += 1
                return
            }
            guard line.count <= self.remaining else { self.close(); return }
            do {
                try handle.write(contentsOf: line)
                self.remaining -= line.count
                if self.remaining == 0 { self.close() }
            } catch { self.close() }
        }
    }

    func endSession(onClosed: (@Sendable (URL?) -> Void)? = nil) {
        guard isEnabled else { onClosed?(nil); return }
        queue.async {
            self.close()
            self.sessionStarted = false
            let file = self.activeFile
            self.activeFile = nil
            onClosed?(file)
        }
    }

    /// A FIFO barrier for all events already submitted. FileHandle writes are unbuffered.
    func flush() async {
        guard isEnabled else { return }
        await withCheckedContinuation { continuation in queue.async { continuation.resume() } }
    }

    private func close() {
        try? handle?.close()
        handle = nil
    }

    private func open(label: String, at date: Date) {
        close()
        activeFile = nil
        skippedScans = 0
        sessionStarted = true
        guard let directory else { return }
        let manager = FileManager.default
        let safeLabel = label.utf8.prefix(48).map { byte -> Character in
            switch byte {
            case 48...57, 65...90, 97...122: return Character(UnicodeScalar(byte))
            default: return "-"
            }
        }
        let stamp = timestamp.string(from: date).replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "T", with: "-")
        let stem = "session-\(stamp)-\(safeLabel.isEmpty ? "session" : String(safeLabel))"
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
            guard try directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else { return }
            var file = directory.appendingPathComponent(stem + ".jsonl")
            // Open the file once, owner-only, without ever truncating an existing session.
            while true {
                let fd = Darwin.open(file.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
                if fd >= 0 {
                    handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
                    activeFile = file
                    break
                }
                guard errno == EEXIST else { return }
                file = directory.appendingPathComponent(stem + "-" + UUID().uuidString + ".jsonl")
            }
            remaining = maxBytesPerFile
            try prune(in: directory, keeping: file)
        } catch { close() }
    }

    private func prune(in directory: URL, keeping active: URL) throws {
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
        let files = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))
        let older = files.compactMap { url -> (URL, Date)? in
            guard url.lastPathComponent != active.lastPathComponent, url.lastPathComponent.hasPrefix("session-"),
                  url.pathExtension == "jsonl", let info = try? url.resourceValues(forKeys: keys),
                  info.isRegularFile == true, info.isSymbolicLink != true else { return nil }
            return (url, info.contentModificationDate ?? .distantPast)
        }.sorted { $0.1 == $1.1 ? $0.0.lastPathComponent > $1.0.lastPathComponent : $0.1 > $1.1 }
        for (url, _) in older.dropFirst(maxFiles - 1) { try manager.removeItem(at: url) }
    }
}
