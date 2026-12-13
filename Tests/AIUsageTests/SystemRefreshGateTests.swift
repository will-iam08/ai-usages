import AppKit
import Foundation
import Testing

@testable import AIUsage

@MainActor
@Suite("System refresh gate")
struct SystemRefreshGateTests {
    private final class Display {
        var asleep = true
    }

    @Test func conditionsFollowTheDisplayWithoutAnyNotification() {
        let display = Display()
        let gate = SystemRefreshGate(displayAsleep: { display.asleep })
        #expect(gate.conditions.displayAsleep)

        // No screensDidWake was ever delivered, as after a fast user switch.
        display.asleep = false
        #expect(!gate.conditions.displayAsleep)
    }

    @Test(.disabled(if: ProcessInfo.processInfo.isLowPowerModeEnabled, "Low Power Mode keeps the gate closed"))
    func aSystemWakeFiresAWakeEvenWhenScreensDidWakeNeverArrives() async throws {
        let display = Display()
        let gate = SystemRefreshGate(displayAsleep: { display.asleep })
        var triggers: [RefreshTrigger] = []
        gate.onTrigger = { triggers.append($0) }

        display.asleep = false
        NSWorkspace.shared.notificationCenter.post(
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        for _ in 0..<100 where triggers.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(triggers == [.wake])
    }
}
