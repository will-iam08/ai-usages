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

/// The panel's card: Liquid Glass tinted by how much of the limit is left, or
/// an opaque card with the same tint when Reduce Transparency is on.
struct GlassCard: ViewModifier {
    static let cornerRadius: CGFloat = 18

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
            content.glassEffect(
                .regular.tint(UsagePalette.glassTint(for: health)),
                in: .rect(cornerRadius: Self.cornerRadius)
            )
        }
    }

    private var solidBackground: some View {
        let shape = RoundedRectangle(
            cornerRadius: Self.cornerRadius,
            style: .continuous
        )
        return ZStack {
            shape.fill(Color(nsColor: .windowBackgroundColor))
            if let tint = UsagePalette.solidTint(for: health) {
                shape.fill(tint)
            }
            shape.strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5)
        }
    }
}

/// How much Liquid Glass the panel uses. Solid is the look the panel already
/// falls back to when Reduce Transparency is on.
enum GlassStyleOption: String, CaseIterable, Identifiable, Sendable {
    case liquid
    case solid

    var id: Self { self }

    var title: String {
        switch self {
        case .liquid: "Liquid Glass"
        case .solid: "Solid"
        }
    }

    func usesSolidCards(reduceTransparency: Bool) -> Bool {
        self == .solid || reduceTransparency
    }
}
