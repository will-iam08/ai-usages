import AppKit
import Testing
@testable import AIUsage

@Suite struct LaunchOptionsTests {
    @Test func noArgumentsChangeNothing() {
        let options = LaunchOptions(arguments: ["/Applications/AI Usages.app/Contents/MacOS/AIUsage"])
        #expect(options == LaunchOptions())
        #expect(!options.showPanel)
        #expect(options.appearance == nil)
    }

    @Test func showPanelAndAppearance() {
        let dark = LaunchOptions(arguments: ["AIUsage", "--show-panel", "--appearance", "dark"])
        #expect(dark.showPanel)
        #expect(dark.appearance == .dark)
        #expect(dark.appearance?.name == .darkAqua)

        let light = LaunchOptions(arguments: ["AIUsage", "--appearance", "light"])
        #expect(!light.showPanel)
        #expect(light.appearance == .light)
        #expect(light.appearance?.name == .aqua)
    }

    @Test func showSettingsOpensSettingsInsteadOfTheDashboard() {
        let options = LaunchOptions(arguments: ["AIUsage", "--show-settings", "--appearance", "dark"])
        #expect(options.showSettings)
        #expect(!options.showPanel)
        #expect(options.appearance == .dark)
        #expect(!LaunchOptions(arguments: ["AIUsage", "--show-panel"]).showSettings)
        #expect(!LaunchOptions(arguments: ["--show-settings"]).showSettings)
    }

    @Test func unknownOrIncompleteArgumentsAreIgnored() {
        #expect(LaunchOptions(arguments: ["AIUsage", "--appearance"]).appearance == nil)
        #expect(LaunchOptions(arguments: ["AIUsage", "--appearance", "sepia"]).appearance == nil)
        #expect(LaunchOptions(arguments: ["AIUsage", "--bogus", "dark"]) == LaunchOptions())
        // A missing value does not swallow the flag after it.
        let options = LaunchOptions(arguments: ["AIUsage", "--appearance", "--show-panel"])
        #expect(options.showPanel)
        #expect(options.appearance == nil)
        // The program name is never an option.
        #expect(!LaunchOptions(arguments: ["--show-panel"]).showPanel)
    }
    @Test func opensToolsDirectly() {
        let options = LaunchOptions(arguments: ["AIUsage", "--show-tools"])
        #expect(options.showTools)
        #expect(!options.showPanel)
        #expect(!options.showSettings)
    }
}
