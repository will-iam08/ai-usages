import Foundation
import Testing
@testable import AIUsage

@Suite struct RefreshPolicyTests {
    private let policy = RefreshPolicy()
    private let open = RefreshConditions()

    private func shut(
        lowPower: Bool = false,
        thermal: ProcessInfo.ThermalState = .nominal,
        asleep: Bool = false
    ) -> RefreshConditions {
        RefreshConditions(
            lowPowerMode: lowPower,
            thermalState: thermal,
            displayAsleep: asleep
        )
    }

    /// Every way the gate can be closed.
    private var closedGates: [RefreshConditions] {
        [
            shut(lowPower: true),
            shut(asleep: true),
            shut(thermal: .serious),
            shut(thermal: .critical),
            shut(lowPower: true, thermal: .critical, asleep: true)
        ]
    }

    @Test func launchAndManualIgnoreTheGate() {
        for conditions in closedGates + [open] {
            for trigger in [RefreshTrigger.launch, .manual] {
                for since in [nil, 0, 5, 3600] as [TimeInterval?] {
                    #expect(policy.shouldRefresh(
                        trigger,
                        conditions: conditions,
                        sinceLastRefresh: since
                    ))
                }
            }
        }
    }

    @Test func scheduledNeedsAnOpenGate() {
        #expect(policy.shouldRefresh(.scheduled, conditions: open, sinceLastRefresh: 300))
        // Warm is not hot: .fair leaves the gate open.
        #expect(policy.shouldRefresh(
            .scheduled,
            conditions: shut(thermal: .fair),
            sinceLastRefresh: 300
        ))
        // The cadence is the person's interval, so it is never debounced.
        #expect(policy.shouldRefresh(.scheduled, conditions: open, sinceLastRefresh: 1))
        for conditions in closedGates {
            #expect(!policy.shouldRefresh(
                .scheduled,
                conditions: conditions,
                sinceLastRefresh: 300
            ))
        }
    }

    @Test func wakeNeedsOpenGateAndDebounces() {
        #expect(RefreshPolicy.wakeDebounce == 60)
        #expect(!policy.shouldRefresh(.wake, conditions: open, sinceLastRefresh: 59))
        #expect(policy.shouldRefresh(.wake, conditions: open, sinceLastRefresh: 60))
        #expect(policy.shouldRefresh(.wake, conditions: open, sinceLastRefresh: nil))
        for conditions in closedGates {
            #expect(!policy.shouldRefresh(.wake, conditions: conditions, sinceLastRefresh: nil))
            #expect(!policy.shouldRefresh(.wake, conditions: conditions, sinceLastRefresh: 600))
        }
    }

    @Test func conditionsClearedBehavesLikeWake() {
        #expect(!policy.shouldRefresh(.conditionsCleared, conditions: open, sinceLastRefresh: 59))
        #expect(policy.shouldRefresh(.conditionsCleared, conditions: open, sinceLastRefresh: 60))
        #expect(policy.shouldRefresh(.conditionsCleared, conditions: open, sinceLastRefresh: nil))
        for conditions in closedGates + [open] {
            for since in [nil, 0, 59, 60, 600] as [TimeInterval?] {
                #expect(
                    policy.shouldRefresh(
                        .conditionsCleared,
                        conditions: conditions,
                        sinceLastRefresh: since
                    ) == policy.shouldRefresh(
                        .wake,
                        conditions: conditions,
                        sinceLastRefresh: since
                    )
                )
            }
        }
    }

    @Test func aWakeOutranksTheGateOpening() {
        let asleep = shut(asleep: true)
        let lowPower = shut(lowPower: true)
        // Waking the display opens the gate too, but a wake waits for the
        // network, which a "conditions cleared" refresh would not.
        #expect(RefreshPolicy.trigger(from: asleep, to: open, isWake: true) == .wake)
        #expect(RefreshPolicy.trigger(from: lowPower, to: open, isWake: false) == .conditionsCleared)
        // A wake is a wake even when the gate stays shut.
        #expect(RefreshPolicy.trigger(
            from: asleep,
            to: shut(lowPower: true, asleep: true),
            isWake: true
        ) == .wake)
        // Closing, staying shut and staying open say nothing.
        #expect(RefreshPolicy.trigger(from: open, to: asleep, isWake: false) == nil)
        #expect(RefreshPolicy.trigger(from: open, to: open, isWake: false) == nil)
        #expect(RefreshPolicy.trigger(
            from: asleep,
            to: shut(lowPower: true, asleep: true),
            isWake: false
        ) == nil)
    }
}
