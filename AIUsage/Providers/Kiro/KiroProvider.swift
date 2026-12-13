import Foundation

actor KiroProvider: UsageProvider {
    nonisolated let id = ProviderID.kiro

    private let authStore: KiroAuthStore
    private let client: KiroUsageClient
    private let dateProvider: DateProviding

    init(
        authStore: KiroAuthStore = KiroAuthStore(),
        client: KiroUsageClient = KiroUsageClient(),
        dateProvider: DateProviding = SystemDateProvider()
    ) {
        self.authStore = authStore
        self.client = client
        self.dateProvider = dateProvider
    }

    private static let signInMessage =
        "Kiro needs you to sign in again. Open Kiro or run `kiro-cli login`."
    private static let apiKeyMessage =
        "Kiro rejected KIRO_API_KEY. Check the key."

    func fetch() async throws -> ProviderSnapshot {
        guard let auth = authStore.load() else {
            throw ProviderFailure(
                .authentication,
                "Not logged in. Sign in through Kiro."
            )
        }

        // An expired sign-in is not renewed here: Kiro renews its own when
        // it is opened. Nothing is sent with a token Kiro would turn down.
        if authStore.isExpired(auth) {
            throw ProviderFailure.loginExpired("Kiro")
        }

        let response = try await client.fetchUsage(
            accessToken: try accessToken(of: auth),
            region: authStore.region(for: auth)
        )

        if response.statusCode == 401 || response.statusCode == 403 {
            // A key from `KIRO_API_KEY` has no sign-in to open, so its
            // rejection is the key's, not a sign-out.
            throw auth.tokenPath.isEmpty
                ? ProviderFailure(.authentication, Self.apiKeyMessage)
                : ProviderFailure.loginExpired("Kiro")
        }

        if response.statusCode == 429 {
            throw ProviderFailure(
                .rateLimited,
                "Kiro is rate limited. Try again later.",
                retryAt: ProviderParsing.retryDate(
                    from: response,
                    now: dateProvider.now()
                )
            )
        }

        guard (200..<300).contains(response.statusCode) else {
            throw ProviderFailure(
                response.statusCode >= 500 ? .transient : .invalidResponse,
                "Kiro usage request failed (\(response.statusCode))."
            )
        }

        return try KiroUsageMapper.map(
            response: response,
            now: dateProvider.now()
        )
    }

    private func accessToken(of auth: KiroAuthState) throws -> String {
        guard let token = auth.tokenRecord.accessToken, !token.isEmpty else {
            throw ProviderFailure(.authentication, Self.signInMessage)
        }
        return token
    }
}
