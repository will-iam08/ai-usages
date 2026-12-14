import AppKit
import SwiftUI

enum AIUsageBrand {
    static let name = "AI Usages"
}

@main
struct AIUsageApp: App {
    @NSApplicationDelegateAdaptor(AIUsageAppDelegate.self)
    private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { appDelegate.openSettings(nil) }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

@MainActor
final class AIUsageAppDelegate: NSObject, NSApplicationDelegate {
    let services: AppServices
    private var menuBarController: MenuBarController?
    private var waitingForQuitFade = false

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
        guard !waitingForQuitFade else { return false }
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

        if options.showPanel || options.showSettings || options.showTools {
            // The status item needs a moment to be laid out before the panel
            // can anchor to it.
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                if options.showTools {
                    menuBarController.showTools()
                } else if options.showSettings {
                    menuBarController.showSettings()
                } else {
                    menuBarController.showDashboard()
                }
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

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if waitingForQuitFade { return .terminateLater }
        guard let menuBarController, menuBarController.canAnimateQuit else { return .terminateNow }
        waitingForQuitFade = true
        menuBarController.animateQuit { [weak self, weak sender] in
            self?.waitingForQuitFade = false
            sender?.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        services.sharing.stop()
        menuBarController?.stop()
        menuBarController = nil
    }

    @objc
    fileprivate func openSettings(_ sender: Any?) {
        menuBarController?.showSettings()
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: AIUsageBrand.name)

        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(openSettings(_:)),
            keyEquivalent: ","
        )
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: "Quit \(AIUsageBrand.name)",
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
