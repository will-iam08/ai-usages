import Foundation

actor CursorProvider: UsageProvider {
    nonisolated let id = ProviderID.cursor

    private let authStore: CursorAuthStore
    private let client: CursorUsageClient
    private let dateProvider: DateProviding

    init(
        authStore: CursorAuthStore = CursorAuthStore(),
        client: CursorUsageClient = CursorUsageClient(),
        dateProvider: DateProviding = SystemDateProvider()
    ) {
        self.authStore = authStore
        self.client = client
        self.dateProvider = dateProvider
    }

    func fetch() async throws -> ProviderSnapshot {
        let auth: CursorAuthState
        switch authStore.load() {
        case let .session(state):
            auth = state
        case .sealedEditorLogin:
            throw ProviderFailure(
                .authentication,
                "Cursor's editor login is encrypted. " +
                    "Sign in to the Cursor CLI with `agent login`."
            )
        case .signedOut:
            throw ProviderFailure(
                .authentication,
                "Not logged in. Sign in through Cursor."
            )
        }
        // An expired login is not renewed here: Cursor and its CLI renew their
        // own when they are opened. Nothing is sent with a token Cursor would
        // turn down.
        guard let token = auth.accessToken, !authStore.isExpired(token) else {
            throw ProviderFailure.loginExpired("Cursor")
        }

        let usage = try await requestUsage(token)
        if usage.statusCode == 401 || usage.statusCode == 403 {
            throw ProviderFailure.loginExpired("Cursor")
        }
        if usage.statusCode == 429 {
            throw ProviderFailure(
                .rateLimited,
                "Cursor is rate limited. Try again later.",
                retryAt: ProviderParsing.retryDate(
                    from: usage,
                    now: dateProvider.now()
                )
            )
        }
        let plan = try? await client.fetchPlan(accessToken: token)
        return try CursorUsageMapper.map(
            usageResponse: usage,
            planResponse: plan,
            now: dateProvider.now()
        )
    }

    private func requestUsage(_ token: String) async throws -> HTTPResponse {
        do {
            return try await client.fetchUsage(accessToken: token)
        } catch {
            throw ProviderFailure(
                .transient,
                "Cursor could not be reached."
            )
        }
    }
}
