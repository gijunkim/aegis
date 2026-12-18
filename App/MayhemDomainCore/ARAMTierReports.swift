import RiftCore
import Foundation
import MayhemLiveCore

public struct ARAMTierEvidence: Equatable, Sendable {
    public let grade: String
    public let patch: String
    public let championKey: String?
    public let sampleCount: Int?
    public let importedAt: Date
    public let patchInTable: Bool
    public let scopeInTable: Bool
    public internal(set) var sourceWindow: String? = nil
    public internal(set) var windowStart: String? = nil
    public internal(set) var windowEnd: String? = nil
    public internal(set) var asOf: String? = nil
    public var sourceSnapshot: Bool { sourceWindow != nil }
}

/// User-supplied visible tiers. Website row numbers and website IDs are not Riot IDs.
@MainActor public final class ARAMTierReportStore {
    private struct Entry: Codable {
        let name: String
        let grade: String
        let sampleCount: Int?
    }
    private struct Snapshot: Codable {
        let patch: String
        let championKey: String?
        let importedAt: Date
        let patchInTable: Bool
        let scopeInTable: Bool
        let entries: [Int: Entry]
    }
    private struct PublisherReport: Decodable {
        struct GradedAugment: Decodable {
            let name: String
            let grade: String
            let rank: Int
            let sampleCount: Int
        }
        let source: String
        let queueID: Int
        let catalogPatch: String
        let window: String
        let startDay: String
        let endDay: String
        let publishedAt: String
        let entries: [Int: GradedAugment]
    }
    private var publisher: PublisherReport?
    private var publisherFileDate = Date.distantPast
    private var snapshots: [Snapshot] = []
    private let fileURL: URL
    private static let grades: Set<String> = ["S", "A", "B", "C", "D"]

    public init(fileURL: URL) {
        self.fileURL = fileURL
        if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 8_000_000,
           let bytes = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([Snapshot].self, from: bytes) {
            snapshots = saved
        }
        loadPublisherReport()
    }

    private func loadPublisherReport() {
        let file = fileURL.deletingLastPathComponent().appendingPathComponent("aram-match-stats/overall-tiers.json")
            .resolvingSymlinksInPath()
        publisher = nil
        guard let attrs = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
              let size = attrs.fileSize, (1...2_000_000).contains(size),
              let bytes = try? Data(contentsOf: file),
              let value = try? JSONDecoder().decode(PublisherReport.self, from: bytes),
              PublicOrigins.acceptsReport(value.source), value.queueID == 2400,
              Self.family(value.catalogPatch) == value.catalogPatch, value.window == "recent7",
              !value.entries.isEmpty, value.entries.count <= 2_000 else { return }
        let iso = ISO8601DateFormatter()
        guard let start = iso.date(from: value.startDay + "T00:00:00Z"),
              let end = iso.date(from: value.endDay + "T00:00:00Z"),
              end.timeIntervalSince(start) == 6 * 86400 else { return }
        let standardTime = iso.date(from: value.publishedAt)
        iso.formatOptions.insert(.withFractionalSeconds)
        guard standardTime != nil || iso.date(from: value.publishedAt) != nil,
              value.entries.allSatisfy({ id, row in id > 0 && !row.name.isEmpty && Self.grades.contains(row.grade) &&
                  row.sampleCount > 0 && row.rank > 0 }),
              Set(value.entries.values.map(\.rank)).count == value.entries.count else { return }
        publisher = value
        publisherFileDate = attrs.contentModificationDate ?? .distantPast
    }

    public func refreshPublisherReport() {
        loadPublisherReport()
    }

    public func publisherSummary(catalog: MayhemCatalog) -> String? {
        guard let publisher, catalog.patch.flatMap(Self.family) == publisher.catalogPatch else { return nil }
        let matches = publisher.entries.filter { catalog.augments[$0.key]?.name == $0.value.name }.count
        guard matches > 0 else { return nil }
        return "\(matches) overall grades · \(publisher.startDay) to \(publisher.endDay)"
    }

    public func row(for id: Int, championKey: String?, catalog: MayhemCatalog) -> ARAMTierEvidence? {
        guard let patch = catalog.patch.flatMap(Self.family), let name = catalog.augments[id]?.name else { return nil }
        let champion = championKey.map(MayhemCatalogDecoder.normalizeChampionKey)
        let matching = snapshots.filter { $0.patch == patch }
        let specific = champion.flatMap { key in matching.first { $0.championKey == key } }
        for snapshot in [specific, matching.first { $0.championKey == nil }].compactMap({ $0 }) {
            guard let entry = snapshot.entries[id], entry.name == name, Self.grades.contains(entry.grade) else { continue }
            return ARAMTierEvidence(grade: entry.grade, patch: patch, championKey: snapshot.championKey,
                                    sampleCount: entry.sampleCount, importedAt: snapshot.importedAt,
                                    patchInTable: snapshot.patchInTable, scopeInTable: snapshot.scopeInTable)
        }
        guard let publisher, publisher.catalogPatch == patch,
              let entry = publisher.entries[id], entry.name == name else { return nil }
        return ARAMTierEvidence(grade: entry.grade, patch: patch, championKey: nil, sampleCount: entry.sampleCount,
                                importedAt: publisherFileDate, patchInTable: false, scopeInTable: false,
                                sourceWindow: publisher.window, windowStart: publisher.startDay, windowEnd: publisher.endDay,
                                asOf: publisher.publishedAt)
    }

    public func savedCount(patch: String?, championKey: String?) -> Int {
        snapshots.first { $0.patch == patch.flatMap(Self.family) && $0.championKey == championKey }?.entries.count ?? 0
    }

    public func remove(patch: String?, championKey: String?) throws -> Bool {
        guard let patch = patch.flatMap(Self.family) else { return false }
        try save(snapshots.filter { $0.patch != patch || $0.championKey != championKey })
        return true
    }

    /// A copied source patch, or one explicitly supplied from the site's filter, is required.
    @discardableResult public func importTable(text: String, patch: String, championKey: String?, catalog: MayhemCatalog,
                                        aliases: ARAMTierAliases = .init()) throws -> Int {
        guard let active = catalog.patch.flatMap(Self.family), !catalog.augments.isEmpty else {
            throw ReportError("Wait for the patch catalog to load.")
        }
        guard Self.patchMatches(patch, active: active) else {
            throw ReportError("Enter the report’s single patch. The loaded catalog is \(active).")
        }
        let champion = championKey.map(MayhemCatalogDecoder.normalizeChampionKey)
        if let champion, catalog.champions[champion] == nil { throw ReportError("Choose a champion in this patch.") }
        guard !text.isEmpty, text.utf8.count <= 512_000 else { throw ReportError("Paste a tier table under 512 KB.") }
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let first = lines.first, lines.count <= 2_000 else { throw ReportError("Paste the augment tier rows.") }
        func cells(_ line: String) -> [String] {
            line.components(separatedBy: "\t").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        let headings = cells(first).map(Self.key)
        func column(_ options: [String]) -> Int? { headings.firstIndex { options.contains($0) } }
        let nameCol = column(["augment","augmentname","증강","증강명","증강체","증강체명","이름","name"])
        let idCol = column(["riotaugmentid","riotid","라이엇증강id"])
        let gradeCol = column(["tier","grade","티어","등급","증강티어"])
        let countCol = column(["games","samples","samplecount","gamesplayed","판수","게임수","표본","표본수","경기수"])
        let champCol = column(["champion","championname","championkey","챔피언","챔피언명"])
        let patchCol = column(["patch","patchversion","패치","버전","패치버전"])
        let hasHeader = nameCol != nil || idCol != nil || gradeCol != nil
        if hasHeader && (gradeCol == nil || (nameCol == nil && idCol == nil)) {
            throw ReportError("Include the augment name and its printed tier (티어). Champion and item tier tables cannot be imported.")
        }
        var names: [String: Set<Int>] = [:]
        for (id, augment) in catalog.augments {
            for name in [augment.name, aliases.augments[id]].compactMap({ $0 }) where !name.isEmpty {
                names[Self.key(name), default: []].insert(id)
            }
        }
        var dataRows = hasHeader ? Array(lines.dropFirst()) : lines
        // Some browser selections place each cell on its own line.
        if !hasHeader, dataRows.count.isMultiple(of: 2), !dataRows.contains(where: { $0.contains("\t") }),
           stride(from: 1, to: dataRows.count, by: 2).allSatisfy({ Self.grades.contains(dataRows[$0].uppercased()) }) {
            dataRows = stride(from: 0, to: dataRows.count, by: 2).map { dataRows[$0] + "\t" + dataRows[$0 + 1] }
        }
        var entries: [Int: Entry] = [:]
        for (offset, line) in dataRows.enumerated() {
            var columns = cells(line)
            if !hasHeader && columns.count == 1, let space = line.lastIndex(where: { $0.isWhitespace }) {
                columns = [String(line[..<space]), String(line[line.index(after: space)...])]
            }
            func value(_ index: Int?) -> String? {
                index.flatMap { columns.indices.contains($0) ? columns[$0] : nil }
            }
            let lineNumber = offset + (hasHeader ? 2 : 1)
            guard (hasHeader || columns.count == 2),
                  let grade = value(gradeCol ?? 1)?.uppercased(), Self.grades.contains(grade) else {
                throw ReportError("Row \(lineNumber) needs a printed S, A, B, C, or D tier.")
            }
            if patchCol != nil, !Self.patchMatches(value(patchCol) ?? "", active: active) {
                throw ReportError("Row \(lineNumber) has a different or missing patch.")
            }
            if champCol != nil {
                let cell = Self.key(value(champCol) ?? "")
                let accepted = champion.flatMap { key in catalog.champions[key].map { [key, $0.name, aliases.champions[key] ?? ""].map(Self.key) } }
                if cell.isEmpty || !(accepted ?? ["all","overall","allchampions","전체","전체챔피언"]).contains(cell) {
                    throw ReportError("Row \(lineNumber) does not match the selected champion scope.")
                }
            }
            var id = value(idCol).flatMap(Int.init)
            if idCol != nil, id.flatMap({ catalog.augments[$0] }) == nil { throw ReportError("Unknown Riot ID in row \(lineNumber).") }
            if nameCol != nil || !hasHeader {
                let label = value(nameCol ?? 0) ?? ""
                guard let matches = names[Self.key(label)], matches.count == 1,
                      let found = matches.first, id == nil || id == found else {
                    throw ReportError("Unrecognized or ambiguous augment in row \(lineNumber): \(label.prefix(45)).")
                }
                id = found
            }
            guard let id, let item = catalog.augments[id], entries[id] == nil else { throw ReportError("Duplicate or missing augment in row \(lineNumber).") }
            var samples: Int?
            if let raw = value(countCol), !["", "-", "—"].contains(raw) {
                let trimmed = raw.replacingOccurrences(of: #"(?:\s*(?:판|게임|경기))$"#, with: "", options: .regularExpression)
                guard trimmed.range(of: #"^(?:[0-9]{1,9}|[0-9]{1,3}(?:,[0-9]{3}){1,2})$"#, options: .regularExpression) != nil,
                      let count = Int(trimmed.replacingOccurrences(of: ",", with: "")), count > 0 else {
                    throw ReportError("Invalid sample count in row \(lineNumber).")
                }
                samples = count
            }
            entries[id] = Entry(name: item.name, grade: grade, sampleCount: samples)
        }
        guard !entries.isEmpty else { throw ReportError("The table has no augment rows.") }
        let old = snapshots.filter { $0.patch != active || $0.championKey != champion }
        try save(old + [Snapshot(patch: active, championKey: champion, importedAt: Date(), patchInTable: patchCol != nil,
                                 scopeInTable: champCol != nil, entries: entries)])
        return entries.count
    }

    private func save(_ snapshots: [Snapshot]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bytes = try JSONEncoder().encode(snapshots)
        guard bytes.count <= 8_000_000 else { throw ReportError("The saved report library is full.") }
        try bytes.write(to: fileURL, options: .atomic)
        self.snapshots = snapshots
    }

    private static func family(_ patch: String) -> String? {
        let clean = patch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.range(of: #"^[0-9]{1,3}\.[0-9]{1,3}(?:\.[0-9]{1,3})?$"#, options: .regularExpression) != nil else { return nil }
        return clean.split(separator: ".").prefix(2).joined(separator: ".")
    }
    private static func patchMatches(_ patch: String, active: String) -> Bool {
        guard let label = family(patch) else { return false }
        if label == active { return true }
        // Riot's 2025 and 2026 season labels use 25.x and 26.x, Data Dragon uses 15.x and 16.x.
        let a = active.split(separator: "."), b = label.split(separator: ".")
        return a[1] == b[1] && ((a[0] == "15" && b[0] == "25") || (a[0] == "16" && b[0] == "26"))
    }
    private static func key(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased().filter { !$0.isWhitespace }
    }
    public struct ReportError: LocalizedError {
        public let message: String
        init(_ message: String) { self.message = message }
        public var errorDescription: String? { message }
    }
}

public struct ARAMTierAliases: Sendable {
    public var augments: [Int: String] = [:]
    public var champions: [String: String] = [:]
    public init(augments: [Int: String] = [:], champions: [String: String] = [:]) {
        self.augments = augments
        self.champions = champions
    }
}
