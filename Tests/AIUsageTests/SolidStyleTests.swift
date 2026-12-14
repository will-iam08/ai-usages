import SwiftUI
import Testing

@testable import AIUsage

/// In the opaque accessibility fallback the panel paints its own rounded
/// backing. Offscreen rendering cannot draw native glass; only the content
/// mask and the opaque fallback are asserted pixel by pixel.
@MainActor
@Suite("Glass and reduced transparency")
struct SolidStyleTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func preferences(_ level: LiquidGlassLevel) -> AppPreferences {
        let name = "solid-style-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let preferences = AppPreferences(defaults: defaults)
        preferences.liquidGlassLevel = level
        return preferences
    }

    private func store() async -> UsageStore {
        let snapshot = ProviderSnapshot(
            provider: .codex,
            planName: "Plus",
            windows: [
                QuotaWindow(
                    kind: .session,
                    usedPercent: 12,
                    resetsAt: now.addingTimeInterval(3 * 3_600),
                    startsAt: now
                ),
                QuotaWindow(
                    kind: .weekly,
                    usedPercent: 31,
                    resetsAt: now.addingTimeInterval(6 * 86_400),
                    startsAt: now
                )
            ],
            fetchedAt: now
        )
        let store = UsageStore(
            providers: [SequencedProvider(id: .codex, results: [.success(snapshot)])],
            availabilityChecker: FixedProviderAvailabilityChecker(installed: [.codex]),
            trackedProviderIDs: [.codex]
        )
        await store.refresh()
        return store
    }

    private func dashboard(
        _ store: UsageStore,
        level: LiquidGlassLevel, reduceTransparency: Bool
    ) -> some View {
        DashboardPanel(
            store: store,
            usageDisplayMode: .constant(.remaining),
            liquidGlassLevel: level,
            providerOrder: [.codex],
            maxHeight: nil
        ).environment(\.glassAccessibilityOverride, reduceTransparency)
    }

    private func settings(
        _ store: UsageStore,
        level: LiquidGlassLevel, reduceTransparency: Bool
    ) -> some View {
        SettingsView(
            store: store,
            preferences: preferences(level),
            launchAtLogin: LaunchAtLoginController(service: FakeLaunchAtLoginService()),
            sharing: nil
        ).environment(\.glassAccessibilityOverride, reduceTransparency)
    }

    @Test func theSolidDashboardPaintsEveryPixelItself() async throws {
        let rendered = try #require(
            RenderedView.of(dashboard(await store(), level: .frosted, reduceTransparency: true))
        )

        #expect(rendered.centerIsOpaque)
        #expect(rendered.fourCornerOpacities == [0, 0, 0, 0])
    }

    @Test func theLiquidDashboardStillLetsTheGlassShowThrough() async throws {
        let rendered = try #require(
            RenderedView.of(dashboard(await store(), level: .clear, reduceTransparency: false))
        )

        #expect(rendered.translucentPixels > 0)
    }

    @Test func theSolidSettingsPaintEveryPixelThemselves() async throws {
        let rendered = try #require(
            RenderedView.of(settings(await store(), level: .frosted, reduceTransparency: true))
        )

        #expect(rendered.centerIsOpaque)
        #expect(rendered.fourCornerOpacities == [0, 0, 0, 0])
    }

    @Test func theLiquidSettingsStillLetTheGlassShowThrough() async throws {
        let rendered = try #require(
            RenderedView.of(settings(await store(), level: .clear, reduceTransparency: false))
        )

        #expect(rendered.translucentPixels > 0)
    }

    // The modifiers alone, so a surface left as glass behind an opaque panel
    // (invisible offscreen) is still caught.
    @Test func aSolidSurfaceIsOpaqueWithNothingBehindIt() throws {
        let rendered = try #require(RenderedView.of(
            Color.clear.frame(width: 80, height: 40)
                .glassSurface(Rectangle(), solid: true)
        ))

        #expect(rendered.translucentPixels == 0)
    }

    @Test func aLiquidSurfaceLeavesItsFillToTheGlass() throws {
        let rendered = try #require(RenderedView.of(
            Color.clear.frame(width: 80, height: 40)
                .glassSurface(Rectangle(), solid: false)
        ))

        #expect(rendered.translucentPixels > 0)
    }

    @Test func anOpaquePanelPaintsTheCenterButLiquidHasOnlyTheDecorativeRim() throws {
        func rendered(solid: Bool) throws -> RenderedView {
            try #require(RenderedView.of(
                Color.clear.frame(width: 160, height: 110).panelBackground(solid: solid)
            ))
        }

        let solid = try rendered(solid: true)
        #expect(solid.centerIsOpaque)
        #expect(solid.fourCornerOpacities == [0, 0, 0, 0])
        let liquid = try rendered(solid: false)
        #expect(liquid.opacity(x: liquid.width / 2, y: liquid.height / 2) == 0)
        #expect(liquid.fourCornerOpacities == [0, 0, 0, 0])
        #expect(liquid.opaquePixels == 0)
    }

    @Test func groupedInlaysAreTranslucentInLiquidAndOpaqueInSolid() throws {
        func render(_ solid: Bool) throws -> RenderedView {
            try #require(RenderedView.of(
                Color.clear.frame(width: 100, height: 50).glassGroup(Rectangle(), solid: solid)
            ))
        }
        #expect(try render(true).translucentPixels == 0)
        #expect(try render(false).opaquePixels == 0)
        #expect(try render(false).paintedPixels > 0)
    }

    @Test func sentinelContentCannotPaintOutsideTheSharedPanelOutline() throws {
        // Test the pre-glass content mask directly; ImageRenderer may discard
        // the entire native effect subtree instead of compositing it.
        let render = try #require(RenderedView.of(
            Color.red.frame(width: 160, height: 110).clippedToGlassPanel()
        ))
        #expect(render.centerIsOpaque)
        #expect(render.fourCornerOpacities == [0, 0, 0, 0])
    }

    @Test func everyGlassLevelKeepsBothViewsTranslucent() async throws {
        let store = await store()
        for level in LiquidGlassLevel.allCases {
            let dashboard = try #require(RenderedView.of(
                dashboard(store, level: level, reduceTransparency: false)
            ))
            let settings = try #require(RenderedView.of(
                settings(store, level: level, reduceTransparency: false)
            ))
            #expect(dashboard.translucentPixels > 0)
            #expect(settings.translucentPixels > 0)
        }
    }
}
