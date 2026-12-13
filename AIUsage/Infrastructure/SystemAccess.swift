import Darwin
import Foundation

protocol EnvironmentReading: Sendable {
    func value(for name: String) -> String?
}

struct ProcessEnvironmentReader: EnvironmentReading {
    let shell: LoginShellEnvironment

    init(shell: LoginShellEnvironment = .shared) {
        self.shell = shell
    }

    func value(for name: String) -> String? {
        if let value = ProcessInfo.processInfo.environment[name]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !value.isEmpty {
            return value
        }
        return shell.value(for: name)
    }
}

final class LoginShellEnvironment: @unchecked Sendable {
    static let shared = LoginShellEnvironment()

    private static let supportedNames = [
        "CLAUDE_CONFIG_DIR",
        "CODEX_HOME",
        "COMMAND_CODE_API_KEY",
        "KIRO_API_KEY",
        "PATH",
        "TOKENHARBOR_API_KEY",
        "ZAI_API_KEY"
    ]
    private static let beginMarker = "__AIUSAGE_ENV_BEGIN__"
    private static let endMarker = "__AIUSAGE_ENV_END__"

    private let runner: ProcessRunning
    private let stateLock = NSLock()
    private let captureLock = NSLock()
    private var cached: [String: String]?

    init(runner: ProcessRunning = SystemProcessRunner()) {
        self.runner = runner
    }

    func value(for name: String) -> String? {
        guard Self.supportedNames.contains(name) else { return nil }
        if let environment = cachedSnapshot() {
            return environment[name]
        }
        guard !Thread.isMainThread else { return nil }
        return capturedEnvironment()[name]
    }

    func prewarm() {
        Task.detached(priority: .utility) { [weak self] in
            _ = self?.capturedEnvironment()
        }
    }

    private func cachedSnapshot() -> [String: String]? {
        stateLock.withLock { cached }
    }

    private func capturedEnvironment() -> [String: String] {
        captureLock.lock()
        defer { captureLock.unlock() }
        if let environment = cachedSnapshot() {
            return environment
        }
        let environment = capture()
        stateLock.withLock { cached = environment }
        return environment
    }

    private func capture() -> [String: String] {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let names = Self.supportedNames.joined(separator: " ")
        let command = """
        printf '%s\\0' \(Self.beginMarker); \
        for name in \(names); do value=$(printenv "$name"); \
        if [ -n "$value" ]; then printf '%s=%s\\0' "$name" "$value"; fi; done; \
        printf '%s\\0' \(Self.endMarker)
        """
        guard let result = try? runner.run(
            executable: shell,
            arguments: ["-ilc", command],
            environment: [:],
            timeout: 5
        ), result.succeeded else {
            return [:]
        }
        return Self.parse(result.stdout)
    }

    static func parse(_ output: String) -> [String: String] {
        let tokens = output.components(separatedBy: "\0")
        guard let begin = tokens.firstIndex(of: beginMarker) else { return [:] }
        let end = tokens.firstIndex(of: endMarker) ?? tokens.count
        guard begin < end else { return [:] }

        var environment: [String: String] = [:]
        for token in tokens[(begin + 1)..<end] {
            guard let separator = token.firstIndex(of: "=") else { continue }
            let key = String(token[..<separator])
            let value = String(token[token.index(after: separator)...])
            if !key.isEmpty, !value.isEmpty {
                environment[key] = value
            }
        }
        return environment
    }
}

protocol ProviderAvailabilityChecking: Sendable {
    func installedProviders() async -> Set<ProviderID>?
}

struct SystemProviderAvailabilityChecker: ProviderAvailabilityChecking {
    private let environment: LoginShellEnvironment

    init(environment: LoginShellEnvironment = .shared) {
        self.environment = environment
    }

    func installedProviders() async -> Set<ProviderID>? {
        await Task.detached(priority: .utility) {
            let path = environment.value(for: "PATH") ?? ""

            return Set(ProviderID.allCases.filter { provider in
                if provider.isDetectedByCredential {
                    return Self.hasCredential(for: provider)
                }
                let descriptor = provider.descriptor
                return descriptor.executableNames.contains {
                    Self.containsExecutable(named: $0, searchPath: path)
                } || descriptor.installationIndicators.contains {
                    Self.fileExists(at: $0)
                }
            })
        }.value
    }

    private static func fileExists(at path: String) -> Bool {
        FileManager.default.fileExists(atPath: expandHome(path))
    }

    private static func hasCredential(for provider: ProviderID) -> Bool {
        switch provider {
        case .zai:
            ZAIAuthStore().loadCredential() != nil
        case .tokenHarbor:
            TokenHarborAuthStore().loadCredential() != nil
        default:
            false
        }
    }

    private static func containsExecutable(
        named executable: String,
        searchPath: String
    ) -> Bool {
        searchPath
            .split(separator: ":", omittingEmptySubsequences: true)
            .contains { directory in
                let candidate = URL(fileURLWithPath: expandHome(String(directory)))
                    .appendingPathComponent(executable)
                    .path
                var isDirectory = ObjCBool(false)

                return FileManager.default.fileExists(
                    atPath: candidate,
                    isDirectory: &isDirectory
                ) &&
                    !isDirectory.boolValue &&
                    FileManager.default.isExecutableFile(atPath: candidate)
            }
    }
}

protocol TextFileAccessing: Sendable {
    func exists(_ path: String) -> Bool
    func readText(_ path: String) throws -> String
}

struct LocalTextFileAccessor: TextFileAccessing {
    func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: expandHome(path))
    }

    func readText(_ path: String) throws -> String {
        try String(contentsOfFile: expandHome(path), encoding: .utf8)
    }
}

protocol KeychainAccessing: Sendable {
    func readGenericPassword(service: String) throws -> String?
    func readGenericPasswordForCurrentUser(service: String) throws -> String?
}

struct SecurityKeychainAccessor: KeychainAccessing {
    private static let itemNotFoundExitCode: Int32 = 44
    /// How long a read waits for the person to answer macOS's Keychain
    /// prompt. `security` is killed when this passes, which dismisses the
    /// prompt, so it has to outlast someone who is not at the keyboard.
    static let readTimeout: TimeInterval = 120
    let processRunner: ProcessRunning

    init(processRunner: ProcessRunning = SystemProcessRunner()) {
        self.processRunner = processRunner
    }

    func readGenericPassword(service: String) throws -> String? {
        try readPassword(["find-generic-password", "-s", service, "-w"])
    }

    func readGenericPasswordForCurrentUser(service: String) throws -> String? {
        try readPassword([
            "find-generic-password",
            "-a", currentUserAccount(),
            "-s", service,
            "-w"
        ])
    }

    private func readPassword(_ arguments: [String]) throws -> String? {
        let result = try processRunner.run(
            executable: "/usr/bin/security",
            arguments: arguments,
            environment: [:],
            timeout: Self.readTimeout
        )
        guard result.succeeded else {
            if result.exitCode == Self.itemNotFoundExitCode { return nil }
            throw KeychainError.readFailed
        }
        let value = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private func currentUserAccount() -> String {
        let processUser = ProcessInfo.processInfo.environment["USER"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return processUser?.isEmpty == false ? processUser! : NSUserName()
    }
}

enum KeychainError: LocalizedError {
    case readFailed

    var errorDescription: String? {
        switch self {
        case .readFailed: "Keychain could not be read."
        }
    }
}

func expandHome(_ path: String) -> String {
    guard path == "~" || path.hasPrefix("~/") else { return path }
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return path == "~" ? home : home + String(path.dropFirst())
}
