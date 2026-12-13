import Foundation
import Testing
@testable import AIUsage

@Suite struct UsageHealthTests {
    @Test func boundaries() {
        #expect(UsageHealth(remainingPercent: 0) == .critical)
        #expect(UsageHealth(remainingPercent: 15) == .critical)
        #expect(UsageHealth(remainingPercent: 15.01) == .low)
        #expect(UsageHealth(remainingPercent: 40) == .low)
        #expect(UsageHealth(remainingPercent: 40.01) == .healthy)
        #expect(UsageHealth(remainingPercent: 100) == .healthy)
    }

    @Test func unknownNeverHealthy() {
        #expect(UsageHealth(remainingPercent: nil) == .unknown)
        #expect(UsageHealth(remainingPercent: .nan) == .unknown)
    }

    @Test func clampsOutOfRange() {
        #expect(UsageHealth(remainingPercent: -5) == .critical)
        #expect(UsageHealth(remainingPercent: 120) == .healthy)
        #expect(UsageHealth(remainingPercent: -.infinity) == .critical)
        #expect(UsageHealth(remainingPercent: .infinity) == .healthy)
    }

    @Test func worstPicksMostSevere() {
        #expect(UsageHealth.worst([]) == .unknown)
        #expect(UsageHealth.worst([.unknown]) == .unknown)
        // Unknown never hides a reading we do have.
        #expect(UsageHealth.worst([.unknown, .healthy]) == .healthy)
        #expect(UsageHealth.worst([.healthy, .low, .unknown]) == .low)
        #expect(UsageHealth.worst([.low, .critical, .healthy]) == .critical)
        #expect(UsageHealth.worst([.critical, .unknown]) == .critical)
    }

    /// The card's tint and each tile's number come from the same cut-offs:
    /// a tile turns orange at 60 percent used and red at 85.
    @Test func agreesWithTheQuotaTileCutOffs() {
        #expect(UsageHealth(remainingPercent: 100 - 85) == .critical)
        #expect(UsageHealth(remainingPercent: 100 - 84.9) == .low)
        #expect(UsageHealth(remainingPercent: 100 - 60) == .low)
        #expect(UsageHealth(remainingPercent: 100 - 59.9) == .healthy)
    }

    @Test func windowsRollUpToTheMostSevere() {
        func window(used: Double) -> QuotaWindow {
            QuotaWindow(kind: .session, usedPercent: used, resetsAt: nil)
        }
        #expect(UsageHealth(windows: []) == .unknown)
        #expect(UsageHealth(windows: [window(used: 10), window(used: 90)]) == .critical)
        #expect(UsageHealth(windows: [window(used: 10), window(used: 70)]) == .low)
        #expect(UsageHealth(windows: [window(used: 10), window(used: 20)]) == .healthy)
        #expect(UsageHealth(windows: [window(used: .nan)]) == .unknown)
    }

    @Test func aCardTakesItsHealthFromItsSnapshot() {
        var state = ProviderState(provider: .claude)
        #expect(state.usageHealth == .unknown)
        state.snapshot = ProviderSnapshot(
            provider: .claude,
            planName: "Pro",
            windows: [
                QuotaWindow(kind: .session, usedPercent: 20, resetsAt: nil),
                QuotaWindow(kind: .weekly, usedPercent: 90, resetsAt: nil)
            ],
            fetchedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        #expect(state.usageHealth == .critical)
        // A refresh that fails keeps the last reading, and its tint with it.
        state.failure = ProviderFailure(.transient, "Offline")
        #expect(state.usageHealth == .critical)
    }
}
