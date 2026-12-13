import Foundation
import Testing
@testable import AIUsage

/// An expired login is read, never renewed. Each provider reports
/// `.loginExpired` ("Open <tool> to refresh.") and sends nothing but its own
/// usage request, even when its refresh token and client registration are
/// sitting right there. The protocols the providers read through have no
/// write method, so the files, Keychain items and databases other tools own
/// cannot change.
@Suite struct ReadOnlyProvidersTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var date: FixedDateProvider { FixedDateProvider(value: now) }
    private var expiredToken: String { jwt(expiration: now.timeIntervalSince1970 - 60) }
    private var validToken: String { jwt(expiration: now.timeIntervalSince1970 + 3_600) }

    private func expectLoginExpired(
        _ failure: ProviderFailure?,
        tool: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(failure?.kind == .loginExpired, sourceLocation: sourceLocation)
        #expect(
            failure?.message == "Open \(tool) to refresh.",
            sourceLocation: sourceLocation
        )
    }

    // MARK: - Claude Code

    private func claudeProvider(
        keychain: MemoryKeychain,
        http: MockHTTPClient
    ) -> ClaudeProvider {
        ClaudeProvider(
            authStore: ClaudeAuthStore(
                environment: MockEnvironment(),
                files: MemoryFiles(),
                keychain: keychain,
                dateProvider: date
            ),
            client: ClaudeUsageClient(http: http),
            dateProvider: date
        )
    }

    @Test func claudeExpiredLoginIsReadOnly() async {
        // Expired by the clock: nothing is sent at all.
        let idle = MockHTTPClient([])
        let expired = await failure(of: claudeProvider(
            keychain: claudeKeychain(expiresAt: now.addingTimeInterval(-60)),
            http: idle
        ))
        expectLoginExpired(expired, tool: "Claude Code")
        #expect(expired?.preservesLastGood == true)
        let idleRequests = await idle.capturedRequests()
        #expect(idleRequests.isEmpty)

        // Turned down by Anthropic: the usage read is the only request.
        for status in [401, 403] {
            let http = MockHTTPClient([
                httpResponse(status, json: """
                {"type":"error","error":{"type":"authentication_error","message":"Expired"}}
                """)
            ])
            let rejected = await failure(of: claudeProvider(
                keychain: claudeKeychain(expiresAt: now.addingTimeInterval(3_600)),
                http: http
            ))
            expectLoginExpired(rejected, tool: "Claude Code")
            let requests = await http.capturedRequests()
            #expect(requests.map(\.url) == [ClaudeAuthStore.usageWithResetGrantsURL], "\(status)")
        }
    }

    // MARK: - Codex

    @Test func codexExpiredLoginIsReadOnly() async {
        for status in [401, 403] {
            // An expired access token with its refresh token beside it, as
            // Codex stores them.
            let auth = """
            {"tokens":{"access_token":"\(expiredToken)","refresh_token":"refresh","id_token":"id","account_id":"account-1"}}
            """
            let http = MockHTTPClient([httpResponse(status)])
            let provider = CodexProvider(
                authStore: CodexAuthStore(
                    environment: MockEnvironment(),
                    files: MemoryFiles(["~/.config/codex/auth.json": auth]),
                    keychain: MemoryKeychain()
                ),
                client: CodexUsageClient(http: http),
                dateProvider: date
            )

            let result = await failure(of: provider)

            expectLoginExpired(result, tool: "Codex")
            let requests = await http.capturedRequests()
            #expect(requests.map(\.url) == [CodexUsageClient.usageURL], "\(status)")
        }
    }

    // MARK: - Kiro

    private static let kiroUsageURL =
        "https://q.us-east-1.amazonaws.com/getUsageLimits?origin=AI_EDITOR&resourceType=AGENTIC_REQUEST"

    private func kiroProvider(
        expiresAt: Date,
        http: MockHTTPClient
    ) -> KiroProvider {
        // Kiro's refresh token and client registration are both on disk, so
        // a provider that renewed logins would have everything it needs.
        let files = MemoryFiles([
            KiroAuthStore.primaryAuthPath: """
            {"accessToken":"old","refreshToken":"refresh","expiresAt":"\(ISO8601DateFormatter().string(from: expiresAt))","clientIdHash":"abc123","authMethod":"social"}
            """,
            "~/.aws/sso/cache/abc123.json": """
            {"clientId":"client","clientSecret":"secret"}
            """
        ])
        return KiroProvider(
            authStore: KiroAuthStore(
                files: files,
                environment: MockEnvironment(),
                dateProvider: date
            ),
            client: KiroUsageClient(client: http),
            dateProvider: date
        )
    }

    @Test func kiroExpiredLoginIsReadOnly() async {
        let idle = MockHTTPClient([])
        let expired = await failure(of: kiroProvider(
            expiresAt: now.addingTimeInterval(-3_600),
            http: idle
        ))
        expectLoginExpired(expired, tool: "Kiro")
        let idleRequests = await idle.capturedRequests()
        #expect(idleRequests.isEmpty)

        for status in [401, 403] {
            let http = MockHTTPClient([httpResponse(status)])
            let rejected = await failure(of: kiroProvider(
                expiresAt: now.addingTimeInterval(3_600),
                http: http
            ))
            expectLoginExpired(rejected, tool: "Kiro")
            let requests = await http.capturedRequests()
            #expect(requests.map(\.url.absoluteString) == [Self.kiroUsageURL], "\(status)")
        }
    }

    @Test func kiroRejectedAPIKeyKeepsItsOwnMessage() async {
        let http = MockHTTPClient([httpResponse(403)])
        let provider = KiroProvider(
            authStore: KiroAuthStore(
                files: MemoryFiles(),
                environment: MockEnvironment(values: ["KIRO_API_KEY": "revoked"]),
                dateProvider: date
            ),
            client: KiroUsageClient(client: http),
            dateProvider: date
        )

        let result = await failure(of: provider)

        // A key has no sign-in to open: the message names the key.
        #expect(result?.kind == .authentication)
        #expect(result?.message == "Kiro rejected KIRO_API_KEY. Check the key.")
        let requests = await http.capturedRequests()
        #expect(requests.map(\.url.absoluteString) == [Self.kiroUsageURL])
    }

    // MARK: - Grok

    private func grokProvider(
        accessToken: String,
        http: MockHTTPClient
    ) -> GrokProvider {
        let files = MemoryFiles([
            GrokAuthStore.authPath: """
            {"user::client":{"key":"\(accessToken)","refresh_token":"refresh","auth_mode":"oidc"}}
            """
        ])
        return GrokProvider(
            authStore: GrokAuthStore(files: files, dateProvider: date),
            client: GrokUsageClient(http: http),
            dateProvider: date
        )
    }

    @Test func grokExpiredLoginIsReadOnly() async {
        let idle = MockHTTPClient([])
        let expired = await failure(of: grokProvider(accessToken: expiredToken, http: idle))
        expectLoginExpired(expired, tool: "Grok")
        let idleRequests = await idle.capturedRequests()
        #expect(idleRequests.isEmpty)

        for status in [401, 403] {
            let http = MockHTTPClient([httpResponse(status)])
            let rejected = await failure(of: grokProvider(accessToken: validToken, http: http))
            expectLoginExpired(rejected, tool: "Grok")
            let requests = await http.capturedRequests()
            #expect(requests.map(\.url) == [GrokUsageClient.usageURL], "\(status)")
        }
    }

    // MARK: - Cursor

    private func cursorProvider(
        database: MemoryStateDatabase = MemoryStateDatabase(),
        keychain: MemoryKeychain = MemoryKeychain(),
        http: MockHTTPClient
    ) -> CursorProvider {
        CursorProvider(
            authStore: CursorAuthStore(
                sqlite: database,
                keychain: keychain,
                dateProvider: date
            ),
            client: CursorUsageClient(http: http),
            dateProvider: date
        )
    }

    @Test func cursorExpiredLoginIsReadOnly() async {
        // The editor's login (state database) and the CLI's login (Keychain),
        // each with a refresh token beside the expired access token.
        func editor(_ accessToken: String) -> MemoryStateDatabase {
            MemoryStateDatabase([
                CursorAuthStore.accessTokenKey: accessToken,
                "cursorAuth/refreshToken": "editor-refresh"
            ])
        }
        func cli(_ accessToken: String) -> MemoryKeychain {
            MemoryKeychain(generic: [
                CursorAuthStore.accessTokenService: accessToken,
                "cursor-refresh-token": "cli-refresh"
            ])
        }

        let idleEditor = MockHTTPClient([])
        let expiredEditor = await failure(of: cursorProvider(
            database: editor(expiredToken),
            http: idleEditor
        ))
        expectLoginExpired(expiredEditor, tool: "Cursor")
        let idleEditorRequests = await idleEditor.capturedRequests()
        #expect(idleEditorRequests.isEmpty)

        let idleCLI = MockHTTPClient([])
        let cliKeychain = cli(expiredToken)
        let expiredCLI = await failure(of: cursorProvider(
            keychain: cliKeychain,
            http: idleCLI
        ))
        expectLoginExpired(expiredCLI, tool: "Cursor")
        let idleCLIRequests = await idleCLI.capturedRequests()
        #expect(idleCLIRequests.isEmpty)
        // Nothing renews the login, so the CLI's refresh token is never opened.
        #expect(cliKeychain.servicesRead() == [CursorAuthStore.accessTokenService])

        for status in [401, 403] {
            let editorHTTP = MockHTTPClient([httpResponse(status)])
            let rejectedEditor = await failure(of: cursorProvider(
                database: editor(validToken),
                http: editorHTTP
            ))
            expectLoginExpired(rejectedEditor, tool: "Cursor")
            let editorRequests = await editorHTTP.capturedRequests()
            #expect(editorRequests.map(\.url) == [CursorUsageClient.usageURL], "editor \(status)")

            let cliHTTP = MockHTTPClient([httpResponse(status)])
            let rejectedCLI = await failure(of: cursorProvider(
                keychain: cli(validToken),
                http: cliHTTP
            ))
            expectLoginExpired(rejectedCLI, tool: "Cursor")
            let cliRequests = await cliHTTP.capturedRequests()
            #expect(cliRequests.map(\.url) == [CursorUsageClient.usageURL], "cli \(status)")
        }
    }

    // MARK: - Antigravity

    private let cloud = "https://cloudcode-pa.googleapis.com"
    private let dailyCloud = "https://daily-cloudcode-pa.googleapis.com"

    private func antigravityProvider(
        expiry: String,
        runner: ScriptedProcessRunner? = nil,
        http: any HTTPClient
    ) -> AntigravityProvider {
        // No Antigravity app or `agy` is running, so there is no local
        // server to fall back to.
        AntigravityProvider(
            authStore: AntigravityAuthStore(
                runner: runner ?? keychainRunner(antigravityToken: """
                {"token":{"access_token":"stored","refresh_token":"refresh","expiry":"\(expiry)"}}
                """),
                dateProvider: date
            ),
            client: AntigravityUsageClient(http: http),
            localClient: AntigravityLocalClient(
                inspector: FixedProcessInspector(),
                http: RoutedHTTPClient([:])
            ),
            dateProvider: date
        )
    }

    @Test func antigravityExpiredLoginIsReadOnly() async {
        // Expired by the clock, refresh token present: nothing is sent.
        let idle = MockHTTPClient([])
        let runner = keychainRunner(antigravityToken: """
        {"token":{"access_token":"stored","refresh_token":"refresh","expiry":"2020-01-01T00:00:00Z"}}
        """)
        let expired = await failure(of: antigravityProvider(
            expiry: "2020-01-01T00:00:00Z",
            runner: runner,
            http: idle
        ))
        expectLoginExpired(expired, tool: "Antigravity")
        let idleRequests = await idle.capturedRequests()
        #expect(idleRequests.isEmpty)

        // The macOS prompt for this Keychain read stays up for Will to answer.
        let timeouts = runner.recordedCalls().map(\.timeout)
        #expect(!timeouts.isEmpty)
        #expect(timeouts.allSatisfy { $0 >= 60 })

        // Refused by Google: only Cloud Code is asked, never Google's token
        // endpoint.
        let refusing = RoutedHTTPClient([
            cloud + AntigravityUsageClient.planPath: [httpResponse(401)],
            dailyCloud + AntigravityUsageClient.planPath: [httpResponse(401)]
        ])
        let refused = await failure(of: antigravityProvider(
            expiry: "2027-06-01T00:00:00Z",
            http: refusing
        ))
        expectLoginExpired(refused, tool: "Antigravity")
        let requests = await refusing.capturedRequests()
        #expect(!requests.isEmpty)
        #expect(requests.allSatisfy { request in
            [cloud, dailyCloud].contains { request.url.absoluteString.hasPrefix($0 + "/") }
        })
    }

    // MARK: - Keychain patience

    @Test func keychainReadWaitsForApproval() throws {
        let runner = ScriptedProcessRunner([
            "/usr/bin/security": ProcessResult(exitCode: 0, stdout: "value\n", stderr: "")
        ])
        let keychain = SecurityKeychainAccessor(processRunner: runner)

        _ = try keychain.readGenericPassword(service: "Codex Auth")
        _ = try keychain.readGenericPasswordForCurrentUser(service: "Claude Code-credentials")

        // `security` is killed when its timeout passes, which also dismisses
        // the macOS prompt, so the timeout has to outlast a person.
        #expect(SecurityKeychainAccessor.readTimeout == 120)
        let timeouts = runner.recordedCalls().map(\.timeout)
        #expect(timeouts.count == 2)
        #expect(timeouts.allSatisfy { $0 >= 60 })
    }

    // MARK: - The store

    private func snapshot(_ provider: ProviderID) -> ProviderSnapshot {
        ProviderSnapshot(
            provider: provider,
            planName: "Pro",
            windows: [QuotaWindow(kind: .session, usedPercent: 18, resetsAt: nil)],
            fetchedAt: now
        )
    }

    @MainActor
    @Test func loginExpiredKeepsLastValues() async {
        let reading = snapshot(.codex)
        let store = UsageStore(
            providers: [SequencedProvider(
                id: .codex,
                results: [.success(reading), .failure(.loginExpired("Codex"))]
            )],
            availabilityChecker: FixedProviderAvailabilityChecker(installed: [.codex])
        )

        await store.refresh()
        await store.refresh()

        let state = store.states[.codex]
        #expect(state?.snapshot == reading)
        #expect(state?.isStale == true)
        #expect(state?.failure?.message == "Open Codex to refresh.")
    }

    @MainActor
    @Test func slowProviderDoesNotHoldTheOthers() async throws {
        let reading = snapshot(.codex)
        let fast = CountingProvider(id: .codex, result: .success(reading))
        let store = UsageStore(
            providers: [StallingProvider(id: .claude), fast],
            availabilityChecker: FixedProviderAvailabilityChecker(
                installed: [.claude, .codex]
            )
        )

        let refresh = Task { await store.refresh() }
        // The Keychain prompt behind Claude Code is still up; Codex has
        // answered. Give it up to two seconds to show.
        for _ in 0..<200 where store.states[.codex]?.snapshot == nil {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(store.states[.codex]?.snapshot == reading)
        #expect(store.states[.claude]?.isRefreshing == true)

        store.stop()
        await refresh.value
        let reads = await fast.fetchCallCount()
        #expect(reads == 1)
    }
}
