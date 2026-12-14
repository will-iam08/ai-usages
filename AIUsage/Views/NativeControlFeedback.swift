import SwiftUI

/// Native pickers, switches, and checkboxes retain their actual system controls.
/// This modifier reacts to their value, so pointer and keyboard changes follow
/// the same feedback path without installing a competing gesture recognizer.
enum NativeControlMotion {
    case selection, slider

    var activationScale: CGFloat {
        switch self {
        case .selection: 0.965
        case .slider: 1  // The track must not move under the dragging pointer.
        }
    }

    var highlight: Double { self == .slider ? 0.10 : 0.15 }
    static let pressDuration: TimeInterval = 0.08
    static let releaseDuration: TimeInterval = 0.16
}

private struct ControlFeedbackFrame {
    var scale: CGFloat = 1
    var highlight: Double = 0
}

private struct NativeControlFeedback<Value: Equatable>: ViewModifier {
    let value: Value
    let motion: NativeControlMotion
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let hoverOpacity = hovered && enabled ? 0.065 : 0.0
        let activationScale = motion.activationScale
        let highlight = motion.highlight
        return Group {
            if reduceMotion || !enabled {
                decorateNativeControl(content, frame: ControlFeedbackFrame(), hoverOpacity: hoverOpacity)
            } else {
                content.keyframeAnimator(initialValue: ControlFeedbackFrame(), trigger: value) {
                    control, frame in
                    decorateNativeControl(control, frame: frame, hoverOpacity: hoverOpacity)
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        LinearKeyframe(activationScale, duration: NativeControlMotion.pressDuration)
                        CubicKeyframe(1, duration: NativeControlMotion.releaseDuration)
                    }
                    KeyframeTrack(\.highlight) {
                        LinearKeyframe(highlight, duration: NativeControlMotion.pressDuration)
                        CubicKeyframe(0, duration: NativeControlMotion.releaseDuration)
                    }
                }
            }
        }
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
    }


}

private func decorateNativeControl(
    _ content: some View, frame: ControlFeedbackFrame, hoverOpacity: Double
) -> some View {
    content
        .background {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.accentColor.opacity(
                    max(frame.highlight, hoverOpacity)
                ))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .scaleEffect(frame.scale)
}

extension View {
    func nativeControlFeedback<Value: Equatable>(
        _ value: Value, motion: NativeControlMotion = .selection
    ) -> some View {
        modifier(NativeControlFeedback(value: value, motion: motion))
    }
}
