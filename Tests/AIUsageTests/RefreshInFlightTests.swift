import Foundation
import Testing

@testable import AIUsage

@MainActor
@Suite("Refresh in flight")
struct RefreshInFlightTests {
    private func store(
        _ providers: [any UsageProvider],
        installed: Set<ProviderID>,
        tracked: Set<ProviderID>
    ) -> UsageStore {
        UsageStore(
            providers: providers,
            availabilityChecker: FixedProviderAvailabilityChecker(installed: installed),
            trackedProviderIDs: tracked
        )
    }

    private func wait(for condition: @MainActor () async -> Bool) async {
        for _ in 0..<300 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func aManualRefreshJoinsAReadAlreadyWaitingOnAPrompt() async throws {
        let waiting = StallingProvider(id: .claude)
        let store = store([waiting], installed: [.claude], tracked: [.claude])
        store.start()
        await wait { await waiting.startCount() == 1 }

        store.refreshNow()
        try await Task.sleep(for: .milliseconds(200))

        // A second read would stack a second Keychain prompt on the first.
        #expect(await waiting.startCount() == 1)
        store.stop()
    }

    @Test func aCancelledRefreshLeavesNoCardSpinning() async throws {
        let waiting = StallingProvider(id: .claude)
        let other = CountingProvider(
            id: .codex,
            result: .failure(ProviderFailure(.transient, "Offline"))
        )
        let store = store([waiting, other], installed: [.claude, .codex], tracked: [.claude])
        store.start()
        await wait { store.states[.claude]?.isRefreshing == true }

        store.setTrackedProviders([.claude, .codex])
        await wait { await other.fetchCallCount() == 1 }

        #expect(store.states[.claude]?.isRefreshing == false)
        store.stop()
    }

    @Test func aFailedKeychainReadDoesNotAskTheSameItemAgain() {
        let service = "Claude Code-credentials"
        let keychain = MemoryKeychain(
            generic: [service: "{}"],
            failingCurrentUserReads: true
        )
        let auth = ClaudeAuthStore(
            environment: MockEnvironment(),
            files: MemoryFiles(),
            keychain: keychain,
            dateProvider: SystemDateProvider()
        )

        _ = auth.loadCandidates()

        // The legacy read would wait out a second prompt for the same item.
        #expect(keychain.servicesRead() == [service])
    }
}
