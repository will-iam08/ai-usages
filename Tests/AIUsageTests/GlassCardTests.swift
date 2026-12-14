import AppKit
import SwiftUI
import Testing
@testable import AIUsage

@MainActor
@Suite struct GlassCardTests {
    private func centre(of view: some View) throws -> NSColor {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let rep = NSBitmapImageRep(cgImage: image)
        let pixel = try #require(rep.colorAt(x: image.width / 2, y: image.height / 2))
        return try #require(pixel.usingColorSpace(.sRGB))
    }

    private func card(_ health: UsageHealth, solid: Bool = true) -> some View {
        Color.clear
            .frame(width: 60, height: 60)
            .modifier(GlassCard(health: health, solidFallback: solid))
    }

    /// Offscreen, `glassEffect` renders alpha 0, so only the solid path is
    /// checked here; the glass itself is checked by screenshot.
    @Test func solidFallbackIsOpaque() throws {
        for health in [UsageHealth.healthy, .low, .critical, .unknown] {
            #expect(try centre(of: card(health)).alphaComponent >= 0.99)
        }
    }

    @Test func solidFallbackCarriesTheTint() throws {
        let healthy = try centre(of: card(.healthy))
        let low = try centre(of: card(.low))
        let critical = try centre(of: card(.critical))
        func distance(_ a: NSColor, _ b: NSColor) -> CGFloat {
            abs(a.redComponent - b.redComponent) +
                abs(a.greenComponent - b.greenComponent) +
                abs(a.blueComponent - b.blueComponent)
        }
        #expect(distance(healthy, low) > 0.02)
        #expect(distance(healthy, critical) > 0.02)
        #expect(distance(low, critical) > 0.01)
        // Unknown is left untinted, like healthy.
        #expect(distance(healthy, try centre(of: card(.unknown))) < 0.001)
    }

    @Test func lowAndCriticalHealthHaveIndicatorsWithoutTintingHealthyGroups() throws {
        #expect(UsagePalette.healthIndicator(for: .healthy) == nil)
        #expect(UsagePalette.healthIndicator(for: .unknown) == nil)
        let low = try #require(UsagePalette.healthIndicator(for: .low))
        let critical = try #require(UsagePalette.healthIndicator(for: .critical))
        #expect(low != critical)
        #expect(GlassCard.cornerRadius == GlassCorners.groupRadius)
    }

    // The bar and the number beside it change colour at the same two points.
    @Test func usageBandsChangeAtSixtyAndEightyFivePercentUsed() {
        #expect(UsageBand(usedPercent: 0) == .normal)
        #expect(UsageBand(usedPercent: 59.9) == .normal)
        #expect(UsageBand(usedPercent: 60) == .warning)
        #expect(UsageBand(usedPercent: 84.9) == .warning)
        #expect(UsageBand(usedPercent: 85) == .critical)
        #expect(UsageBand(usedPercent: 100) == .critical)
    }

    @Test func eachBandUsesItsOwnNativeColor() {
        #expect(UsagePalette.barColor(for: .normal) == UsagePalette.accent)
        #expect(UsagePalette.barColor(for: .warning) == UsagePalette.warning)
        #expect(UsagePalette.barColor(for: .critical) == UsagePalette.critical)
    }
}
