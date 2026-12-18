import Foundation
import Testing
@testable import Aegis

@MainActor struct OverlayPreferencesTests {
    @Test func overlaySettingsPersistAndClamp() throws {
        let suite = "aegis.overlay.prefs.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = MayhemLiveStore(defaults: defaults)
        #expect(first.overlayEnabled)
        #expect(first.showRecommendedItems)
        #expect(first.champSelectEnabled)
        #expect(first.overlayLeft)
        #expect(first.overlayOpacity == 0.94)
        #expect(first.overlayScale == 1.0)

        first.overlayEnabled = false
        first.showRecommendedItems = false
        first.champSelectEnabled = false
        first.overlayLeft = false
        first.overlayOpacity = 0.82
        first.overlayScale = 1.15

        let restored = MayhemLiveStore(defaults: defaults)
        #expect(!restored.overlayEnabled)
        #expect(!restored.showRecommendedItems)
        #expect(!restored.champSelectEnabled)
        #expect(!restored.overlayLeft)
        #expect(restored.overlayOpacity == 0.82)
        #expect(restored.overlayScale == 1.15)

        defaults.set(9.0, forKey: MayhemLiveStore.OverlayPreference.opacity)
        defaults.set(0.1, forKey: MayhemLiveStore.OverlayPreference.scale)
        let clamped = MayhemLiveStore(defaults: defaults)
        #expect(clamped.overlayOpacity == 1.0)
        #expect(clamped.overlayScale == 0.80)
    }
}
