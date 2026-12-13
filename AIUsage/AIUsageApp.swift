import AppKit
import SwiftUI

@main
struct AIUsageApp: App {
    @NSApplicationDelegateAdaptor(AIUsageAppDelegate.self)
    private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AIUsageAppDelegate: NSObject, NSApplicationDelegate {
    let services: AppServices
    private var menuBarController: MenuBarController?

    override init() {
        services = AppServices(
            defaults: Self.isRunningTests ? Self.testHostDefaults() : .standard
        )
        super.init()
    }

    /// Opening the app again (Finder, `open`) shows the panel. On a Mac with a
    /// notch, macOS hides a menu bar item that does not fit, so this is the
    /// way in when the item is out of sight.
    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        menuBarController?.showDashboard()
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !Self.isRunningTests else { return }

        let options = LaunchOptions(arguments: CommandLine.arguments)
        if let appearance = options.appearance {
            NSApp.appearance = NSAppearance(named: appearance.name)
        }

        let services = self.services
        let menuBarController = MenuBarController(
            store: services.store,
            preferences: services.preferences,
            launchAtLogin: services.launchAtLogin,
            sharing: services.sharing
        )
        menuBarController.start()
        self.menuBarController = menuBarController
        services.sharing.start()
        installMainMenu()

        if options.showPanel {
            // The status item needs a moment to be laid out before a popover
            // can hang from it.
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                menuBarController.showDashboard()
            }
        }

        Task {
            await services.store.refresh()
            services.preferences.configureDefaultMenuBarProviders(
                availableItemsByProvider:
                    services.store.availableMenuBarItemsByProvider
            )
            if !services.preferences.hasCompletedInitialSetup {
                menuBarController.showSettings()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        services.sharing.stop()
        menuBarController?.stop()
        menuBarController = nil
    }

    @objc
    private func openSettings(_ sender: Any?) {
        menuBarController?.showSettings()
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "AI Usage")

        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(openSettings(_:)),
            keyEquivalent: ","
        )
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: "Quit AI Usage",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = NSApplication.shared
        appMenu.addItem(quitItem)

        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        NSApplication.shared.mainMenu = mainMenu
    }

    /// The test host shares the app's bundle identifier, so it must never
    /// migrate or rewrite the settings of the installed app.
    private static func testHostDefaults() -> UserDefaults {
        let suiteName = "com.burakgon.aiusage.test-host"
        // A suite name distinct from the bundle identifier always succeeds.
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    private static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }}
