import Foundation

struct GrokAuthEntry: Codable, Equatable, Sendable {
    var key: String?
    var expiresAt: String?
    var expires: String?

    enum CodingKeys: String, CodingKey {
        case key
        case expiresAt = "expires_at"
        case expires
    }
}

struct GrokAuthState: Equatable, Sendable {
    let entryKey: String
    let entry: GrokAuthEntry
    let token: String
}

struct GrokAuthStore: Sendable {
    static let authPath = "~/.grok/auth.json"

    let files: TextFileAccessing
    let dateProvider: DateProviding

    init(
        files: TextFileAccessing = LocalTextFileAccessor(),
        dateProvider: DateProviding = SystemDateProvider()
    ) {
        self.files = files
        self.dateProvider = dateProvider
    }

    func loadCandidates() -> [GrokAuthState] {
        guard files.exists(Self.authPath),
              let text = try? files.readText(Self.authPath),
              let data = text.data(using: .utf8),
              let auth = try? JSONDecoder().decode(
                [String: GrokAuthEntry].self,
                from: data
              ) else {
            return []
        }
        return auth.compactMap { key, entry in
            guard let token = trimmed(entry.key) else { return nil }
            return GrokAuthState(
                entryKey: key,
                entry: entry,
                token: token
            )
        }
    }

    func isExpired(_ state: GrokAuthState) -> Bool {
        guard let expiration = expirationDate(state) else { return false }
        return dateProvider.now() >= expiration
    }

    private func expirationDate(_ state: GrokAuthState) -> Date? {
        ProviderParsing.jwtExpiration(state.token) ??
            ProviderParsing.date(state.entry.expiresAt) ??
            ProviderParsing.date(state.entry.expires)
    }

    private func trimmed(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(
            in: .whitespacesAndNewlines
        ), !value.isEmpty else {
            return nil
        }
        return value
    }
}
