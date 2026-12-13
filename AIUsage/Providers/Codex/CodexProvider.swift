import Foundation

actor CodexProvider: UsageProvider {
    nonisolated let id = ProviderID.codex

    private struct ResetCreditListRead {
        let accountID: String?
        let list: CodexResetCreditList?
        let checkedAt: Date
    }

    static let resetCreditListInterval: TimeInterval = 60 * 60
    static let resetCreditListRecheckInterval: TimeInterval = 5 * 60

    private let authStore: CodexAuthStore
    private let client: CodexUsageClient
    private let dateProvider: DateProviding
    private var resetCreditListRead: ResetCreditListRead?

    init(
        authStore: CodexAuthStore = CodexAuthStore(),
        client: CodexUsageClient = CodexUsageClient(),
        dateProvider: DateProviding = SystemDateProvider()
    ) {
        self.authStore = authStore
        self.client = client
        self.dateProvider = dateProvider
    }

    func fetch() async throws -> ProviderSnapshot {
        let files = authStore.loadFileCandidates()
        var lastAuthenticationFailure: ProviderFailure?

        for candidate in files {
            do {
                return try await probe(candidate)
            } catch let failure as ProviderFailure
                where failure.kind == .authentication || failure.kind == .loginExpired {
                if failure.message == "Usage not available for API key." {
                    throw failure
                }
                lastAuthenticationFailure = failure
            }
        }

        if let keychain = authStore.loadKeychainAuth() {
            do {
                return try await probe(keychain)
            } catch let failure as ProviderFailure {
                throw failure
            }
        }

        throw lastAuthenticationFailure ?? ProviderFailure(
            .authentication,
            "Not logged in. Run `codex` to authenticate."
        )
    }

    private func probe(_ state: CodexAuthState) async throws -> ProviderSnapshot {
        guard let accessToken = nonEmpty(state.auth.tokens?.accessToken) else {
            if nonEmpty(state.auth.apiKey) != nil {
                throw ProviderFailure(.authentication, "Usage not available for API key.")
            }
            throw ProviderFailure(.authentication, "Not logged in. Run `codex` to authenticate.")
        }

        // An expired access token is not renewed here: that would rotate the
        // refresh token Codex holds and sign it out. Codex renews its own
        // login when it is opened, and the usage read says whether this one
        // is still good.
        let response = try await sendUsage(accessToken: accessToken, state: state)
        if response.statusCode == 401 || response.statusCode == 403 {
            throw ProviderFailure.loginExpired("Codex")
        }

        if response.statusCode == 429 {
            let retryAt = ProviderParsing.retryDate(from: response, now: dateProvider.now())
            throw ProviderFailure(
                .rateLimited,
                "Codex is rate limited. Try again later.",
                retryAt: retryAt
            )
        }

        let now = dateProvider.now()
        let accountID = state.auth.tokens?.accountID
        if (200..<300).contains(response.statusCode) {
            let embeddedCount = (try? ProviderParsing.object(from: response.body))
                .flatMap(CodexUsageMapper.embeddedResetCount)
            if readsResetCreditList(
                embeddedCount: embeddedCount,
                accountID: accountID,
                now: now
            ) {
                await readResetCreditList(
                    accessToken: accessToken,
                    accountID: accountID,
                    now: now
                )
            }
        }
        let list = resetCreditListRead?.accountID == accountID
            ? resetCreditListRead?.list
            : nil
        return try CodexUsageMapper.map(
            response: response,
            resetCreditList: list,
            now: now
        )
    }

    /// The expiration list is optional detail. It is read hourly, sooner
    /// when the usage count no longer matches it, and never when there is
    /// nothing to list.
    private func readsResetCreditList(
        embeddedCount: Int?,
        accountID: String?,
        now: Date
    ) -> Bool {
        guard let embeddedCount, embeddedCount > 0 else { return false }
        guard let read = resetCreditListRead, read.accountID == accountID else {
            return true
        }
        let age = now.timeIntervalSince(read.checkedAt)
        if age >= Self.resetCreditListInterval { return true }
        if read.list?.availableCount != embeddedCount {
            return age >= Self.resetCreditListRecheckInterval
        }
        return false
    }

    private func readResetCreditList(
        accessToken: String,
        accountID: String?,
        now: Date
    ) async {
        var list: CodexResetCreditList?
        if let response = try? await client.fetchResetCredits(
            accessToken: accessToken,
            accountID: accountID
        ), (200..<300).contains(response.statusCode) {
            list = CodexResetCreditList.parse(response.body)
        }
        let previous = resetCreditListRead?.accountID == accountID
            ? resetCreditListRead?.list
            : nil
        // A failed read keeps what was known and tries again later.
        resetCreditListRead = ResetCreditListRead(
            accountID: accountID,
            list: list ?? previous,
            checkedAt: now
        )
    }

    private func sendUsage(
        accessToken: String,
        state: CodexAuthState
    ) async throws -> HTTPResponse {
        do {
            return try await client.fetchUsage(
                accessToken: accessToken,
                accountID: state.auth.tokens?.accountID
            )
        } catch {
            throw transportFailure(error)
        }
    }

    private func transportFailure(_ error: Error) -> ProviderFailure {
        if let failure = error as? ProviderFailure {
            return failure
        }
        return ProviderFailure(.transient, "Codex could not be reached.")
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }
        return value
    }
}
