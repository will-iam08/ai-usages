import Foundation

@MainActor
final class AppServices {
    let preferences: AppPreferences
    let store: UsageStore
    let launchAtLogin: LaunchAtLoginController
    let sharing: UsageSharingController

    init(defaults: UserDefaults = .standard) {
        let preferences = AppPreferences(defaults: defaults)
        self.preferences = preferences
        store = UsageStore(
            refreshInterval: preferences.refreshInterval,
            trackedProviderIDs: preferences.trackedProviderIDs,
            gate: SystemRefreshGate()
        )
        sharing = UsageSharingController(store: store, preferences: preferences)
        launchAtLogin = LaunchAtLoginController()
    }
}
