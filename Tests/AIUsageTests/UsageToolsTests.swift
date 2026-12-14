import Foundation
import Testing

@testable import AIUsage

@Suite("Read-only Tools")
struct UsageToolsTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let fm = FileManager.default

    @Test func theTightestFreshResetWindowWins() {
        let state = ProviderState(provider: .claude, snapshot: ProviderSnapshot(
            provider: .claude, planName: nil, windows: [
                .init(kind: .session, usedPercent: 18, resetsAt: now.addingTimeInterval(1000)),
                .init(kind: .weekly, usedPercent: 98, resetsAt: now.addingTimeInterval(2000)),
                .init(kind: .claudePool, usedPercent: 100, resetsAt: now.addingTimeInterval(4000)),
                .init(kind: .daily, usedPercent: .nan, resetsAt: now.addingTimeInterval(3000))
            ], fetchedAt: now.addingTimeInterval(-20)
        ))
        let output = LocalQuotaHeadroom.readings(from: [state], tracked: [.claude], now: now, maxAge: 120)
        #expect(output.count == 1)
        #expect(output.first?.kind == .weekly)
        #expect(output.first?.remaining == 2)
    }

    @Test func expiredWrongAccountFutureOrUntrackedReadingsAreNotRecommended() {
        func state(_ fetchedAt: Date, _ reset: Date, provider: ProviderID = .codex) -> ProviderState {
            ProviderState(provider: .codex, snapshot: ProviderSnapshot(
                provider: provider, planName: nil, windows: [.init(kind: .session, usedPercent: 22, resetsAt: reset)],
                fetchedAt: fetchedAt
            ))
        }
        #expect(LocalQuotaHeadroom.readings(from: [
            state(now.addingTimeInterval(-130), now.addingTimeInterval(100)),
            state(now.addingTimeInterval(1), now.addingTimeInterval(100)),
            state(now, now),
            state(now, now.addingTimeInterval(100), provider: .claude)
        ], tracked: [.codex], now: now, maxAge: 120).isEmpty)
        #expect(LocalQuotaHeadroom.readings(from: [state(now, now.addingTimeInterval(100))],
                                           tracked: [.claude], now: now, maxAge: 120).isEmpty)
    }

    @Test func scannerDoesNotFollowLinksOrIncludeOrdinaryBuildFolders() throws {
        let fixture = try setup()
        defer { try? fm.removeItem(at: fixture.root) }
        let project = fixture.project
        try Data().write(to: project.appendingPathComponent("next.config.mjs"))
        try Data().write(to: project.appendingPathComponent("Package.swift"))
        let external = fixture.root.appendingPathComponent("external")
        try fm.createDirectory(at: external.appendingPathComponent("cache"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: project.appendingPathComponent(".next"), withDestinationURL: external)
        try fm.createDirectory(at: project.appendingPathComponent("build"), withIntermediateDirectories: true)
        try fm.createDirectory(at: project.appendingPathComponent(".build/checkouts"), withIntermediateDirectories: true)
        try fm.createDirectory(at: project.appendingPathComponent(".build/arm64-apple-macosx/debug"), withIntermediateDirectories: true)
        let rows = BuildCleanupPreview.scan(folder: project, allowTemporaryFixture: true)
        #expect(rows.map(\.title) == ["Swift debug products"])
        #expect(fm.fileExists(atPath: external.appendingPathComponent("cache").path))
    }

    @Test func revealRequiresTheSameFolderAndScanDoesNotModifyFixture() throws {
        let fixture = try setup()
        defer { try? fm.removeItem(at: fixture.root) }
        let project = fixture.project
        try Data().write(to: project.appendingPathComponent("next.config.ts"))
        let cache = project.appendingPathComponent(".next/cache")
        try fm.createDirectory(at: cache, withIntermediateDirectories: true)
        let data = Data(repeating: 13, count: 8192)
        let output = cache.appendingPathComponent("generated.bin")
        try data.write(to: output)
        let row = try #require(BuildCleanupPreview.scan(folder: project, allowTemporaryFixture: true).first)
        #expect(row.allocatedBytes > 0)
        #expect(try Data(contentsOf: output) == data)
        #expect(BuildCleanupPreview.revealable(row, inside: project))
        #expect(!BuildCleanupPreview.revealable(row, inside: fixture.root.appendingPathComponent("project-sibling")))
        try fm.moveItem(at: cache, to: fixture.root.appendingPathComponent("moved-cache"))
        try fm.createDirectory(at: cache, withIntermediateDirectories: true)
        #expect(!BuildCleanupPreview.revealable(row, inside: project))
    }

    @Test func missingMarkerPrivatePathAndProtectedRootStayOutOfPreview() throws {
        let fixture = try setup()
        defer { try? fm.removeItem(at: fixture.root) }
        let cache = fixture.project.appendingPathComponent(".next/cache")
        try fm.createDirectory(at: cache, withIntermediateDirectories: true)
        #expect(BuildCleanupPreview.scan(folder: fixture.project, allowTemporaryFixture: true).isEmpty)
        #expect(BuildCleanupPreview.scan(folder: fm.homeDirectoryForCurrentUser).isEmpty)
        #expect(BuildCleanupPreview.scan(folder: URL(fileURLWithPath: "/")).isEmpty)
        let privateFolder = fixture.project.appendingPathComponent(".codex")
        try fm.createDirectory(at: privateFolder.appendingPathComponent(".next/cache"), withIntermediateDirectories: true)
        try Data().write(to: privateFolder.appendingPathComponent("next.config.ts"))
        #expect(BuildCleanupPreview.scan(folder: privateFolder, allowTemporaryFixture: true).isEmpty)
    }

    private func setup() throws -> (root: URL, project: URL) {
        // Use /tmp under a dedicated, uniquely named synthetic test folder.
        let root = URL(fileURLWithPath: "/tmp", isDirectory: true)
            .appendingPathComponent("ai-usages-tests-\(UUID())", isDirectory: true)
        let project = root.appendingPathComponent("project", isDirectory: true)
        try fm.createDirectory(at: project, withIntermediateDirectories: true)
        return (root, project)
    }
}
