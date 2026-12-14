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
    @Test func builtInPagesRemainAvailableWithoutProviders() {
        #expect(SettingsDestination.general.validated(in: []) == .general)
        #expect(SettingsDestination.tools.validated(in: []) == .tools)
    }
}
