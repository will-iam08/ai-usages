import Foundation
import Testing

/// Scans the app's own sources. These are regression guards for the design's
/// anti-goals (no updater, no refresh or write paths, no stray network hosts),
/// not behaviour tests.
enum SourceTree {
    /// The package root, found from this file: Tests/AIUsageTests/<file>.
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    /// Every Swift file the app is built from.
    static func appSources() -> [URL] {
        let directory = root.appendingPathComponent("AIUsage")
        let walker = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)
        return (walker?.allObjects as? [URL] ?? [])
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.path < $1.path }
    }

    static var manifest: URL { root.appendingPathComponent("Package.swift") }

    /// `path:line: text` for each line of `urls` matching `pattern`.
    static func matches(_ pattern: String, in urls: [URL]) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return ["invalid pattern: \(pattern)"]
        }
        var hits: [String] = []
        for url in urls {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let relative = url.path.replacingOccurrences(of: root.path + "/", with: "")
            for (index, line) in text.components(separatedBy: "\n").enumerated() {
                let range = NSRange(line.startIndex..., in: line)
                if regex.firstMatch(in: line, range: range) != nil {
                    hits.append("\(relative):\(index + 1): \(line.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
        return hits
    }

    /// `path:line` and the first capture group of every match of `pattern`.
    static func captures(_ pattern: String, in urls: [URL]) -> [(at: String, value: String)] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var found: [(at: String, value: String)] = []
        for url in urls {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let relative = url.path.replacingOccurrences(of: root.path + "/", with: "")
            for (index, line) in text.components(separatedBy: "\n").enumerated() {
                let range = NSRange(line.startIndex..., in: line)
                for match in regex.matches(in: line, range: range) where match.numberOfRanges > 1 {
                    if let captured = Range(match.range(at: 1), in: line) {
                        found.append(("\(relative):\(index + 1)", String(line[captured])))
                    }
                }
            }
        }
        return found
    }
}

@Suite struct SourceHygieneTests {
    /// Guards the scanner itself: a scan of zero files would pass every guard.
    @Test func scannerSeesTheAppSources() {
        #expect(SourceTree.appSources().count >= 60)
    }

    @Test func noUpdaterOrAutoLoginItem() {
        let hits = SourceTree.matches(
            #"Sparkle|UpdateController|SPUStandardUpdaterController|enableByDefaultIfNeeded"#,
            in: SourceTree.appSources() + [SourceTree.manifest]
        )
        #expect(hits.isEmpty, "found: \(hits)")
    }

    /// Credentials are read and nothing else: no token exchange, no write
    /// to another tool's Keychain item, no logging that could echo a secret.
    @Test func noRefreshOrWritePrimitives() {
        let sources = SourceTree.appSources()
        let primitives = SourceTree.matches(
            #"grant_type|grantType|client_secret|clientSecret|add-generic-password|delete-generic-password|INSERT OR REPLACE|\bprint\(|NSLog|os_log|Logger\("#,
            in: sources
        )
        // The shared reading file is the app's own, and the one thing it writes.
        let writers = SourceTree.matches(
            #"writeText\("#,
            in: sources.filter { $0.lastPathComponent != "UsageShareFile.swift" }
        )
        #expect(primitives.isEmpty, "found: \(primitives)")
        #expect(writers.isEmpty, "found: \(writers)")
    }

    /// The app talks to each provider's usage endpoint and to nobody else.
    /// A host that is not listed is deleted refresh code, or earns a reason
    /// here.
    @Test func everyGlassSurfaceGoesThroughTheStyleAwareModifiers() {
        // The Style switch can only turn glass off where GlassCard.swift draws
        // it. A glass effect or glass button written anywhere else would stay
        // glass in Solid.
        let elsewhere = SourceTree.appSources()
            .filter { $0.lastPathComponent != "GlassCard.swift" }

        #expect(SourceTree.matches(#"\.glassEffect\(|buttonStyle\(\.glass"#, in: elsewhere) == [])
    }

    @Test func onlyUsageHosts() {
        let allowed: Set<String> = [
            "api.anthropic.com",                    // Claude Code usage
            "chatgpt.com",                          // Codex usage
            "cloudcode-pa.googleapis.com",          // Antigravity plan and quota
            "daily-cloudcode-pa.googleapis.com",    // Antigravity quota counters
            "server.codeium.com",                   // Devin usage
            "api.github.com",                       // Copilot usage
            #"q.\(region).amazonaws.com"#,          // Kiro usage, region checked by KiroAuthStore
            "api2.cursor.sh",                       // Cursor usage
            "cli-chat-proxy.grok.com",              // Grok usage
            "api.z.ai",                             // Z.ai usage
            "open.bigmodel.cn",                     // Z.ai usage, China region
            "api.commandcode.ai",                   // Command Code usage
            "tokenharbor.ai",                       // Token Harbor usage
            "127.0.0.1",                            // Antigravity's own local server
            "localhost"
        ]
        // `AppLinks.swift` holds links the user opens in a browser.
        let sources = SourceTree.appSources().filter { $0.lastPathComponent != "AppLinks.swift" }
        let strangers = SourceTree.captures(#"://([A-Za-z0-9._\\()-]+)"#, in: sources)
            .filter { !allowed.contains($0.value) }
            .map { "\($0.at): \($0.value)" }
        #expect(strangers.isEmpty, "hosts outside the allowlist: \(strangers)")
    }
}
