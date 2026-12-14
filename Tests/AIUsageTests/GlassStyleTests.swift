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

    @Test func allSevenPositionsRoundTrip() {
        #expect(LiquidGlassLevel.allCases.map(\.title) == ["Crystal", "Clear", "Light", "Balanced", "Soft", "Frosted", "Deep Frost"])
        for level in LiquidGlassLevel.allCases {
            #expect(LiquidGlassLevel(sliderPosition: level.sliderPosition) == level)
        }
        #expect(LiquidGlassLevel(sliderPosition: 3.1) == .balanced)
        #expect(LiquidGlassLevel(sliderPosition: -1) == .crystal)
        #expect(LiquidGlassLevel(sliderPosition: 9) == .deepFrost)
        #expect(LiquidGlassLevel(sliderPosition: .nan) == .clear)
    }

    @Test func crystalAndDeepFrostUseDifferentNativeMaterialsAndTint() {
        #expect(LiquidGlassLevel.crystal.baseMaterial == .clear)
        #expect(LiquidGlassLevel.deepFrost.baseMaterial == .regular)
        #expect(LiquidGlassLevel.crystal.tintStrength == 0)
        #expect(LiquidGlassLevel.deepFrost.tintStrength > LiquidGlassLevel.frosted.tintStrength)
        #expect(LiquidGlassLevel.allCases.map(\.sliderPosition) == (0...6).map(Double.init))
    }

    @Test func allSevenChoicesSurviveRelaunch() {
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
