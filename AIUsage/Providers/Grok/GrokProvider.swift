import Foundation

actor GrokProvider: UsageProvider {
    nonisolated let id = ProviderID.grok

    private let authStore: GrokAuthStore
    private let client: GrokUsageClient
    private let dateProvider: DateProviding

    init(
        authStore: GrokAuthStore = GrokAuthStore(),
        client: GrokUsageClient = GrokUsageClient(),
        dateProvider: DateProviding = SystemDateProvider()
    ) {
        self.authStore = authStore
        self.client = client
        self.dateProvider = dateProvider
    }

    func fetch() async throws -> ProviderSnapshot {
        let candidates = authStore.loadCandidates()
        guard !candidates.isEmpty else {
            throw ProviderFailure(
                .authentication,
                "Not logged in. Run `grok login`."
            )
        }

        var sawExpired = false
        for state in candidates {
            // An expired login is neither renewed nor sent: Grok renews its
            // own when it is opened.
            if authStore.isExpired(state) {
                sawExpired = true
                continue
            }
            do {
                let response = try await client.fetchUsage(
                    accessToken: state.token
                )
                if response.statusCode == 401 ||
                    response.statusCode == 403 {
                    sawExpired = true
                    continue
                }
                let planResponse = try? await client.fetchSettings(
                    accessToken: state.token
                )
                return try GrokUsageMapper.map(
                    response: response,
                    planResponse: planResponse,
                    now: dateProvider.now()
                )
            } catch let failure as ProviderFailure {
                throw failure
            } catch {
                continue
            }
        }

        if sawExpired {
            throw ProviderFailure.loginExpired("Grok")
        }
        throw ProviderFailure(.transient, "Grok could not be reached.")
    }
}
