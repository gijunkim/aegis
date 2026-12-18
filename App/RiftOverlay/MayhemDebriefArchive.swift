import Darwin
import Foundation
import MayhemDomainCore
import MayhemLiveCore

/// A bounded, owner-only local archive. Serialize read-modify-write so a
/// delayed network result cannot replace a newer game's record.
actor MayhemDebriefArchive {
    static var live: MayhemDebriefArchive {
        MayhemDebriefArchive(directory: AegisLocalConfig.current.debriefArchiveDirectory)
    }
    private let directory: URL
    private let limit = 2_097_152
    private var url: URL { directory.appendingPathComponent("debriefs-v1.json") }
    init(directory: URL) { self.directory = directory }

    private func safeDirectory(create: Bool) -> Bool {
        if create && mkdir(directory.path, 0o700) != 0 && errno != EEXIST { return false }
        var status = stat()
        return lstat(directory.path, &status) == 0 && (status.st_mode & S_IFMT) == S_IFDIR &&
            status.st_uid == getuid() && status.st_mode & 0o077 == 0
    }

    private func records() -> [MayhemPostGame]? {
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return errno == ENOENT ? [] : nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var status = stat()
        guard fstat(fd, &status) == 0, status.st_uid == getuid(), status.st_mode & 0o077 == 0,
              (status.st_mode & S_IFMT) == S_IFREG, status.st_nlink == 1, status.st_size <= limit,
              let data = try? handle.read(upToCount: limit + 1), data.count <= limit,
              let rows = try? JSONDecoder().decode([MayhemPostGame].self, from: data),
              rows.count <= 200, rows.allSatisfy(\.valid) else { return nil }
        return rows
    }

    func load() -> [MayhemPostGame] { safeDirectory(create: false) ? records() ?? [] : [] }

    @discardableResult func save(_ record: MayhemPostGame) -> Bool {
        guard record.valid, safeDirectory(create: true), var rows = records() else { return false }
        if rows.contains(where: { $0.id == record.id && $0.selection != nil }) && record.selection == nil { return true }
        rows.removeAll { $0.id == record.id }
        rows.append(record)
        let archive = Array(rows.sorted { $0.id > $1.id }.prefix(200))
        guard let data = try? JSONEncoder().encode(archive), data.count <= limit else { return false }
        let temporary = directory.appendingPathComponent(".review-" + UUID().uuidString)
        let fd = Darwin.open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return false }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close(); _ = unlink(temporary.path) }
        do {
            try file.write(contentsOf: data)
            try file.synchronize()
            try file.close()
            return rename(temporary.path, url.path) == 0
        } catch { return false }
    }
}
