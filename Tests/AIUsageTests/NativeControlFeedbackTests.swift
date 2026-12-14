import Testing

@testable import AIUsage

@Suite("Native control feedback")
struct NativeControlFeedbackTests {
    @Test func selectionPulsesButSliderGeometryDoesNotMove() {
        #expect(NativeControlMotion.selection.activationScale < 1)
        #expect(NativeControlMotion.slider.activationScale == 1)
        #expect(NativeControlMotion.slider.highlight > 0)
        #expect(NativeControlMotion.pressDuration + NativeControlMotion.releaseDuration < 0.3)
    }
}
