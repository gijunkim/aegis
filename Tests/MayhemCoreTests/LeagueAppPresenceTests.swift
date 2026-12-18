import Foundation
import Testing
@testable import MayhemCore

struct LeagueAppPresenceTests {
    @Test func testRecognizesKnownGameAndClientIdentitiesWithoutBlockingUnrelatedApps() {
        #expect(LeagueAppPresence.matches(bundleID: "com.riotgames.LeagueofLegends.GameClient", name: nil, executableName: nil))
        #expect(LeagueAppPresence.matches(bundleID: nil, name: "League of Legends", executableName: nil))
        #expect(LeagueAppPresence.matches(bundleID: nil, name: nil, executableName: "LeagueClientUx"))
        #expect(!(LeagueAppPresence.matches(bundleID: "local.mayhem.coachlab", name: "Mayhem Coach Lab", executableName: "MayhemCoach")))
        #expect(!(LeagueAppPresence.matches(bundleID: nil, name: nil, executableName: nil)))
    }
}
