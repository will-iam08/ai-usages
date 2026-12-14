import AppKit
import SwiftUI

/// How far through a limit a window is, by the share used. The cut-offs are
/// `UsageHealth`'s, so a bar, its number and its card change together.
enum UsageBand: Equatable, Sendable {
    case normal, warning, critical

    init(usedPercent: Double) {
        switch usedPercent {
        case 85...: self = .critical
        case 60..<85: self = .warning
        default: self = .normal
        }
    }
}

enum UsagePalette {
    static let accent = Color(nsColor: .systemBlue)
    static let success = Color(nsColor: .systemGreen)
    static let warning = Color(nsColor: .systemOrange)
    static let critical = Color(nsColor: .systemRed)

    /// Warmer and brighter than the system orange and red, which turn to mud
    /// when tinted into dark glass.
    static let amber = Color(red: 1.0, green: 0.74, blue: 0.22)
    static let coral = Color(red: 1.0, green: 0.30, blue: 0.38)

    /// Use macOS semantic colors rather than a permanent neon gradient.
    static func barColor(for band: UsageBand) -> Color {
        switch band {
        case .normal: accent
        case .warning: warning
        case .critical: critical
        }
    }

    static func healthIndicator(for health: UsageHealth) -> Color? {
        switch health {
        case .low: warning
        case .critical: critical
        case .healthy, .unknown: nil
        }
    }

    static let liquidInlay = adaptive(light: (1, 1, 1), dark: (1, 1, 1), lightAlpha: 0.25, darkAlpha: 0.085)
    static let liquidInlayEdge = adaptive(light: (0, 0, 0), dark: (1, 1, 1), lightAlpha: 0.11, darkAlpha: 0.17)

    /// The opaque look: flat fills that never let the desktop through. Cards,
    /// bars and groups sit on the panel in a lighter shade (white in light
    /// mode), so each reads as its own surface.
    static let solidPanel = adaptive(light: (0.93, 0.94, 0.97), dark: (0.10, 0.11, 0.14))
    static let solidSurface = adaptive(light: (1, 1, 1), dark: (0.16, 0.17, 0.21))
    static let solidControl = Color.primary.opacity(0.1)
    static let solidEdge = Color.primary.opacity(0.15)

    private static func adaptive(
        light: (CGFloat, CGFloat, CGFloat),
        dark: (CGFloat, CGFloat, CGFloat),
        lightAlpha: CGFloat = 1,
        darkAlpha: CGFloat = 1
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let rgb = isDark ? dark : light
            return NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: isDark ? darkAlpha : lightAlpha)
        })
    }

    /// The same hues for the opaque fallback, which has no glass to colour.
    static func solidTint(for health: UsageHealth) -> Color? {
        switch health {
        case .low: amber.opacity(0.14)
        case .critical: coral.opacity(0.14)
        case .healthy, .unknown: nil
        }
    }
}
