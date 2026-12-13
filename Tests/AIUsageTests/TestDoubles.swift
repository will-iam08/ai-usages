import Foundation
import Testing
@testable import AIUsage

// Test doubles for the provider and store suites. Ported from upstream's
// XCTest doubles with the write members removed: the app's file, Keychain
// and SQLite protocols have no write method any more, so no double can
// record one.

struct FixedDateProvider: DateProviding {
    let value: Date

    func now() -> Date { value }
}

struct MockEnvironment: EnvironmentReading {
    var values: [String: String] = [:]

    func value(for name: String) -> String? {
        values[name]
    }
}

struct FixedProviderAvailabilityChecker: ProviderAvailabilityChecking {
    var installed: Set<ProviderID>? = Set(ProviderID.allCases)

    func installedProviders() async -> Set<ProviderID>? {
        installed
    }
}

struct MemoryFiles: TextFileAccessing {
    let storage: [String: String]

    init(_ storage: [String: String] = [:]) {
        self.storage = storage
    }

    func exists(_ path: String) -> Bool {
        storage[path] != nil
    }

    func readText(_ path: String) throws -> String {
        guard let value = storage[path] else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        return value
    }
}

/// A Keychain that can be read and nothing else. It remembers which services
/// were asked for, so a test can show what a provider never opens.
final class MemoryKeychain: KeychainAccessing, @unchecked Sendable {
    private let lock = NSLock()
    private let generic: [String: String]
    private let currentUser: [String: String]
    private var services: [String] = []
    private let failingCurrentUserReads: Bool

    init(
        generic: [String: String] = [:],
        currentUser: [String: String] = [:],
        failingCurrentUserReads: Bool = false
    ) {
        self.generic = generic
        self.currentUser = currentUser
        self.failingCurrentUserReads = failingCurrentUserReads
    }

    func readGenericPassword(service: String) throws -> String? {
        lock.withLock {
            services.append(service)
            return generic[service]
        }
    }

    func readGenericPasswordForCurrentUser(service: String) throws -> String? {
        try lock.withLock {
            services.append(service)
            if failingCurrentUserReads { throw KeychainError.readFailed }
            return currentUser[service]
        }
    }

    /// Every service read so far, in order.
    func servicesRead() -> [String] {
        lock.withLock { services }
    }
}

/// Answers a state-database query by the key its SQL names.
struct MemoryStateDatabase: SQLiteValueReading {
    let values: [String: String]

    init(_ values: [String: String] = [:]) {
        self.values = values
    }

    func queryValue(path: String, sql: String) throws -> String? {
        values.first { sql.contains("'\($0.key)'") }?.value
    }
}

actor MockHTTPClient: HTTPClient {
    private var responses: [HTTPResponse]
    private var requests: [HTTPRequest] = []

    init(_ responses: [HTTPResponse]) {
        self.responses = responses
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        guard !responses.isEmpty else {
            throw ProviderFailure(.transient, "No mock response available.")
        }
        return responses.removeFirst()
    }

    func capturedRequests() -> [HTTPRequest] {
        requests
    }
}

/// Answers by URL, so a test does not depend on request order.
actor RoutedHTTPClient: HTTPClient {
    private var routes: [String: [HTTPResponse]]
    private var requests: [HTTPRequest] = []

    init(_ routes: [String: [HTTPResponse]]) {
        self.routes = routes
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        let key = request.url.absoluteString
        guard var queue = routes[key], !queue.isEmpty else {
            throw ProviderFailure(.transient, "No route for \(key).")
        }
        let response = queue.removeFirst()
        // The last response keeps answering repeated requests.
        routes[key] = queue.isEmpty ? [response] : queue
        return response
    }

    func capturedRequests() -> [HTTPRequest] {
        requests
    }
}

actor SequencedProvider: UsageProvider {
    nonisolated let id: ProviderID
    private var results: [Result<ProviderSnapshot, ProviderFailure>]

    init(id: ProviderID, results: [Result<ProviderSnapshot, ProviderFailure>]) {
        self.id = id
        self.results = results
    }

    func fetch() async throws -> ProviderSnapshot {
        guard !results.isEmpty else {
            throw ProviderFailure(.transient, "No mock result available.")
        }
        return try results.removeFirst().get()
    }
}

actor CountingProvider: UsageProvider {
    nonisolated let id: ProviderID
    private let result: Result<ProviderSnapshot, ProviderFailure>
    private var count = 0

    init(
        id: ProviderID,
        result: Result<ProviderSnapshot, ProviderFailure>
    ) {
        self.id = id
        self.result = result
    }

    func fetch() async throws -> ProviderSnapshot {
        count += 1
        return try result.get()
    }

    func fetchCallCount() -> Int {
        count
    }
}

/// A read that never finishes by itself, like a Keychain prompt nobody has
/// answered yet. It ends only when its task is cancelled.
actor StallingProvider: UsageProvider {
    nonisolated let id: ProviderID

    private var starts = 0

    init(id: ProviderID) {
        self.id = id
    }

    /// How many reads have begun, each of which would raise its own prompt.
    func startCount() -> Int {
        starts
    }

    func fetch() async throws -> ProviderSnapshot {
        starts += 1
        try await Task.sleep(for: .seconds(3_600))
        throw ProviderFailure(.transient, "The stalled read was never cancelled.")
    }
}

func httpResponse(
    _ status: Int = 200,
    json: String = "{}",
    headers: [String: String] = [:]
) -> HTTPResponse {
    HTTPResponse(statusCode: status, headers: headers, body: Data(json.utf8))
}

func encodedJSON<T: Encodable>(_ value: T) -> String {
    String(data: try! JSONEncoder().encode(value), encoding: .utf8)!
}

func jwt(expiration: TimeInterval) -> String {
    let header = Data(#"{"alg":"none"}"#.utf8).base64URLEncoded
    let payload = Data(#"{"exp":\#(expiration)}"#.utf8).base64URLEncoded
    return "\(header).\(payload).signature"
}

private extension Data {
    var base64URLEncoded: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Answers each executable with a fixed result and records every call,
/// including the timeout it was given.
final class ScriptedProcessRunner: ProcessRunning, @unchecked Sendable {
    typealias Call = (executable: String, arguments: [String], timeout: TimeInterval)

    private let lock = NSLock()
    private let results: [String: ProcessResult]
    private var calls: [Call] = []

    init(_ results: [String: ProcessResult]) {
        self.results = results
    }

    func run(
        executable: String,
        arguments: [String],
        environment: [String: String],
        timeout: TimeInterval
    ) throws -> ProcessResult {
        lock.withLock {
            calls.append((executable, arguments, timeout))
            return results[executable] ??
                ProcessResult(exitCode: 1, stdout: "", stderr: "")
        }
    }

    func recordedCalls() -> [Call] {
        lock.withLock { calls }
    }
}

struct FixedProcessInspector: ProcessInspecting {
    var running: [LocalProcess] = []
    var commandLines: [Int32: ProcessCommandLine] = [:]
    var childProcesses: [Int32: [Int32]] = [:]
    var ports: [Int32: [Int]] = [:]

    func processes() -> [LocalProcess] { running }
    func commandLine(of pid: Int32) -> ProcessCommandLine? { commandLines[pid] }
    func children(of pid: Int32) -> [Int32] { childProcesses[pid] ?? [] }
    func listeningPorts(of pid: Int32) -> [Int] { ports[pid] ?? [] }
}

/// What the Antigravity login looks like in the Keychain.
func keychainRunner(antigravityToken json: String) -> ScriptedProcessRunner {
    ScriptedProcessRunner([
        "/usr/bin/security": ProcessResult(
            exitCode: 0,
            stdout: "go-keyring-base64:" + Data(json.utf8).base64EncodedString(),
            stderr: ""
        )
    ])
}

func claudeKeychain(
    expiresAt: Date,
    subscriptionType: String? = "max",
    rateLimitTier: String? = "default_claude_max_20x"
) -> MemoryKeychain {
    let oauth = ClaudeOAuth(
        accessToken: "access",
        refreshToken: "refresh",
        expiresAt: expiresAt.timeIntervalSince1970 * 1_000,
        subscriptionType: subscriptionType,
        rateLimitTier: rateLimitTier,
        scopes: ["user:profile"]
    )
    return MemoryKeychain(currentUser: [
        "Claude Code-credentials":
            encodedJSON(ClaudeCredentialsDocument(claudeAiOauth: oauth))
    ])
}

/// The failure a fetch is expected to end with.
func failure(of provider: some UsageProvider) async -> ProviderFailure? {
    do {
        _ = try await provider.fetch()
        Issue.record("Expected a failure")
        return nil
    } catch let failure as ProviderFailure {
        return failure
    } catch {
        Issue.record("Unexpected error: \(error)")
        return nil
    }
}

/// A refresh gate the test drives: it sets `conditions` and calls `fire`.
@MainActor
final class FakeGate: RefreshGate {
    var conditions: RefreshConditions
    var onTrigger: (@MainActor (RefreshTrigger) -> Void)?

    init(conditions: RefreshConditions = RefreshConditions()) {
        self.conditions = conditions
    }

    func fire(_ trigger: RefreshTrigger) {
        onTrigger?(trigger)
    }
}
