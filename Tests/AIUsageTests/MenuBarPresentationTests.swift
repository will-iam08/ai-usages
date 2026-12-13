import AppKit
import Foundation
import Testing
@testable import AIUsage

@Suite struct MenuBarPresentationTests {
    @Test func percentageStaysCompactAndMeaningRemainsAccessible() {
        let presentation = MenuBarPresentation(reading: MenuBarReading(
            provider: .codex,
            metric: .weekly,
            value: .percentage(62.4),
            displayMode: .remaining,
            isStale: true
        ))

        #expect(presentation.valueText == "62%")
        #expect(presentation.accessibilityLabel == "Codex Weekly 62 percent left, stale")
        #expect(presentation.showsStaleIndicator)
    }

    @Test func atRiskPercentageAddsRiskToAccessibility() {
        let atRisk = MenuBarPresentation(reading: MenuBarReading(
            provider: .claude,
            metric: .session,
            value: .percentage(40),
            displayMode: .used,
            isStale: false,
            isAtRisk: true
        ))
        #expect(atRisk.showsRiskIndicator)
        #expect(atRisk.accessibilityLabel == "Claude Code Session 40 percent used, runs out before reset at this pace")

        let staleAndAtRisk = MenuBarPresentation(reading: MenuBarReading(
            provider: .claude,
            metric: .session,
            value: .percentage(40),
            displayMode: .used,
            isStale: true,
            isAtRisk: true
        ))
        #expect(staleAndAtRisk.accessibilityLabel == "Claude Code Session 40 percent used, stale, runs out before reset at this pace")

        let group = MenuBarProviderReadings(
            provider: .claude,
            selectedMetrics: [.session],
            readings: [MenuBarReading(
                provider: .claude,
                metric: .session,
                value: .percentage(40),
                displayMode: .used,
                isStale: false,
                isAtRisk: true
            )]
        )
        #expect(MenuBarProviderPresentation(group: group).metrics.map(\.showsRiskIndicator) == [true])
    }

    @Test func creditsStayCompactAndExplainTheBalanceAccessibly() {
        let presentation = MenuBarPresentation(reading: MenuBarReading(
            provider: .codex,
            metric: .credits,
            value: .credits(remaining: 120, usdValue: 4.8),
            displayMode: .remaining,
            isStale: false
        ))

        #expect(presentation.valueText != nil)
        #expect(presentation.accessibilityLabel.contains("120 credits left"))
        #expect(presentation.accessibilityLabel.contains("worth"))
    }

    @Test func noAvailableReadingsUsesOnlyTheAppIdentity() {
        let presentation = MenuBarReadingsPresentation(readings: [])

        #expect(presentation.items == [])
        #expect(presentation.accessibilityLabel == "AI usage")
    }

    @Test func multipleReadingsKeepProviderValuesAndAccessibilityOrder() {
        let presentation = MenuBarReadingsPresentation(readings: [
            MenuBarReading(
                provider: .claude,
                metric: .session,
                value: .percentage(62),
                displayMode: .used,
                isStale: false
            ),
            MenuBarReading(
                provider: .codex,
                metric: .sparkWeekly,
                value: .percentage(28),
                displayMode: .used,
                isStale: true
            )
        ])

        #expect(presentation.items.map(\.valueText) == ["62%", "28%"])
        #expect(presentation.accessibilityLabel == "Claude Code Session 62 percent used, Codex Spark Weekly 28 percent used, stale")
    }

    @Test func singleSelectedMetricShowsOnlyItsValue() {
        let group = MenuBarProviderReadings(
            provider: .claude,
            selectedMetrics: [.weekly],
            readings: [
                MenuBarReading(
                    provider: .claude,
                    metric: .weekly,
                    value: .percentage(42),
                    displayMode: .remaining,
                    isStale: false
                )
            ]
        )

        let presentation = MenuBarProviderPresentation(group: group)

        #expect(presentation.metrics == [
                MenuBarMetricPresentation(
                    label: nil,
                    valueText: "42%",
                    showsStaleIndicator: false
                )
            ])
        #expect(presentation.sharedSuffix == nil)
    }

    @Test func singleReadingDropsMicroLabelEvenWhenMoreMetricsAreSelected() {
        // A selected metric the provider no longer returns (e.g. a missing
        // five-hour window) must not force a label onto the lone reading.
        let group = MenuBarProviderReadings(
            provider: .claude,
            selectedMetrics: [.session, .weekly],
            readings: [
                MenuBarReading(
                    provider: .claude,
                    metric: .weekly,
                    value: .percentage(97),
                    displayMode: .remaining,
                    isStale: false
                )
            ]
        )

        let presentation = MenuBarProviderPresentation(group: group)

        #expect(presentation.metrics == [
                MenuBarMetricPresentation(
                    label: nil,
                    valueText: "97%",
                    showsStaleIndicator: false
                )
            ])
        #expect(presentation.sharedSuffix == nil)
    }

    @Test func multipleSelectedMetricsUseMicroLabelsAndSharedPercent() {
        let group = MenuBarProviderReadings(
            provider: .claude,
            selectedMetrics: [.session, .weekly],
            readings: [
                MenuBarReading(
                    provider: .claude,
                    metric: .session,
                    value: .percentage(78),
                    displayMode: .remaining,
                    isStale: false
                ),
                MenuBarReading(
                    provider: .claude,
                    metric: .weekly,
                    value: .percentage(42),
                    displayMode: .remaining,
                    isStale: false
                )
            ]
        )

        let presentation = MenuBarProviderPresentation(group: group)

        #expect(presentation.metrics == [
                MenuBarMetricPresentation(
                    label: "S",
                    valueText: "78",
                    showsStaleIndicator: false
                ),
                MenuBarMetricPresentation(
                    label: "W",
                    valueText: "42",
                    showsStaleIndicator: false
                )
            ])
        #expect(presentation.sharedSuffix == "%")
    }

    @Test func mixedMetricTypesKeepTheirOwnUnits() {
        let group = MenuBarProviderReadings(
            provider: .codex,
            selectedMetrics: [.weekly, .credits],
            readings: [
                MenuBarReading(
                    provider: .codex,
                    metric: .weekly,
                    value: .percentage(42),
                    displayMode: .remaining,
                    isStale: false
                ),
                MenuBarReading(
                    provider: .codex,
                    metric: .credits,
                    value: .credits(remaining: 120, usdValue: 4.8),
                    displayMode: .remaining,
                    isStale: false
                )
            ]
        )

        let presentation = MenuBarProviderPresentation(group: group)

        #expect(presentation.metrics[0].label == "W")
        #expect(presentation.metrics[0].valueText == "42%")
        #expect(presentation.metrics[1].label == "C")
        #expect(!presentation.metrics[1].valueText.isEmpty)
        #expect(presentation.sharedSuffix == nil)
    }

    @Test func providerWithoutReadingsRemainsAccessibleWithoutPlaceholderText() {
        let groups = [
            MenuBarProviderReadings(
                provider: .claude,
                selectedMetrics: [.session],
                readings: []
            )
        ]
        let presentation = MenuBarReadingsPresentation(groups: groups)

        #expect(presentation.items == [])
        #expect(presentation.accessibilityLabel == "Claude Code, no usage data")
        #expect(MenuBarProviderPresentation(group: groups[0]).metrics == [])
    }

    @MainActor
    @Test func groupedStatusImageUsesTemplateRendering() {
        let groups = [
            MenuBarProviderReadings(
                provider: .claude,
                selectedMetrics: [.sonnet],
                readings: [
                    MenuBarReading(
                        provider: .claude,
                        metric: .sonnet,
                        value: .percentage(62),
                        displayMode: .used,
                        isStale: false
                    )
                ]
            ),
            MenuBarProviderReadings(
                provider: .codex,
                selectedMetrics: [.spark],
                readings: [
                    MenuBarReading(
                        provider: .codex,
                        metric: .spark,
                        value: .percentage(28),
                        displayMode: .used,
                        isStale: false
                    )
                ]
            )
        ]

        let image = MenuBarStatusImageRenderer.image(
            for: groups,
            font: NSFont.menuBarFont(ofSize: 0)
        )

        #expect(image.isTemplate)
        #expect(image.size.width > 55)
        #expect(image.size.width < 130)
    }

    @MainActor
    @Test func statusImageDrawsTheRiskMarkButStaleWins() {
        func width(stale: Bool, atRisk: Bool) -> CGFloat {
            MenuBarStatusImageRenderer.image(
                for: [MenuBarProviderReadings(
                    provider: .claude,
                    selectedMetrics: [.session],
                    readings: [MenuBarReading(
                        provider: .claude,
                        metric: .session,
                        value: .percentage(40),
                        displayMode: .used,
                        isStale: stale,
                        isAtRisk: atRisk
                    )]
                )],
                font: NSFont.menuBarFont(ofSize: 0)
            ).size.width
        }

        #expect(width(stale: false, atRisk: true) > width(stale: false, atRisk: false))
        #expect(width(stale: true, atRisk: true) == width(stale: true, atRisk: false))
    }

    @MainActor
    @Test func microLabelsUseLessWidthThanFullSizePrefixes() {
        let group = MenuBarProviderReadings(
            provider: .claude,
            selectedMetrics: [.session, .weekly],
            readings: [
                MenuBarReading(
                    provider: .claude,
                    metric: .session,
                    value: .percentage(78),
                    displayMode: .remaining,
                    isStale: false
                ),
                MenuBarReading(
                    provider: .claude,
                    metric: .weekly,
                    value: .percentage(42),
                    displayMode: .remaining,
                    isStale: false
                )
            ]
        )
        let font = NSFont.menuBarFont(ofSize: 0)
        let image = MenuBarStatusImageRenderer.image(
            for: [group],
            font: font
        )
        let legacyValuesWidth = ["S 78%", "W 42%"]
            .map {
                ($0 as NSString).size(withAttributes: [.font: font]).width
            }
            .reduce(0, +) + 6
        let legacyWidth = 15 + 3 + ceil(legacyValuesWidth)

        #expect(image.size.width < (legacyWidth - 15))
    }
}
