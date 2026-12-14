import Testing

@testable import AIUsage

@Suite("Glass panel motion policy")
struct GlassPanelMotionTests {
    @Test func reducedMotionAndForcedTeardownSkipTheAnimation() {
        #expect(GlassPanelMotion.shouldAnimate(requested: true, reduceMotion: false))
        #expect(!GlassPanelMotion.shouldAnimate(requested: true, reduceMotion: true))
        #expect(!GlassPanelMotion.shouldAnimate(requested: false, reduceMotion: false))
    }

    @Test func entranceAndExitAreBriefAndMoveByOnlyAFewPoints() {
        #expect(GlassPanelMotion.openingDuration > GlassPanelMotion.closingDuration)
        #expect(GlassPanelMotion.openingDuration < 0.3)
        #expect(GlassPanelMotion.closingDuration > 0 && GlassPanelMotion.closingDuration < 0.21)
        #expect(GlassPanelMotion.openingLift > 0 && GlassPanelMotion.openingLift <= 8)
        #expect(GlassPanelMotion.closingLift > 0 && GlassPanelMotion.closingLift <= 8)
    }
    @Test func dashboardAndSettingsEnterFromOppositeSides() {
        #expect(GlassPanelMotion.routeOffset(from: .dashboard, to: .settings) > 0)
        #expect(GlassPanelMotion.routeOffset(from: .settings, to: .dashboard) < 0)
        #expect(GlassPanelMotion.routeOffset(from: .dashboard, to: .tools) > 0)
        #expect(GlassPanelMotion.routeOffset(from: .tools, to: .tools) == 0)
    }
}
