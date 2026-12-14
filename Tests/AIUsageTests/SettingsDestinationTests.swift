import Testing

@testable import AIUsage

@Suite("Settings sidebar")
struct SettingsDestinationTests {
    @Test func aRemovedProviderReturnsToGeneral() {
        #expect(SettingsDestination.provider(.claude).validated(in: [.codex]) == .general)
    }

    @Test func aProviderThatRemainsInstalledStaysSelected() {
        #expect(SettingsDestination.provider(.codex).validated(in: [.claude, .codex]) == .provider(.codex))
    }
    @Test func switchingTabsSkipsMotionForReduceMotionAndSameTab() {
        #expect(SettingsTabMotion.animates(from: .general, to: .provider(.codex), reduceMotion: false))
        #expect(!SettingsTabMotion.animates(from: .general, to: .provider(.codex), reduceMotion: true))
        #expect(!SettingsTabMotion.animates(from: .general, to: .general, reduceMotion: false))
        #expect(SettingsTabMotion.duration < 0.3)
    }
}
