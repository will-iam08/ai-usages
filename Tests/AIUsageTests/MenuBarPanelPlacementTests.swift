import AppKit
import Testing

@testable import AIUsage

@Suite("Menu bar panel placement")
struct MenuBarPanelPlacementTests {
    private let visible = CGRect(x: 0, y: 60, width: 1470, height: 860)

    @Test func dashboardStaysOnRightEvenWhenStatusItemIsFartherLeft() {
        let anchor = CGRect(x: 1100, y: 924, width: 80, height: 30)
        let frame = MenuBarPanelPlacement.frame(
            size: CGSize(width: 392, height: 510), visibleFrame: visible, anchor: anchor
        )
        #expect(frame.maxX == visible.maxX - 8)
        #expect(frame.midX != anchor.midX)
        #expect(frame.maxY == visible.maxY - 8)
        #expect(frame.width == 392)
    }

    @Test func narrowEdgeAndRouteIncreaseStillFit() {
        let anchor = CGRect(x: 1420, y: 924, width: 45, height: 30)
        let frame = MenuBarPanelPlacement.frame(
            size: CGSize(width: 560, height: 1000), visibleFrame: visible, anchor: anchor
        )
        #expect(frame.maxX == visible.maxX - 8)
        #expect(frame.minY == visible.minY + 8)
        #expect(frame.width == 560)
    }

    @Test func hiddenStatusItemFallsBackToUpperTrailingScreenCorner() {
        let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
        let notch: ClosedRange<CGFloat> = 650...820
        let hidden = CGRect(x: 683, y: 929, width: 80, height: 22)
        #expect(MenuBarPanelPlacement.usableAnchor(hidden, in: screen, notch: notch) == nil)
        let frame = MenuBarPanelPlacement.frame(
            size: CGSize(width: 392, height: 370), visibleFrame: visible, anchor: nil
        )
        #expect(frame.maxX == visible.maxX - 8)
        #expect(frame.maxY == visible.maxY - 8)
    }

    @Test func externalDisplayRespectsNegativeCoordinatesAndAHiddenMenuBar() {
        let visible = CGRect(x: -1250, y: 140, width: 1000, height: 620)
        let anchor = CGRect(x: -1246, y: 740, width: 35, height: 22)
        let frame = MenuBarPanelPlacement.frame(
            size: CGSize(width: 392, height: 488), visibleFrame: visible, anchor: anchor
        )
        #expect(frame.maxX == visible.maxX - 8)
        #expect(frame.maxY == anchor.minY - 5)
        #expect(visible.contains(frame))
    }
    @Test func allRoutesShareTheirRightEdgeAndTop() {
        let anchor = CGRect(x: 890, y: 924, width: 70, height: 30)
        let routes: [MenuBarPanelRoute] = [.dashboard, .settings, .tools]
        let frames = routes.map {
            MenuBarPanelPlacement.frame(
                size: CGSize(width: $0.width, height: 460), visibleFrame: visible, anchor: anchor
            )
        }
        #expect(frames.allSatisfy { $0.maxX == visible.maxX - 8 && $0.maxY == visible.maxY - 8 })
        #expect(frames[1].minX < frames[0].minX)
    }

    @Test func panelClampsToANarrowDisplayWithoutCrossingItsEdges() {
        let small = CGRect(x: 1500, y: 0, width: 375, height: 600)
        let frame = MenuBarPanelPlacement.frame(
            size: CGSize(width: MenuBarPanelRoute.settings.width, height: 900),
            visibleFrame: small, anchor: nil
        )
        #expect(frame.minX == small.minX + 8)
        #expect(frame.maxX == small.maxX - 8)
        #expect(frame.minY == small.minY + 8)
    }
}
