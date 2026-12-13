import AppKit
import Foundation

/// Watches Low Power Mode, the thermal state and the display, and tells the
/// store when the Mac wakes or when refreshing becomes allowed again. It only
/// observes: it changes none of those settings.
@MainActor
final class SystemRefreshGate: RefreshGate {
    /// Read fresh on every use. A notification that never arrives (a display
    /// that slept during a fast user switch) cannot leave the gate closed.
    var conditions: RefreshConditions { read() }
    var onTrigger: (@MainActor (RefreshTrigger) -> Void)?

    private let read: @MainActor () -> RefreshConditions
    /// What the last notification saw, to tell a change from a repeat.
    private var lastSeen: RefreshConditions

    /// Held for the life of the app, which is the life of the gate.
    private var observers: [any NSObjectProtocol] = []

    init(
        processInfo: ProcessInfo = .processInfo,
        displayAsleep: @escaping @MainActor () -> Bool = {
            CGDisplayIsAsleep(CGMainDisplayID()) != 0
        }
    ) {
        let read: @MainActor () -> RefreshConditions = {
            RefreshConditions(
                lowPowerMode: processInfo.isLowPowerModeEnabled,
                thermalState: processInfo.thermalState,
                displayAsleep: displayAsleep()
            )
        }
        self.read = read
        lastSeen = read()

        observe(.NSProcessInfoPowerStateDidChange)
        observe(ProcessInfo.thermalStateDidChangeNotification)

        let workspace = NSWorkspace.shared.notificationCenter
        observe(NSWorkspace.screensDidSleepNotification, on: workspace)
        observe(NSWorkspace.screensDidWakeNotification, on: workspace, isWake: true)
        observe(NSWorkspace.didWakeNotification, on: workspace, isWake: true)
    }

    private func observe(
        _ name: Notification.Name,
        on center: NotificationCenter = .default,
        isWake: Bool = false
    ) {
        observers.append(center.addObserver(
            forName: name,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.apply(isWake: isWake)
            }
        })
    }

    private func apply(isWake: Bool) {
        let before = lastSeen
        let now = read()
        lastSeen = now
        if let trigger = RefreshPolicy.trigger(from: before, to: now, isWake: isWake) {
            onTrigger?(trigger)
        }
    }
}
