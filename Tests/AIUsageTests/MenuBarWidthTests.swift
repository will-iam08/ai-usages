import AppKit
import Foundation
import Testing
@testable import AIUsage

@MainActor
@Suite struct MenuBarWidthTests {
    private let font = NSFont.menuBarFont(ofSize: 0)

    private func group(
        _ provider: ProviderID,
        metrics: [MenuBarMetricID],
        mode: UsageDisplayMode = .used,
        percent: Double = 100
    ) -> MenuBarProviderReadings {
        MenuBarProviderReadings(
            provider: provider,
            selectedMetrics: metrics,
            readings: metrics.map {
                MenuBarReading(
                    provider: provider,
                    metric: $0,
                    value: .percentage(percent),
                    displayMode: mode,
                    isStale: false
                )
            }
        )
    }

    @Test func defaultLabelFitsBudget() {
        let groups = [
            group(.claude, metrics: [.weekly]),
            group(.codex, metrics: [.weekly])
        ]
        let image = MenuBarStatusImageRenderer.image(for: groups, font: font)
        #expect(MenuBarStatusImageRenderer.maxWidth == 160)
        #expect(image.size.width <= 160)
        // Nothing is dropped: both providers keep everything they show.
        let fit = MenuBarStatusImageRenderer.fit(for: groups, font: font)
        #expect(fit.compactness == .full)
        #expect(fit.providers == [.claude, .codex])
        #expect(fit.width == image.size.width)
    }

    @Test(arguments: [UsageDisplayMode.used, .remaining])
    func labelNeverExceedsBudget(mode: UsageDisplayMode) {
        let groups = ProviderID.allCases.map {
            group($0, metrics: [.session, .weekly], mode: mode)
        }
        #expect(groups.count == 11)
        let image = MenuBarStatusImageRenderer.image(for: groups, font: font)
        #expect(image.size.width <= 160)
        // At least one icon survives: the label is never empty.
        #expect(image.size.width >= 15)
        let fit = MenuBarStatusImageRenderer.fit(for: groups, font: font)
        #expect(fit.width == image.size.width)
        #expect(!fit.providers.isEmpty)
        #expect(fit.providers.count < groups.count)
        #expect(fit.compactness == .iconsOnly)
    }

    /// The scenarios the sweep below walks: provider counts 1...11, with one
    /// to three metrics each, from a narrow reading to a wide one.
    private func sweep() -> [(groups: [MenuBarProviderReadings], label: String)] {
        let metricSets: [[MenuBarMetricID]] = [
            [.weekly], [.session, .weekly], [.session, .weekly, .daily]
        ]
        var scenarios: [(groups: [MenuBarProviderReadings], label: String)] = []
        for count in 1...ProviderID.allCases.count {
            for metrics in metricSets {
                for percent in [100.0, 55, 7] {
                    for mode in [UsageDisplayMode.used, .remaining] {
                        let groups = ProviderID.allCases.prefix(count).map {
                            group($0, metrics: metrics, mode: mode, percent: percent)
                        }
                        scenarios.append((
                            groups,
                            "\(count) providers, \(metrics.count) metrics, \(percent)%, \(mode)"
                        ))
                    }
                }
            }
        }
        return scenarios
    }

    @Test func shrinksInStepsUntilItFits() {
        var chosen = Set<MenuBarStatusImageRenderer.Compactness>()
        var droppedProviders = false
        for (groups, label) in sweep() {
            let levels = MenuBarStatusImageRenderer.Compactness.allCases
            let widths = levels.map {
                MenuBarStatusImageRenderer.width(for: groups, compactness: $0, font: font)
            }
            // Each step only takes things away.
            #expect(zip(widths, widths.dropFirst()).allSatisfy { $0 >= $1 }, "\(label): \(widths)")

            let fit = MenuBarStatusImageRenderer.fit(for: groups, font: font)
            chosen.insert(fit.compactness)
            #expect(fit.width <= 160, "\(label)")
            #expect(!fit.providers.isEmpty, "\(label)")

            // The first level that fits is the one drawn.
            if let first = zip(levels, widths).first(where: { $0.1 <= 160 }) {
                #expect(fit.compactness == first.0, "\(label)")
                #expect(fit.providers == groups.map(\.provider), "\(label)")
            } else {
                // Even icons are too wide: leading providers stay, as many as fit.
                droppedProviders = true
                #expect(fit.compactness == .iconsOnly, "\(label)")
                let kept = fit.providers.count
                #expect(fit.providers == groups.prefix(kept).map(\.provider), "\(label)")
                #expect(
                    MenuBarStatusImageRenderer.width(
                        for: Array(groups.prefix(kept)),
                        compactness: .iconsOnly,
                        font: font
                    ) <= 160,
                    "\(label)"
                )
                if kept < groups.count {
                    #expect(
                        MenuBarStatusImageRenderer.width(
                            for: Array(groups.prefix(kept + 1)),
                            compactness: .iconsOnly,
                            font: font
                        ) > 160,
                        "\(label)"
                    )
                }
            }
        }
        // The sweep reaches every step, including dropping providers.
        #expect(chosen == Set(MenuBarStatusImageRenderer.Compactness.allCases))
        #expect(droppedProviders)
    }
}
