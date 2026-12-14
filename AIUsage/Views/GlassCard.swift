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
    static let cornerRadius: CGFloat = GlassCorners.groupRadius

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
    static let panelRadius: CGFloat = 44
    static let groupRadius: CGFloat = 25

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
                .overlay {
                    outline.strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.34), .primary.opacity(0.13)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
        }
    }

    func glassButtonStyle(solid: Bool) -> some View {
        buttonStyle(TactileButtonStyle(presentation: .pill(solid: solid)))
    }
}

/// Shared hover and press feedback for buttons without adding a second hit target.
struct TactileButtonStyle: ButtonStyle {
    enum Presentation { case icon, link, pill(solid: Bool) }
    var presentation: Presentation = .icon

    func makeBody(configuration: Configuration) -> some View {
        TactileButtonLabel(configuration: configuration, presentation: presentation)
    }
}

private struct TactileButtonLabel: View {
    let configuration: ButtonStyleConfiguration
    let presentation: TactileButtonStyle.Presentation
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var pressed: Bool { enabled && configuration.isPressed }
    private var hoveringEnabled: Bool { enabled && hovering }

    var body: some View {
        styledLabel
            .background {
                Capsule().fill(.primary.opacity(pressed ? 0.14 : hoveringEnabled ? 0.07 : 0))
            }
            .scaleEffect(reduceMotion ? 1 : pressed ? 0.95 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: pressed ? 0.09 : 0.18), value: pressed)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: hoveringEnabled)
            .opacity(enabled ? 1 : 0.5)
            .contentShape(Capsule())
            .onHover { hovering = $0 }
    }

    @ViewBuilder private var styledLabel: some View {
        switch presentation {
        case .icon:
            configuration.label
        case .link:
            configuration.label
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 4)
                .padding(.vertical, 3)
        case let .pill(solid):
            configuration.label
                .font(.caption.weight(.medium))
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .glassSurface(Capsule(), solid: solid, glass: .regular.interactive(),
                              solidFill: UsagePalette.solidControl)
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
    case crystal, clear, light, balanced, soft, frosted, deepFrost

    static let defaultSelection: Self = .clear
    static let sliderRange: ClosedRange<Double> = 0...6

    var title: String {
        switch self {
        case .crystal: "Crystal"
        case .clear: "Clear"
        case .light: "Light"
        case .balanced: "Balanced"
        case .soft: "Soft"
        case .frosted: "Frosted"
        case .deepFrost: "Deep Frost"
        }
    }

    var sliderPosition: Double {
        Double(Self.allCases.firstIndex(of: self) ?? 1)
    }

    init(sliderPosition: Double) {
        guard !sliderPosition.isNaN else { self = Self.defaultSelection; return }
        let clamped = min(Self.sliderRange.upperBound, max(Self.sliderRange.lowerBound, sliderPosition))
        self = Self.allCases[Int(clamped.rounded())]
    }

    enum BaseMaterial { case clear, regular }

    var baseMaterial: BaseMaterial { sliderPosition < 3 ? .clear : .regular }

    var tintStrength: Double {
        switch self {
        case .crystal: 0
        case .clear: 0.08
        case .light: 0.17
        case .balanced: 0
        case .soft: 0.14
        case .frosted: 0.28
        case .deepFrost: 0.46
        }
    }

    @MainActor
    var material: Glass {
        let base: Glass = baseMaterial == .clear ? .clear : .regular
        return tintStrength == 0 ? base : base.tint(Color(nsColor: .windowBackgroundColor).opacity(tintStrength))
    }
}
