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

    @Test func glassTintsFollowTheHealth() {
        #expect(UsagePalette.glassTint(for: .healthy) == nil)
        #expect(UsagePalette.glassTint(for: .unknown) == nil)
        #expect(UsagePalette.glassTint(for: .low) == UsagePalette.warning.opacity(0.22))
        #expect(UsagePalette.glassTint(for: .critical) == UsagePalette.critical.opacity(0.28))
        #expect(GlassCard.cornerRadius == 18)
    }
}
