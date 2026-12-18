import Foundation
import MayhemDomainCore

extension MayhemLiveStore {
    func endMatchLog(allowNetwork: Bool = true) {
        guard !isPreview, journal.loggingMatch else { return }
        sessionLogger.log("match_end", fields: ["champion": context?.championKey ?? matchState.lastChampion,
                                               "lastGameTime": context?.gameTime ?? matchState.lastGameTime,
                                               "heldNames": heldIDs.map(augmentName)])
        journal.loggingMatch = false
        guard let archive = debriefArchive else { sessionLogger.endSession(); return }
        let closed = AsyncStream<URL> { continuation in
            sessionLogger.endSession { file in
                if let file { continuation.yield(file) }
                continuation.finish()
            }
        }
        let catalog = data.catalog
        let model = selectedModel
        let connected = allowNetwork && automaticDebrief && account?.planUsageEnabled == true &&
            models.contains { $0.id == model } && !connecting
        let request = postRequest
        debriefTask = Task { [weak self] in
            // Closing is FIFO with all submitted observations. Save the
            // deterministic review before any network or account work.
            let reader = Task.detached(priority: .utility) { () -> MayhemPostGame? in
                for await file in closed { return MayhemMatchReviewReader.postGame(file: file, catalog: catalog) }
                return nil
            }
            guard var record = await reader.value else { self?.debriefSaveFailed = true; return }
            let saved = await archive.save(record)
            self?.debriefSaveFailed = !saved
            self?.debriefRevision += 1
            guard saved, connected, !Task.isCancelled, self?.automaticDebrief == true,
                  self?.isLive == false, self?.selectedModel == model,
                  record.options.joined().contains(where: { !$0.event.missing }) else { return }
            do {
                let selected = try await request(record.input, model)
                guard !Task.isCancelled, self?.isLive == false, self?.automaticDebrief == true,
                      self?.selectedModel == model, selected.matches(record.input) else { return }
                record.selection = selected
                if await archive.save(record) { self?.debriefRevision += 1 }
                else { self?.debriefSaveFailed = true }
            } catch {
                // The local version is already available. Never surface a
                // post-game request failure in the next game's HUD.
            }
        }
    }
}
