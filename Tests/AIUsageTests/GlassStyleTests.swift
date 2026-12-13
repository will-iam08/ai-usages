import Foundation
import Testing

@testable import AIUsage

@MainActor
@Suite("Glass style")
struct GlassStyleTests {
    private func freshDefaults() -> UserDefaults {
        let name = "glass-style-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func liquidGlassIsTheDefault() {
        #expect(AppPreferences(defaults: freshDefaults()).glassStyle == .liquid)
    }

    @Test func theChoiceSurvivesARelaunch() {
        let defaults = freshDefaults()
        AppPreferences(defaults: defaults).glassStyle = .solid
        #expect(AppPreferences(defaults: defaults).glassStyle == .solid)
    }

    @Test func aStoredValueThisVersionDoesNotKnowFallsBackToLiquid() {
        let defaults = freshDefaults()
        defaults.set("frosted", forKey: "glassStyle.v1")
        #expect(AppPreferences(defaults: defaults).glassStyle == .liquid)
    }

    @Test func solidAlwaysDrawsSolidCards() {
        #expect(GlassStyleOption.solid.usesSolidCards(reduceTransparency: false))
        #expect(GlassStyleOption.solid.usesSolidCards(reduceTransparency: true))
    }

    @Test func liquidDrawsGlassUnlessTransparencyIsReduced() {
        #expect(!GlassStyleOption.liquid.usesSolidCards(reduceTransparency: false))
        #expect(GlassStyleOption.liquid.usesSolidCards(reduceTransparency: true))
    }

    @Test func bothChoicesHaveATitleForTheSettingsPicker() {
        #expect(GlassStyleOption.allCases.map(\.title) == ["Liquid Glass", "Solid"])
    }
}
