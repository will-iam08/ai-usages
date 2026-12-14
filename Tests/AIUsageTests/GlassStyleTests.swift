import Foundation
import Testing

@testable import AIUsage

@MainActor
@Suite("Liquid Glass level")
struct GlassStyleTests {
    private func freshDefaults() -> UserDefaults {
        let name = "glass-level-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func freshInstallIsClear() {
        #expect(AppPreferences(defaults: freshDefaults()).liquidGlassLevel == .clear)
    }

    @Test func allThreePositionsRoundTrip() {
        #expect(LiquidGlassLevel.allCases.map(\.title) == ["Clear", "Balanced", "Frosted"])
        for level in LiquidGlassLevel.allCases {
            #expect(LiquidGlassLevel(sliderPosition: level.sliderPosition) == level)
        }
        #expect(LiquidGlassLevel(sliderPosition: 1.1) == .balanced)
        #expect(LiquidGlassLevel(sliderPosition: -1) == .clear)
        #expect(LiquidGlassLevel(sliderPosition: 3) == .frosted)
        #expect(LiquidGlassLevel(sliderPosition: .nan) == .clear)
    }

    @Test func allThreeChoicesSurviveRelaunch() {
        let defaults = freshDefaults()
        let preferences = AppPreferences(defaults: defaults)
        for level in LiquidGlassLevel.allCases {
            preferences.liquidGlassLevel = level
            #expect(AppPreferences(defaults: defaults).liquidGlassLevel == level)
        }
    }

    @Test func oldSolidMovesToFrostedAndNewChoiceTakesPrecedence() {
        let defaults = freshDefaults()
        defaults.set("solid", forKey: "glassStyle.v1")
        let preferences = AppPreferences(defaults: defaults)
        #expect(preferences.liquidGlassLevel == .frosted)
        preferences.liquidGlassLevel = .balanced
        #expect(AppPreferences(defaults: defaults).liquidGlassLevel == .balanced)
    }

    @Test func oldLiquidOrUnknownAppearanceStaysClear() {
        let defaults = freshDefaults()
        for value in ["liquid", "unknown"] {
            defaults.set(value, forKey: "glassStyle.v1")
            #expect(AppPreferences(defaults: defaults).liquidGlassLevel == .clear)
        }
    }
}
