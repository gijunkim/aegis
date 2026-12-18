import Foundation
import Testing
@testable import MayhemLiveCore

struct MayhemStringTableTests {
    // Reference from python-xxhash 3.6.0, seed 0, low 38 bits.
    @Test func referenceVectorsCoverEveryShortHashLengthBranch() {
        let vectors = [
            1: "{2480b2cd11}", 2: "{2cf0841ebd}", 3: "{24d617a183}", 4: "{28799dd0cc}",
            8: "{3c9cb0bc97}", 9: "{08882c63a9}", 16: "{0d7f0d9edf}", 17: "{2b7d2f5a11}",
            32: "{38cf63407f}", 33: "{286ad45e97}", 64: "{36acf81244}", 65: "{2bcf1929f2}",
            96: "{10472180e4}", 97: "{0d5d7b01b2}", 128: "{03f6cddd17}"
        ]
        for (length, expected) in vectors {
            #expect(MayhemStringTable.hashedKey(String(repeating: "x", count: length)) == expected)
        }
        #expect(MayhemStringTable.hashedKey("미드") == "{197fa53a2d}")
        #expect(MayhemStringTable.hashedKey("") == nil)
        #expect(MayhemStringTable.hashedKey(String(repeating: "x", count: 129)) == nil)
    }

    @Test func currentPatchNamesAndTooltipsResolveToTheirPublishedKeys() {
        let pairs = [
            "Kiwi_ARAM_SlimeTime_Name": "{00b6c9ab3d}", "Kiwi_ARAM_SlimeTime_Tooltip": "{3b8bb4a4b5}",
            "Kiwi_ARAM_SlimeTime_Summary": "{292ef9cf46}", "MysticGuard_Name": "{34c38a8646}",
            "MysticGuard_Tooltip": "{3f161d657f}", "MysticGuard_Description": "{0dbfc04aba}",
            "SteadfastPresence_Name": "{1c161f6fd1}", "SteadfastPresence_Tooltip": "{107c7e3ad4}",
            "SteadfastPresence_Description": "{0772ce0c1a}", "Fortified_Name": "{37e9a81d30}",
            "Fortified_Tooltip": "{0821504773}", "Fortified_Description": "{339cd63df0}",
            "Kiwi_ARAM_ADAPt_Tooltip": "{2dbacbfd9e}", "Kiwi_OKBoomerang_Summary": "{2895aba942}"
        ]
        let table = MayhemStringTable(entries: Dictionary(uniqueKeysWithValues: pairs.map { ($0.value, $0.key) }))
        for key in pairs.keys { #expect(table[key] == key) }
        #expect(table["unpublished source key"] == nil)
        let named = MayhemStringTable(entries: ["fortified_name": "Named entry", "{37e9a81d30}": "Hashed entry"])
        #expect(named["Fortified_Name"] == "Named entry")
    }

    @Test func decoderResolvesTopLevelAndNestedReferencesFromTheSameTable() throws {
        let game: [String: Any] = [
            "pool": ["AugmentList": ["augment"]],
            "augment": ["__type": "AugmentData", "AugmentPlatformId": 3265, "NameTra": "Fortified_Name",
                        "AugmentTooltipTra": "Fortified_Tooltip"]
        ]
        let entries = ["{37e9a81d30}": "Fortified", "{0821504773}": "{{Nested_Test_Key}}",
                       "{173f5f2e5f}": "Gain armor."]
        let augments = try MayhemCatalogDecoder.kiwiAugments(gameData: JSONSerialization.data(withJSONObject: game),
            strings: JSONSerialization.data(withJSONObject: ["entries": entries]))
        #expect(augments[3265]?.name == "Fortified")
        #expect(augments[3265]?.effect == "Gain armor.")
    }
}
