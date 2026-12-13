import Foundation
import Testing

@Suite("Documentation")
struct DocumentationTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let docs = [
        "README.md", "PRODUCT.md", "CONTRIBUTING.md", "SECURITY.md",
        ".github/pull_request_template.md"
    ]

    private func text(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appending(path: path), encoding: .utf8)
    }

    @Test func docsOnlyNameScriptsThatExist() throws {
        var missing: [String] = []
        for doc in Self.docs {
            let body = try text(doc)
            for match in body.matches(of: #/scripts/[A-Za-z0-9_]+\.(?:sh|swift)/#) {
                let path = String(match.output)
                let url = Self.root.appending(path: path)
                if !FileManager.default.fileExists(atPath: url.path) {
                    missing.append("\(doc) names \(path)")
                }
            }
        }
        #expect(missing.isEmpty, "\(missing)")
    }

    @Test func docsDoNotPromiseWhatTheForkRemoved() throws {
        let removed = ["automatic updates", "over-the-air", "enabled by default and remains"]
        var found: [String] = []
        for doc in ["README.md", "PRODUCT.md"] {
            let body = try text(doc).lowercased()
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            for phrase in removed where body.contains(phrase) {
                found.append("\(doc): \(phrase)")
            }
        }
        #expect(found.isEmpty, "\(found)")
    }
}
