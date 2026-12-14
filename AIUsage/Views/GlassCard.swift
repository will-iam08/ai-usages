import AppKit
import SwiftUI

/// How close a tool is to running out, by the share of its limit left. The
/// cut-offs are `QuotaTile`'s (60 and 85 percent used), so a tile's number and
/// its card's tint agree.
enum UsageHealth: Equatable, Sendable {
    case healthy, low, critical, unknown

    /// `nil` and NaN are `.unknown`. Anything else is clamped to 0...100.
    init(remainingPercent: Double?) {
        guard let remainingPercent, !remainingPercent.isNaN else {
            self = .unknown
            return
        }
        switch min(max(remainingPercent, 0), 100) {
        case ...15: self = .critical
        case ...40: self = .low
        default: self = .healthy
        }
    }

    /// The most severe of the windows' health; `.unknown` when there are none.
    init(windows: [QuotaWindow]) {
        self = Self.worst(windows.map {
            UsageHealth(remainingPercent: 100 - $0.usedPercent)
        })
    }

    /// critical > low > healthy > unknown. A reading we cannot make out never
    /// hides one we can.
    static func worst(_ values: [UsageHealth]) -> UsageHealth {
        values.max { $0.severity < $1.severity } ?? .unknown
    }

    private var severity: Int {
        switch self {
        case .unknown: 0
        case .healthy: 1
        case .low: 2
        case .critical: 3
        }
    }
}

extension ProviderState {
    /// The card's health: the most severe of its windows, `.unknown` while
    /// there is no reading.
    var usageHealth: UsageHealth {
        UsageHealth(windows: snapshot?.windows ?? [])
    }
}

/// Provider groups sit on one shared glass pane. Light surface fills preserve
/// hierarchy without stacking a second thick sheet over the entire card.
struct GlassCard: ViewModifier {
    static let cornerRadius: CGFloat = 22

    let health: UsageHealth
    let solidFallback: Bool

    init(health: UsageHealth, solidFallback: Bool) {
        self.health = health
        self.solidFallback = solidFallback
    }

    func body(content: Content) -> some View {
        if solidFallback {
            content.background(solidBackground)
        } else {
            content.glassGroup(
                RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous),
                solid: false
            )
        }
    }

    private var solidBackground: some View {
        let shape = RoundedRectangle(
            cornerRadius: Self.cornerRadius,
            style: .continuous
        )
        return ZStack {
            shape.fill(UsagePalette.solidSurface)
            if let tint = UsagePalette.solidTint(for: health) {
                shape.fill(tint)
            }
            shape.strokeBorder(UsagePalette.solidEdge, lineWidth: 0.5)
        }
    }
}

/// A panel surface that is not a provider card: the footer bar and its button
/// pill, a settings group, a plan badge. Liquid Glass in `shape`, or an opaque
/// fill when Solid. Every glass effect in the app is drawn here or in
/// `GlassCard`, so Reduce Transparency can switch it all off.
struct GlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let solid: Bool
    let glass: Glass
    let solidFill: Color
    let solidEdge: Bool

    func body(content: Content) -> some View {
        if solid {
            content.background {
                ZStack {
                    shape.fill(solidFill)
                    if solidEdge {
                        shape.strokeBorder(UsagePalette.solidEdge, lineWidth: 0.5)
                    }
                }
            }
        } else {
            content.glassEffect(glass, in: shape)
        }
    }
}

enum GlassCorners {
    static let panelRadius: CGFloat = 36
    static let groupRadius: CGFloat = 22

    static var panel: RoundedRectangle {
        RoundedRectangle(cornerRadius: panelRadius, style: .continuous)
    }
}

extension View {
    func glassSurface<S: InsettableShape>(
        _ shape: S,
        solid: Bool,
        glass: Glass = .regular,
        solidFill: Color = UsagePalette.solidSurface,
        solidEdge: Bool = true
    ) -> some View {
        modifier(GlassSurface(
            shape: shape,
            solid: solid,
            glass: glass,
            solidFill: solidFill,
            solidEdge: solidEdge
        ))
    }

    /// An inlay defines a group without adding another refraction pass.
    func glassGroup<S: InsettableShape>(_ shape: S, solid: Bool) -> some View {
        background {
            ZStack {
                shape.fill(solid ? UsagePalette.solidSurface : UsagePalette.liquidInlay)
                shape.strokeBorder(solid ? UsagePalette.solidEdge : UsagePalette.liquidInlayEdge, lineWidth: 0.5)
            }
        }
    }

    /// Geometry is shared by the material and its content. Deliberately clip
    /// before the material so the renderer can still draw its rim and shadow.
    func clippedToGlassPanel() -> some View {
        clipShape(GlassCorners.panel)
    }

    /// Solid paints its own backing. In Liquid there is no color wash or
    /// popover material between the system glass and the window behind us.
    @ViewBuilder
    func panelBackground(solid: Bool, level: LiquidGlassLevel = .clear) -> some View {
        let outline = GlassCorners.panel
        if solid {
            self.background(UsagePalette.solidPanel, in: outline)
                .clippedToGlassPanel()
        } else {
            self.clippedToGlassPanel()
                .glassEffect(level.material, in: outline)
        }
    }

    /// A glass button, or a plain bordered one in Solid.
    @ViewBuilder
    func glassButtonStyle(solid: Bool) -> some View {
        if solid {
            buttonStyle(.bordered)
        } else {
            buttonStyle(.glass)
        }
    }
}

private enum GlassAccessibilityOverride: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
    // Inject only in isolated render tests. Real views follow the OS setting.
    var glassAccessibilityOverride: Bool? {
        get { self[GlassAccessibilityOverride.self] }
        set { self[GlassAccessibilityOverride.self] = newValue }
    }
}

@propertyWrapper
struct GlassAccessibility: DynamicProperty {
    @Environment(\.accessibilityReduceTransparency) private var system
    @Environment(\.glassAccessibilityOverride) private var testingOverride

    var wrappedValue: Bool { testingOverride ?? system }
}

/// These are native materials, not an opacity slider over the finished view.
enum LiquidGlassLevel: String, CaseIterable, Sendable {
    case clear, balanced, frosted

    static let defaultSelection: Self = .clear

    var title: String {
        switch self {
        case .clear: "Clear"
        case .balanced: "Balanced"
        case .frosted: "Frosted"
        }
    }

    var sliderPosition: Double {
        switch self {
        case .clear: 0
        case .balanced: 1
        case .frosted: 2
        }
    }

    init(sliderPosition: Double) {
        switch sliderPosition {
        case ..<0.5: self = .clear
        case ..<1.5: self = .balanced
        case 1.5...: self = .frosted
        default: self = Self.defaultSelection
        }
    }

    @MainActor
    var material: Glass {
        switch self {
        case .clear: .clear
        case .balanced: .regular
        case .frosted: .regular.tint(Color(nsColor: .windowBackgroundColor).opacity(0.22))
        }
    }
}
