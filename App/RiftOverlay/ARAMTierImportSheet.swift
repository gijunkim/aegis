import SwiftUI
import MayhemDomainCore
import MayhemLiveCore

struct ARAMTierImportSheet: View {
    @ObservedObject var reports: ARAMTierReports
    let catalog: MayhemCatalog
    let championKey: String?
    @Environment(\.dismiss) private var dismiss
    @State private var scope = ""
    @State private var patch = ""
    @State private var table = ""
    @State private var aliases = ARAMTierAliases()
    @State private var message = ""
    @State private var importing = false
    @State private var aliasPatch: String?

    private var selectedChampion: String? { scope.isEmpty ? nil : scope }
    private var count: Int { reports.savedCount(patch: catalog.patch, championKey: selectedChampion) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("ARAM Mayhem tiers").font(.headline)
                Spacer()
                Link("Daily report", destination: ARAMTierReports.reportURL)
                Link("Augment tiers", destination: ARAMTierReports.tierURL)
            }
            if let summary = reports.publisherSummary(catalog: catalog) {
                Text("Installed report · " + summary).font(.callout).foregroundStyle(.secondary)
            }
            Text("Copy the augment name and tier columns from a single Mayhem patch. Choose the same champion filter as the report.").font(.callout)
            HStack {
                Picker("Report scope", selection: $scope) {
                    Text("All champions").tag("")
                    ForEach(catalog.champions.keys.sorted(), id: \.self) { key in
                        Text(catalog.champions[key]?.name ?? key).tag(key)
                    }
                }
                TextField("Report patch", text: $patch, prompt: Text(catalog.patch.map { String($0.split(separator: ".").prefix(2).joined(separator: ".")) } ?? "16.23"))
                    .frame(width: 135)
            }
            .disabled(importing)
            Text("Enter the patch shown on the site. A report labeled “recent patches” needs a single-patch filter.").font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $table).font(.system(.body, design: .monospaced)).frame(minHeight: 100)
                .disabled(importing).border(.secondary.opacity(0.4)).accessibilityLabel("Copied Korean or English augment tier table")
            Text("Paste two columns, or include headers such as 증강, 티어, 판수. Import replaces the saved table for this patch and scope.")
                .font(.caption).foregroundStyle(.secondary)
            if !message.isEmpty { Text(message).font(.callout).accessibilityLabel(message) }
            HStack {
                if count > 0 {
                    Text("\(count) saved").foregroundStyle(.secondary)
                    Button("Remove table") {
                        do { try reports.remove(patch: catalog.patch, championKey: selectedChampion); message = "Saved table removed." }
                        catch { message = error.localizedDescription }
                    }
                }
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).disabled(importing)
                Button(importing ? "Importing…" : "Import tiers") {
                    Task { @MainActor in
                        guard !importing else { return }
                        importing = true
                        defer { importing = false }
                        var languageUnavailable = false
                        do {
                            // English-only tables work offline. A Korean name requires matching game localization.
                            if table.range(of: #"[가-힣]"#, options: .regularExpression) != nil, let version = catalog.patch,
                               aliasPatch != version {
                                do { aliases = try await ARAMTierAliases.korean(patch: version); aliasPatch = version }
                                catch { aliases = .init(); aliasPatch = nil; languageUnavailable = true }
                            }
                            let n = try reports.importTable(text: table, patch: patch, championKey: selectedChampion, catalog: catalog, aliases: aliases)
                            message = "Imported \(n) augment tiers."
                        } catch {
                            message = error.localizedDescription + (languageUnavailable ? " Korean game names could not be loaded. Retry or paste English names." : "")
                        }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(importing || table.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || patch.isEmpty || catalog.augments.isEmpty)
            }
        }
        .padding(20).frame(minWidth: 550, minHeight: 355)
        .onAppear { if let championKey, catalog.champions[championKey] != nil { scope = championKey } }
    }
}
