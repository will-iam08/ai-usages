import AppKit
import SwiftUI

enum UsagePalette {
    static let accent = Color(nsColor: .systemBlue)
    static let normalUsage = Color(nsColor: .systemTeal)
    static let success = Color(nsColor: .systemGreen)
    static let warning = Color(nsColor: .systemOrange)
    static let critical = Color(nsColor: .systemRed)

    /// The glass tint for a card, by how much of its limit is left. Healthy
    /// and unknown cards stay untinted.
    static func glassTint(for health: UsageHealth) -> Color? {
        switch health {
        case .low: warning.opacity(0.22)
        case .critical: critical.opacity(0.28)
        case .healthy, .unknown: nil
        }
    }

    /// The same hues for the opaque fallback, which has no glass to colour.
    static func solidTint(for health: UsageHealth) -> Color? {
        switch health {
        case .low: warning.opacity(0.12)
        case .critical: critical.opacity(0.12)
        case .healthy, .unknown: nil
        }
    }
}
