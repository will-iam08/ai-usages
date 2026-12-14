import Foundation

struct LocalQuotaHeadroom: Equatable, Identifiable {
    let provider: ProviderID
    let kind: QuotaKind
    let remaining: Double
    var id: ProviderID { provider }

    static func readings(
        from states: [ProviderState], tracked: Set<ProviderID>, now: Date, maxAge: TimeInterval
    ) -> [Self] {
        states.compactMap { state -> Self? in
            guard tracked.contains(state.provider), state.isToolInstalled != false,
                  state.failure == nil, !state.isRefreshing, let snapshot = state.snapshot,
                  snapshot.provider == state.provider else { return nil }
            let age = now.timeIntervalSince(snapshot.fetchedAt)
            guard (0...max(0, maxAge)).contains(age) else { return nil }
            let eligible = snapshot.windows.filter { window in
                [.session, .weekly, .daily].contains(window.kind)
                    && window.resetsAt.map { $0 > now } == true
                    && window.usedPercent.isFinite && (0...100).contains(window.usedPercent)
            }
            guard let limiting = eligible.max(by: { $0.usedPercent < $1.usedPercent }) else { return nil }
            return Self(provider: state.provider, kind: limiting.kind, remaining: 100 - limiting.usedPercent)
        }
        .sorted {
            if $0.remaining == $1.remaining { return $0.provider.rawValue < $1.provider.rawValue }
            return $0.remaining > $1.remaining
        }
    }
}

struct BuildArtifactPreview: Equatable, Identifiable, Sendable {
    let url: URL
    let title: String
    let identity: String?
    let allocatedBytes: Int64
    let isPartial: Bool
    var id: URL { url }
}

/// No file data is opened and nothing is written or removed. Only immediate,
/// known generated folders in a user-chosen project are measured.
enum BuildCleanupPreview {
    static let privateComponents: Set<String> = [
        "library", ".claude", ".codex", ".ssh", ".gnupg", ".config",
        ".gemini", ".cursor", ".copilot", ".kiro", ".git", ".aws", ".kube"
    ]

    private struct Rule {
        let path: [String]
        let title: String
        let markers: [String]
    }

    private static let rules = [
        Rule(path: [".build", "arm64-apple-macosx", "debug"], title: "Swift debug products", markers: ["Package.swift"]),
        Rule(path: [".build", "arm64-apple-macosx", "release"], title: "Swift release products", markers: ["Package.swift"]),
        Rule(path: [".build", "x86_64-apple-macosx", "debug"], title: "Swift Intel debug products", markers: ["Package.swift"]),
        Rule(path: [".build", "x86_64-apple-macosx", "release"], title: "Swift Intel release products", markers: ["Package.swift"]),
        Rule(path: [".next", "cache"], title: "Next.js cache", markers: ["next.config.js", "next.config.cjs", "next.config.mjs", "next.config.ts"]),
        Rule(path: [".turbo", "cache"], title: "Turborepo task cache", markers: ["turbo.json", "turbo.jsonc"]),
        Rule(path: [".pytest_cache"], title: "Python test cache", markers: ["pyproject.toml", "pytest.ini", "setup.cfg"])
    ]

    static func revealable(_ item: BuildArtifactPreview, inside folder: URL) -> Bool {
        guard let identity = item.identity else { return false }
        let root = folder.resolvingSymlinksInPath().standardizedFileURL
        guard item.url.pathComponents.starts(with: root.pathComponents),
              item.url.resolvingSymlinksInPath().standardizedFileURL.path == item.url.standardizedFileURL.path,
              let values = try? item.url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              values.isDirectory == true, values.isSymbolicLink == false else { return false }
        return directoryIdentity(item.url) == identity
    }

    private static func directoryIdentity(_ url: URL) -> String? {
        // Device plus inode, both from lstat-like metadata; no file reads.
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let inode = attributes[.systemFileNumber] as? NSNumber,
              let device = attributes[.systemNumber] as? NSNumber,
              let created = attributes[.creationDate] as? Date else { return nil }
        return "\(device):\(inode):\(created.timeIntervalSince1970)"
    }

    static func scan(
        folder: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser,
        allowTemporaryFixture: Bool = false,
        entryLimit: Int = 12_000, secondsPerFolder: Double = 0.7
    ) -> [BuildArtifactPreview] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isPackageKey, .isVolumeKey, .isUbiquitousItemKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard folder.isFileURL,
              let input = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              input.isDirectory == true, input.isSymbolicLink == false else { return [] }
        let root = folder.resolvingSymlinksInPath().standardizedFileURL
        let realHome = home.resolvingSymlinksInPath().standardizedFileURL
        guard root.path != realHome.path, root.pathComponents.count >= 3,
              (!["System", "Library", "private", "usr", "bin", "sbin"].contains(root.pathComponents[1])
                || (allowTemporaryFixture && root.pathComponents.starts(with: ["/", "private", "tmp"]))),
              !root.pathComponents.contains(where: { privateComponents.contains($0.lowercased()) }) else { return [] }

        return rules.compactMap { rule in
            guard rule.markers.contains(where: { name in
                let url = root.appendingPathComponent(name)
                let info = try? url.resourceValues(forKeys: keys)
                return info?.isRegularFile == true && info?.isSymbolicLink == false
            }) else { return nil }
            var artifact = root
            for component in rule.path {
                artifact.appendPathComponent(component, isDirectory: true)
                guard let info = try? artifact.resourceValues(forKeys: keys),
                      info.isDirectory == true, info.isSymbolicLink == false,
                      info.isPackage != true, info.isVolume != true,
                      info.isUbiquitousItem != true,
                      artifact.resolvingSymlinksInPath().standardizedFileURL.path == artifact.standardizedFileURL.path
                else { return nil }
            }
            let identity = directoryIdentity(artifact)

            let started = ProcessInfo.processInfo.systemUptime
            var bytes: Int64 = 0
            var totalEntries = 0
            var incomplete = false
            guard let contents = FileManager.default.enumerator(
                at: artifact, includingPropertiesForKeys: Array(keys),
                options: [.skipsPackageDescendants],
                errorHandler: { _, _ in incomplete = true; return true }
            ) else {
                return BuildArtifactPreview(url: artifact, title: rule.title, identity: identity, allocatedBytes: 0, isPartial: true)
            }
            for case let file as URL in contents {
                guard !Task.isCancelled, totalEntries < max(0, entryLimit),
                      ProcessInfo.processInfo.systemUptime - started <= max(0, secondsPerFolder)
                else { incomplete = true; break }
                totalEntries += 1
                if privateComponents.contains(file.lastPathComponent.lowercased()) || file.lastPathComponent.hasPrefix(".env") {
                    contents.skipDescendants()
                    continue
                }
                guard let entry = try? file.resourceValues(forKeys: keys) else { incomplete = true; continue }
                if entry.isSymbolicLink == true || entry.isPackage == true || entry.isVolume == true || entry.isUbiquitousItem == true {
                    contents.skipDescendants()
                    continue
                }
                guard entry.isRegularFile == true else { continue }
                let size = max(0, Int64(entry.totalFileAllocatedSize ?? entry.fileAllocatedSize ?? 0))
                let sum = bytes.addingReportingOverflow(size)
                bytes = sum.overflow ? .max : sum.partialValue
            }
            return BuildArtifactPreview(url: artifact, title: rule.title, identity: identity, allocatedBytes: bytes, isPartial: incomplete)
        }.sorted { $0.allocatedBytes == $1.allocatedBytes ? $0.title < $1.title : $0.allocatedBytes > $1.allocatedBytes }
    }
}
