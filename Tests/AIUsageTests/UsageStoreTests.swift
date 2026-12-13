import Foundation
import Testing
@testable import AIUsage

@MainActor
@Suite struct UsageStoreTests {
    @Test func transientFailureRetainsLastGoodAndMarksMetricStale() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let snapshot = ProviderSnapshot(
            provider: .claude,
            planName: "Pro",
            windows: [QuotaWindow(kind: .session, usedPercent: 72, resetsAt: nil)],
            fetchedAt: now
        )
        let claude = SequencedProvider(
            id: .claude,
            results: [
                .success(snapshot),
                .failure(ProviderFailure(.transient, "Offline"))
            ]
        )
        let store = UsageStore(
            providers: [claude],
            availabilityChecker: FixedProviderAvailabilityChecker(
                installed: [.claude]
            )
        )
        let item = MenuBarItemID(provider: .claude, metric: .session)

        await store.refresh()
        await store.refresh()

        #expect(store.states[.claude]?.snapshot == snapshot)
        #expect(store.states[.claude]?.isStale == true)
        #expect(store.menuBarReading(for: item) == MenuBarReading(
                provider: .claude,
                metric: .session,
                value: .percentage(72),
                displayMode: .used,
                isStale: true
            ))
    }

    @Test func menuBarReadingCarriesRiskFromSnapshot() async {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        func store(used: Double) -> UsageStore {
            let snapshot = ProviderSnapshot(
                provider: .claude,
                planName: "Pro",
                windows: [QuotaWindow(
                    kind: .session,
                    usedPercent: used,
                    resetsAt: t0.addingTimeInterval(5 * 3_600),
                    startsAt: t0
                )],
                fetchedAt: t0.addingTimeInterval(3_600)
            )
            return UsageStore(
                providers: [SequencedProvider(id: .claude, results: [.success(snapshot)])],
                availabilityChecker: FixedProviderAvailabilityChecker(installed: [.claude])
            )
        }
        let item = MenuBarItemID(provider: .claude, metric: .session)

        let fast = store(used: 40)
        await fast.refresh()
        #expect(fast.menuBarReading(for: item)?.isAtRisk == true)

        let slow = store(used: 10)
        await slow.refresh()
        #expect(slow.menuBarReading(for: item)?.isAtRisk == false)
    }

    @Test func authenticationFailureClearsLastGoodAndHidesUnavailableMetric() async {
        let snapshot = ProviderSnapshot(
            provider: .codex,
            planName: nil,
            windows: [QuotaWindow(kind: .session, usedPercent: 18, resetsAt: nil)],
            fetchedAt: Date()
        )
        let codex = SequencedProvider(
            id: .codex,
            results: [
                .success(snapshot),
                .failure(ProviderFailure(.authentication, "Logged out"))
            ]
        )
        let store = UsageStore(
            providers: [codex],
            availabilityChecker: FixedProviderAvailabilityChecker(
                installed: [.codex]
            )
        )
        let item = MenuBarItemID(provider: .codex, metric: .session)

        await store.refresh()
        await store.refresh()

        #expect(store.states[.codex]?.snapshot == nil)
        #expect(store.menuBarReading(for: item) == nil)
        #expect(store.availableMenuBarItems(for: .codex) == [])
    }

    @Test func menuBarReadingsUseExactMetricsInUserOrder() async {
        let claude = SequencedProvider(
            id: .claude,
            results: [.success(snapshot(
                provider: .claude,
                session: 20,
                weekly: 35
            ))]
        )
        let codex = SequencedProvider(
            id: .codex,
            results: [.success(snapshot(
                provider: .codex,
                session: 81,
                weekly: 42
            ))]
        )
        let store = UsageStore(
            providers: [claude, codex],
            availabilityChecker: FixedProviderAvailabilityChecker()
        )
        let items = [
            MenuBarItemID(provider: .codex, metric: .weekly),
            MenuBarItemID(provider: .claude, metric: .session),
            MenuBarItemID(provider: .claude, metric: .weekly)
        ]

        await store.refresh()

        let readings = store.menuBarReadings(for: items)
        #expect(readings.map(\.provider) == [.codex, .claude, .claude])
        #expect(readings.map(\.metric) == [.weekly, .session, .weekly])
        #expect(readings.map(\.value) == [.percentage(42), .percentage(20), .percentage(35)])

        let groups = store.menuBarProviderReadings(
            for: [
                MenuBarProviderConfiguration(
                    provider: .codex,
                    metrics: [.weekly]
                ),
                MenuBarProviderConfiguration(
                    provider: .claude,
                    metrics: [.session, .weekly]
                )
            ]
        )
        #expect(groups.map(\.provider) == [.codex, .claude])
        #expect(groups[0].readings.map(\.metric) == [.weekly])
        #expect(groups[1].readings.map(\.metric) == [.session, .weekly])
    }

    @Test func providerGroupFallsBackToDefaultMetricWhenSelectionIsMissing() async {
        // Some Claude accounts have no five-hour window: the API returns
        // `five_hour: null`, so a saved "session" selection yields nothing.
        let claude = SequencedProvider(
            id: .claude,
            results: [.success(ProviderSnapshot(
                provider: .claude,
                planName: "Max",
                windows: [
                    QuotaWindow(kind: .weekly, usedPercent: 1, resetsAt: nil),
                    QuotaWindow(kind: .fable, usedPercent: 0, resetsAt: nil)
                ],
                fetchedAt: Date()
            ))]
        )
        let store = UsageStore(
            providers: [claude],
            availabilityChecker: FixedProviderAvailabilityChecker(
                installed: [.claude]
            )
        )

        await store.refresh()

        let groups = store.menuBarProviderReadings(
            for: [MenuBarProviderConfiguration(
                provider: .claude,
                metrics: [.session]
            )]
        )
        #expect(groups.map(\.provider) == [.claude])
        #expect(groups[0].readings.map(\.metric) == [.weekly])
        #expect(groups[0].readings.map(\.value) == [.percentage(1)])
    }

    @Test func explicitWeeklyMetricNeverFallsBackToSession() async {
        let codex = SequencedProvider(
            id: .codex,
            results: [.success(ProviderSnapshot(
                provider: .codex,
                planName: "Pro",
                windows: [
                    QuotaWindow(
                        kind: .session,
                        usedPercent: 17,
                        resetsAt: nil
                    )
                ],
                fetchedAt: Date()
            ))]
        )
        let store = UsageStore(
            providers: [codex],
            availabilityChecker: FixedProviderAvailabilityChecker(
                installed: [.codex]
            )
        )
        let weekly = MenuBarItemID(provider: .codex, metric: .weekly)

        await store.refresh()

        #expect(store.menuBarReading(for: weekly) == nil)
        #expect(!store.isMenuBarItemAvailable(weekly))
    }

    @Test func availableMetricsComeOnlyFromTheLiveSnapshot() async {
        let snapshot = ProviderSnapshot(
            provider: .codex,
            planName: "Pro",
            windows: [
                QuotaWindow(
                    kind: .weekly,
                    usedPercent: 37,
                    resetsAt: nil
                ),
                QuotaWindow(
                    kind: .sparkSession,
                    usedPercent: 14,
                    resetsAt: nil
                ),
                QuotaWindow(
                    kind: .sparkWeekly,
                    usedPercent: 48,
                    resetsAt: nil
                )
            ],
            billingUsage: .flexCreditBalance(
                remainingCredits: 120,
                usdValue: 4.8
            ),
            fetchedAt: Date()
        )
        let store = UsageStore(
            providers: [
                SequencedProvider(id: .codex, results: [.success(snapshot)])
            ],
            availabilityChecker: FixedProviderAvailabilityChecker(
                installed: [.codex]
            )
        )

        await store.refresh()

        #expect(store.availableMenuBarItems(for: .codex) == [
                MenuBarItemID(provider: .codex, metric: .weekly),
                MenuBarItemID(provider: .codex, metric: .spark),
                MenuBarItemID(provider: .codex, metric: .sparkWeekly),
                MenuBarItemID(provider: .codex, metric: .credits)
            ])
        #expect(!store.isMenuBarItemAvailable(
            MenuBarItemID(provider: .codex, metric: .session)
        ))
        #expect(store.menuBarReading(
                for: MenuBarItemID(provider: .codex, metric: .credits)
            )?.value == .credits(remaining: 120, usdValue: 4.8))
    }

    @Test func missingToolIsNeitherFetchedNorShown() async {
        let claude = CountingProvider(
            id: .claude,
            result: .success(snapshot(
                provider: .claude,
                session: 20,
                weekly: 35
            ))
        )
        let codex = CountingProvider(
            id: .codex,
            result: .success(snapshot(
                provider: .codex,
                session: 81,
                weekly: 42
            ))
        )
        let store = UsageStore(
            providers: [claude, codex],
            availabilityChecker: FixedProviderAvailabilityChecker(
                installed: [.claude]
            )
        )

        await store.refresh()
        let claudeFetches = await claude.fetchCallCount()
        let codexFetches = await codex.fetchCallCount()

        #expect(claudeFetches == 1)
        #expect(codexFetches == 0)
        #expect(store.isProviderVisibleInDashboard(.claude))
        #expect(!store.isProviderVisibleInDashboard(.codex))
        #expect(store.menuBarReadings(for: [
                MenuBarItemID(provider: .claude, metric: .session),
                MenuBarItemID(provider: .codex, metric: .session)
            ]).map(\.provider) == [.claude])
        #expect(store.menuBarProviderReadings(
                for: [
                    MenuBarProviderConfiguration(
                        provider: .claude,
                        metrics: [.session]
                    ),
                    MenuBarProviderConfiguration(
                        provider: .codex,
                        metrics: [.session]
                    )
                ]
            ).map(\.provider) == [.claude])
    }

    @Test func weeklyDefaultsRenderOnlyInstalledProviders() async {
        let installCombinations: [Set<ProviderID>] = [
            [],
            [.claude],
            [.codex],
            [.claude, .codex]
        ]

        for installedProviders in installCombinations {
            let claude = CountingProvider(
                id: .claude,
                result: .success(snapshot(
                    provider: .claude,
                    session: 20,
                    weekly: 35
                ))
            )
            let codex = CountingProvider(
                id: .codex,
                result: .success(snapshot(
                    provider: .codex,
                    session: 81,
                    weekly: 42
                ))
            )
            let store = UsageStore(
                providers: [claude, codex],
                availabilityChecker: FixedProviderAvailabilityChecker(
                    installed: installedProviders
                )
            )

            await store.refresh()

            let suiteName =
                "UsageStoreTests.installation.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suiteName)!
            defaults.removePersistentDomain(forName: suiteName)
            let preferences = AppPreferences(defaults: defaults)
            preferences.configureDefaultMenuBarProviders(
                availableItemsByProvider:
                    store.availableMenuBarItemsByProvider
            )

            #expect(preferences.selectedMenuBarMetrics(for: .claude) == [.weekly])
            #expect(preferences.selectedMenuBarMetrics(for: .codex) == [.weekly])
            #expect(store.menuBarProviderReadings(
                    for: preferences.menuBarProviderConfigurations
                ).map(\.provider) == ProviderID.allCases.filter(installedProviders.contains))
            for provider in ProviderID.allCases {
                #expect(store.isProviderVisibleInDashboard(provider) == installedProviders.contains(provider))
            }
            let claudeFetches = await claude.fetchCallCount()
            let codexFetches = await codex.fetchCallCount()
            #expect(claudeFetches == (installedProviders.contains(.claude) ? 1 : 0))
            #expect(codexFetches == (installedProviders.contains(.codex) ? 1 : 0))

            defaults.removePersistentDomain(forName: suiteName)
        }
    }

    @Test func untrackedProviderIsNeitherFetchedNorShown() async {
        let claude = CountingProvider(
            id: .claude,
            result: .success(snapshot(
                provider: .claude,
                session: 20,
                weekly: 35
            ))
        )
        let codex = CountingProvider(
            id: .codex,
            result: .success(snapshot(
                provider: .codex,
                session: 81,
                weekly: 42
            ))
        )
        let store = UsageStore(
            providers: [claude, codex],
            availabilityChecker: FixedProviderAvailabilityChecker(),
            trackedProviderIDs: [.claude]
        )

        await store.refresh()
        let claudeFetches = await claude.fetchCallCount()
        let codexFetches = await codex.fetchCallCount()

        #expect(claudeFetches == 1)
        #expect(codexFetches == 0)
        #expect(store.isProviderVisibleInDashboard(.claude))
        #expect(!store.isProviderVisibleInDashboard(.codex))
    }

    @Test func enablingTrackingRefreshesOnlyTheNewProvider() async {
        let claude = CountingProvider(
            id: .claude,
            result: .success(snapshot(
                provider: .claude,
                session: 20,
                weekly: 35
            ))
        )
        let codex = CountingProvider(
            id: .codex,
            result: .success(snapshot(
                provider: .codex,
                session: 81,
                weekly: 42
            ))
        )
        let store = UsageStore(
            providers: [claude, codex],
            availabilityChecker: FixedProviderAvailabilityChecker(),
            trackedProviderIDs: [.claude]
        )
        store.start()
        await store.refresh()

        store.setTrackedProviders([.claude, .codex])
        await Task.yield()
        await store.refresh(providerIDs: [.codex])

        let claudeFetches = await claude.fetchCallCount()
        let codexFetches = await codex.fetchCallCount()
        #expect(claudeFetches == 1)
        #expect(codexFetches == 1)
        store.stop()
    }

    @Test func installedButLoggedOutProviderRemainsVisible() async {
        let store = UsageStore(
            providers: [
                SequencedProvider(
                    id: .claude,
                    results: [.failure(ProviderFailure(
                        .authentication,
                        "Not logged in. Run `claude` to authenticate."
                    ))]
                )
            ],
            availabilityChecker: FixedProviderAvailabilityChecker(
                installed: [.claude]
            )
        )

        await store.refresh()

        #expect(store.isProviderVisibleInDashboard(.claude))
        #expect(store.states[.claude]?.failure?.kind == .authentication)
        #expect(store.menuBarProviderReadings(
                for: [
                    MenuBarProviderConfiguration(
                        provider: .claude,
                        metrics: [.session]
                    )
                ]
            ) == [
                MenuBarProviderReadings(
                    provider: .claude,
                    selectedMetrics: [.session],
                    readings: []
                )
            ])
    }

    @Test func refreshIntervalCanBeChangedWithoutRecreatingTheStore() {
        let store = UsageStore(
            providers: [],
            availabilityChecker: FixedProviderAvailabilityChecker()
        )

        #expect(store.refreshInterval == .fiveMinutes)

        store.setRefreshInterval(.thirtyMinutes)

        #expect(store.refreshInterval == .thirtyMinutes)
    }

    @Test func remainingUsageIsBoundedToARealPercentage() {
        #expect(UsageDisplayMode.remaining.displayedPercent(from: 62) == 38)
        #expect(UsageDisplayMode.remaining.displayedPercent(from: 140) == 0)
        #expect(UsageDisplayMode.remaining.displayedPercent(from: -10) == 100)
    }

    @Test func remainingUsageIsTheFirstAndDefaultDisplayOption() {
        #expect(UsageDisplayMode.defaultSelection == .remaining)
        #expect(UsageDisplayMode.allCases == [.remaining, .used])
    }

    private func snapshot(
        provider: ProviderID,
        session: Double,
        weekly: Double
    ) -> ProviderSnapshot {
        ProviderSnapshot(
            provider: provider,
            planName: nil,
            windows: [
                QuotaWindow(
                    kind: .session,
                    usedPercent: session,
                    resetsAt: nil
                ),
                QuotaWindow(
                    kind: .weekly,
                    usedPercent: weekly,
                    resetsAt: nil
                )
            ],
            fetchedAt: Date()
        )
    }

    // MARK: Gated refresh

    private func countingStore(
        gate: FakeGate,
        wakeDelay: Duration = .zero
    ) -> (store: UsageStore, provider: CountingProvider) {
        let provider = CountingProvider(
            id: .claude,
            result: .success(ProviderSnapshot(
                provider: .claude,
                planName: "Pro",
                windows: [QuotaWindow(kind: .session, usedPercent: 10, resetsAt: nil)],
                fetchedAt: Date(timeIntervalSince1970: 1_800_000_000)
            ))
        )
        let store = UsageStore(
            providers: [provider],
            availabilityChecker: FixedProviderAvailabilityChecker(installed: [.claude]),
            gate: gate,
            wakeDelay: wakeDelay
        )
        return (store, provider)
    }

    private func waitForFetches(_ provider: CountingProvider, count: Int) async -> Bool {
        for _ in 0..<200 {
            if await provider.fetchCallCount() >= count { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    private let shutGate = RefreshConditions(
        lowPowerMode: true,
        thermalState: .critical,
        displayAsleep: true
    )

    @Test func scheduledTickSkipsWhileGateClosed() async {
        let (store, provider) = countingStore(gate: FakeGate(conditions: shutGate))
        await store.scheduledTick()
        #expect(await provider.fetchCallCount() == 0)
    }

    @Test func scheduledTickRefreshesWhenOpen() async {
        let (store, provider) = countingStore(gate: FakeGate())
        await store.scheduledTick()
        #expect(await provider.fetchCallCount() == 1)
    }

    @Test func wakeRefreshesWhenOpen() async {
        let (store, provider) = countingStore(gate: FakeGate(), wakeDelay: .zero)
        await store.handle(.wake)
        #expect(await provider.fetchCallCount() == 1)
    }

    @Test func refreshIgnoresTheGate() async {
        let (store, provider) = countingStore(gate: FakeGate(conditions: shutGate))
        await store.refresh()
        #expect(await provider.fetchCallCount() == 1)
    }

    @Test func defaultIntervalIsFiveMinutes() {
        let store = UsageStore(
            providers: [],
            availabilityChecker: FixedProviderAvailabilityChecker(installed: [])
        )
        #expect(store.refreshInterval == .fiveMinutes)
        let suite = "local.aiusage.glass.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(AppPreferences(defaults: defaults).refreshInterval == .fiveMinutes)
    }

    @Test func wakeReadsTheGateAfterTheDelay() async {
        let gate = FakeGate()
        let (store, provider) = countingStore(gate: gate, wakeDelay: .milliseconds(200))
        let wake = Task { await store.handle(.wake) }
        await Task.yield()
        // The display went back to sleep while the network was coming back.
        gate.conditions = RefreshConditions(displayAsleep: true)
        await wake.value
        #expect(await provider.fetchCallCount() == 0)
    }

    @Test func wakeIsDebouncedAfterARecentRefresh() async {
        let (store, provider) = countingStore(gate: FakeGate())
        await store.refresh()
        await store.handle(.wake)
        await store.handle(.conditionsCleared)
        #expect(await provider.fetchCallCount() == 1)
        // The cadence is not debounced.
        await store.handle(.scheduled)
        #expect(await provider.fetchCallCount() == 2)
    }

    @Test func gateTriggersReachTheStoreUntilItStops() async {
        let gate = FakeGate()
        let (store, provider) = countingStore(gate: gate)
        gate.fire(.manual)
        #expect(await waitForFetches(provider, count: 1))
        store.stop()
        gate.fire(.manual)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(await provider.fetchCallCount() == 1)
    }
}
