import Foundation
import Testing
@testable import Aegis

struct MayhemCadenceTests {
    @Test func liveClientAndOverlayShareOneClock() {
        #expect(MayhemCadence.livePollNanoseconds == 750_000_000)
        #expect(MayhemCadence.overlayInterval == 0.75)
        #expect(MayhemCadence.backgroundPollNanoseconds == 1_000_000_000)
        #expect(MayhemCadence.idleCaptureNanoseconds == 900_000_000)
    }

    @MainActor @Test func captureSlowsAsSoonAsTheLastChoiceDisappears() {
        let unused = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MayhemLiveStore(tierReports: ARAMTierReports(fileURL: unused))
        func delay() -> Duration { MayhemCadence.captureDelay(pickerVisible: store.pickerVisible) }

        #expect(delay() == .milliseconds(900))
        store.picker.lastChoiceVisible = true
        #expect(delay() == .milliseconds(200))
        store.picker.anvilVisible = true
        store.picker.lastChoiceVisible = false
        #expect(delay() == .milliseconds(200))
        store.picker.anvilVisible = false
        #expect(delay() == .milliseconds(900))
    }
}
