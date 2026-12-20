import Foundation
import Accelerate
import CoreGraphics
import ImageIO
import Vision
import RiftCore
import MayhemLiveCore

final class MayhemIconRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

/// Passive local image recognition. Only static public icon artwork is downloaded.
/// Captured game pixels remain in this actor and are neither persisted nor sent over the network.
actor MayhemHeldAugmentDetector {
    struct Template: Sendable {
        let ids: [Int]
        let values: [Float]
        let silhouette: MayhemGlyphSilhouette?

        init(ids: [Int], values: [Float]) {
            self.ids = Set(ids).sorted()
            self.values = values
            silhouette = MayhemGlyphSilhouette(values: values)
        }
    }

    /// Immutable, copy-on-write view of the same loaded catalog as the self HUD.
    /// The Tab probe never owns a downloader and never initiates a fetch.
    func sharedTemplates() -> [Template] { templates }
    private var templates: [Template] = []
    private var catalogSignature = ""
    private var loadingTask: Task<Void, Never>?
    private var loadStatus = "Loading selected-augment icon artwork"
    private var ready = false
    private var failedAt = Date.distantPast
    private var lastProbe = Date.distantPast

    /// Supplying decoded public artwork also permits deterministic offline image validation.
    init(iconArtwork: [(ids: [Int], image: CGImage)] = []) {
        templates = iconArtwork.compactMap { entry in
            guard let values = Self.glyph(image: entry.image, useAlpha: true) else { return nil }
            return Template(ids: entry.ids, values: values)
        }
    }

    func scan(image: CGImage, icons: [MayhemAugmentIcon], names: [Int: String], epoch: UUID, choiceVisible: Bool,
              skillLines: [RecognizedLine] = [], cursor: CGPoint? = nil, capturedAt: Date = Date()) async -> MayhemHeldPanelObservation? {
        configure(icons: icons)
        func absent(_ status: String) -> MayhemHeldPanelObservation {
            MayhemHeldPanelObservation(epoch: epoch, capturedAt: capturedAt, choiceVisible: choiceVisible, status: status)
        }
        guard !icons.isEmpty else { return absent("Selected-augment artwork unavailable") }
        guard ready else { return absent(loadStatus) }
        guard !choiceVisible else { return absent("Offered cards are separate from selected augments") }
        guard capturedAt.timeIntervalSince(lastProbe) >= 0.45 else { return nil }
        lastProbe = capturedAt
        return autoreleasepool {
            var diagnostics = MayhemHUDKeyDiagnostics()
            let keys = Self.hudKeys(image: image, skillLines: skillLines, diagnostics: &diagnostics)
            var observation = inspect(image: image, keys: keys, names: names, cursor: cursor, epoch: epoch, capturedAt: capturedAt)
            if !observation.selfPanelLocated { observation.hudKeyDiag = diagnostics }
            return observation
        }
    }

    private func configure(icons: [MayhemAugmentIcon]) {
        let signature = icons.sorted { $0.id < $1.id }.map { "\($0.id):\($0.url.absoluteString)" }.joined(separator: "|")
        guard signature != catalogSignature || (!ready && loadingTask == nil && Date().timeIntervalSince(failedAt) > 60) else { return }
        loadingTask?.cancel(); templates = []; ready = false; lastProbe = .distantPast
        catalogSignature = signature
        guard !icons.isEmpty, icons.count <= 500 else { loadStatus = "Selected-augment icon catalog unavailable"; return }
        loadStatus = "Loading public selected-augment icons…"
        let groups = Dictionary(grouping: icons, by: \.url)
        loadingTask = Task { [weak self] in
            let result = await Self.load(groups: groups)
            guard let self, !Task.isCancelled else { return }
            await self.finishLoad(result, expected: groups.count, signature: signature)
        }
    }

    private func finishLoad(_ result: [Template], expected: Int, signature: String) {
        guard signature == catalogSignature else { return }
        loadingTask = nil
        guard result.count >= max(1, Int(Double(expected) * 0.85)) else {
            templates = []; ready = false; failedAt = Date()
            loadStatus = "Selected-augment detection waiting for icon artwork (\(result.count)/\(expected))"
            return
        }
        templates = result.sorted { $0.ids.lexicographicallyPrecedes($1.ids) }
        ready = true
        loadStatus = "Waiting for visible selected augment icons"
    }

    private nonisolated static func load(groups: [URL: [MayhemAugmentIcon]]) async -> [Template] {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8; config.timeoutIntervalForResource = 12
        config.httpCookieStorage = nil; config.urlCredentialStorage = nil; config.urlCache = nil
        let delegate = MayhemIconRedirectGuard()
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let entries = groups.sorted { $0.key.absoluteString < $1.key.absoluteString }
        return await withTaskGroup(of: Template?.self) { group in
            var next = 0
            func enqueue(_ entry: (key: URL, value: [MayhemAugmentIcon])) {
                group.addTask {
                    guard !Task.isCancelled, validIconURL(entry.key) else { return nil }
                    var request = URLRequest(url: entry.key)
                    request.setValue("Mozilla/5.0 Aegis", forHTTPHeaderField: "User-Agent")
                    for attempt in 0...1 {
                        do {
                            let (data, response) = try await session.data(for: request)
                            if let http = response as? HTTPURLResponse,
                               [408, 429].contains(http.statusCode) || (500...599).contains(http.statusCode) {
                                throw URLError(.resourceUnavailable)
                            }
                            guard !Task.isCancelled, let http = response as? HTTPURLResponse, http.statusCode == 200,
                                  http.url == entry.key, data.count <= 256 * 1_024 else { return nil }
                            let values: [Float]? = autoreleasepool {
                                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                                      (16...256).contains(image.width), (16...256).contains(image.height) else { return nil }
                                return glyph(image: image, useAlpha: true)
                            }
                            guard let values else { return nil }
                            let ids = entry.value.flatMap { [$0.id] + $0.sharedIconIDs }
                            return Template(ids: ids, values: values)
                        } catch {
                            guard attempt == 0, !Task.isCancelled else { return nil }
                            do { try await Task.sleep(for: .milliseconds(300)) } catch { return nil }
                        }
                    }
                    return nil
                }
            }
            for _ in 0..<min(4, entries.count) { enqueue(entries[next]); next += 1 }
            var loaded: [Template] = []
            for await value in group {
                if let value { loaded.append(value) }
                if Task.isCancelled { group.cancelAll(); break }
                if next < entries.count { enqueue(entries[next]); next += 1 }
            }
            return loaded
        }
    }

    nonisolated static func validIconURL(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "raw.communitydragon.org" && url.port == nil &&
        url.user == nil && url.password == nil && url.query == nil && url.fragment == nil &&
        url.path.range(of: #"^/\d{1,3}\.\d{1,3}/game/assets/(?:ux/|maps/particles/kiwi/)[a-z0-9_/-]+\.png$"#, options: .regularExpression) != nil
    }

    /// The live overlay disables skill prompts. Fall back to the same
    /// cropped key OCR even when that separate UI feature is disabled.
    nonisolated static func hudKeys(image: CGImage, skillLines: [RecognizedLine],
                                    diagnostics: inout MayhemHUDKeyDiagnostics) -> [MayhemHUDKey] {
        let labels = MayhemHUDKeyLocator.locate(in: image, diagnostics: &diagnostics)
        if !labels.isEmpty { return labels }
        let lines = skillLines.isEmpty ? (try? GameFrameRecognition.skillLines(image: image)) ?? [] : skillLines
        let keys = lines.compactMap { line -> MayhemHUDKey? in
            guard line.confidence >= 0.65, ["Q", "W", "E", "R"].contains(line.text) else { return nil }
            return .init(key: line.text, x: line.x, y: line.y)
        }
        diagnostics.ocr = keys.count
        return keys
    }

    func inspect(image: CGImage, keys: [MayhemHUDKey], names: [Int: String], cursor: CGPoint?, epoch: UUID, capturedAt: Date) -> MayhemHeldPanelObservation {
        let slots = MayhemSelfHUDLayout.slots(keys: keys, aspect: Double(image.width) / Double(image.height))
        guard slots.count == 5 else {
            return MayhemHeldPanelObservation(epoch: epoch, capturedAt: capturedAt,
                status: "Selected augment HUD not located; standard Q/W/E/R labels must be visible")
        }
        var observations = slots.map { matchSlot(image: image, slot: $0) }
        // The stats tab uses this same area. Reject the entire proposed panel if any cell
        // is neither a dark empty cell nor recognizable augment artwork, including generic artwork.
        let panel = observations.contains { !$0.candidateIDs.isEmpty && $0.confidence >= 0.92 } &&
            observations.allSatisfy { $0.isEmpty || ($0.confidence >= 0.92 && !$0.candidateIDs.isEmpty) }
        if panel, let cursor, let slot = slots.first(where: {
            abs(cursor.x - $0.x) < $0.width * 0.45 && abs(cursor.y - $0.y) < $0.height * 0.45
        }), observations[slot.index].candidateIDs.count > 1,
           let id = try? Self.tooltipIdentity(image: image, slot: slot, names: names,
                                              candidates: observations[slot.index].candidateIDs) {
            let prior = observations[slot.index]
            observations[slot.index] = MayhemHeldSlotEvidence(slot: slot.index, candidateIDs: [id],
                confidence: prior.confidence, margin: max(0.10, prior.margin))
        }
        return MayhemHeldPanelObservation(epoch: epoch, capturedAt: capturedAt, selfPanelLocated: panel,
            slots: observations, status: panel ? "Checking selected augment HUD icons" :
                "Selected augment panel hidden or unreadable; existing confirmed picks retained")
    }

    private func matchSlot(image: CGImage, slot: MayhemHUDSlot) -> MayhemHeldSlotEvidence {
        let width = Double(image.width), height = Double(image.height)
        func crop(_ multiplier: Double, _ dx: Double, _ dy: Double) -> CGImage? {
            let side = slot.width * width * multiplier
            let rect = CGRect(x: slot.x * width - side / 2 + dx, y: (1 - slot.y) * height - side / 2 + dy,
                              width: side, height: side).integral
            guard rect.minX >= 0, rect.minY >= 0, rect.maxX <= width, rect.maxY <= height else { return nil }
            return image.cropping(to: rect)
        }
        guard let center = crop(1, 0, 0), let pixels = Self.rgba(image: center) else { return MayhemHeldSlotEvidence(slot: slot.index) }
        let luminance = stride(from: 0, to: pixels.count, by: 4).map { i in
            (Double(pixels[i]) + Double(pixels[i + 1]) + Double(pixels[i + 2])) / (3 * 255)
        }.sorted()
        if let maximum = luminance.last, maximum < 0.13, luminance[Int(Double(luminance.count - 1) * 0.95)] < 0.075 {
            return MayhemHeldSlotEvidence(slot: slot.index, confidence: 0.99, isEmpty: true)
        }
        var scores = Array(repeating: Float(-1), count: templates.count)
        let offset = max(1, slot.width * width * 0.045)
        for multiplier in [0.88, 1.0, 1.12] {
            for dx in [-offset, 0, offset] {
                for dy in [-offset, 0, offset] {
                    guard let sample = crop(multiplier, dx, dy), let values = Self.glyph(image: sample, useAlpha: false) else { continue }
                    for i in templates.indices {
                        let score = vDSP.dot(values, templates[i].values)
                        scores[i] = max(scores[i], score)
                    }
                }
            }
        }
        let order = scores.indices.sorted { scores[$0] > scores[$1] }
        guard let first = order.first else { return MayhemHeldSlotEvidence(slot: slot.index) }
        let best = Double(scores[first]), second = order.count > 1 ? Double(scores[order[1]]) : 0
        let contenders = order.filter { Double(scores[$0]) >= best - 0.08 }.flatMap { templates[$0].ids }
        return MayhemHeldSlotEvidence(slot: slot.index, candidateIDs: contenders.sorted(), confidence: best, margin: best - second)
    }

    /// A tooltip is accepted only while the real pointer remains inside a verified SELF icon cell.
    /// No pointer movement is generated. Exact unique title matching can resolve shared artwork.
    private nonisolated static func tooltipIdentity(image: CGImage, slot: MayhemHUDSlot, names: [Int: String], candidates: [Int]) throws -> Int? {
        let width = Double(image.width), height = Double(image.height)
        let left = max(0, slot.x - 0.12), bottom = slot.y + slot.height * 0.7
        let top = min(0.48, bottom + 0.34)
        let rect = CGRect(x: left * width, y: (1 - top) * height,
                          width: min(0.48, 1 - left) * width, height: (top - bottom) * height).integral
        guard let crop = image.cropping(to: rect) else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate; request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false; request.minimumTextHeight = 0.02
        request.customWords = candidates.compactMap { names[$0] }
        try VNImageRequestHandler(cgImage: crop, options: [:]).perform([request])
        func normalized(_ value: String) -> String {
            MayhemAugmentSemantics.normalize(value.folding(options: [.caseInsensitive, .diacriticInsensitive],
                                                           locale: Locale(identifier: "en_US_POSIX")))
        }
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first }.filter { $0.confidence >= 0.80 }
        let matching = names.filter { _, name in lines.contains { normalized($0.string) == normalized(name) } }.map(\.key)
        guard matching.count == 1, let id = matching.first, candidates.contains(id) else { return nil }
        return id
    }

    private nonisolated static func rgba(image: CGImage) -> [UInt8]? {
        let size = 24
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        let rendered = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8,
                bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        return rendered ? bytes : nil
    }

    /// Mean-centered, unit-length luminance removes color tint and overall brightness.
    private nonisolated static func glyph(image: CGImage, useAlpha: Bool) -> [Float]? {
        guard let bytes = rgba(image: image) else { return nil }
        var values = stride(from: 0, to: bytes.count, by: 4).map { i -> Float in
            useAlpha ? Float(bytes[i + 3]) / 255 : Float(max(bytes[i], bytes[i + 1], bytes[i + 2])) / 255
        }
        let mean = values.reduce(0, +) / Float(values.count)
        var sum: Float = 0
        for i in values.indices { values[i] -= mean; sum += values[i] * values[i] }
        guard sum > 0.8 else { return nil }
        let length = sqrt(sum)
        for i in values.indices { values[i] /= length }
        return values
    }
}
