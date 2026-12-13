import Foundation

struct KiroTokenRecord: Codable, Equatable, Sendable {
    var accessToken: String?
    var refreshToken: String?
    var expiresAt: String?
    var authMethod: String?
    var provider: String?
    var region: String?

    enum CodingKeys: String, CodingKey {
        case accessToken
        case refreshToken
        case expiresAt
        case authMethod
        case provider
        case region
    }
}

struct KiroAuthState: Equatable, Sendable {
    var tokenRecord: KiroTokenRecord
    /// Empty for a key read from `KIRO_API_KEY`, which has no file.
    var tokenPath: String
}

struct KiroAuthStore: Sendable {
    static let primaryAuthPath = "~/.aws/sso/cache/kiro-auth-token.json"
    static let cliAuthPath = "~/.aws/sso/cache/kiro-auth-token-cli.json"
    static let environmentName = "KIRO_API_KEY"
    /// Kiro always stores a region, so this is only the fallback for a
    /// hand-written record that omits one.
    static let defaultRegion = "us-east-1"
    /// AWS region names only. The value is read from the token file and is
    /// interpolated into the usage host, so anything else is treated as
    /// unusable instead of being sent to an invented host.
    private static let regionPattern = #"^[a-z]{2}(-[a-z]+)+-\d+$"#

    let files: TextFileAccessing
    let environment: EnvironmentReading
    let dateProvider: DateProviding

    init(
        files: TextFileAccessing = LocalTextFileAccessor(),
        environment: EnvironmentReading = ProcessEnvironmentReader(),
        dateProvider: DateProviding = SystemDateProvider()
    ) {
        self.files = files
        self.environment = environment
        self.dateProvider = dateProvider
    }

    func load() -> KiroAuthState? {
        if let state = loadFromPath(Self.primaryAuthPath) {
            return state
        }
        if let state = loadFromPath(Self.cliAuthPath) {
            return state
        }
        if let apiKey = environment.value(for: Self.environmentName) {
            return KiroAuthState(
                tokenRecord: KiroTokenRecord(
                    accessToken: apiKey,
                    authMethod: "API_KEY"
                ),
                tokenPath: ""
            )
        }
        return nil
    }

    private func loadFromPath(_ path: String) -> KiroAuthState? {
        guard files.exists(path),
              let text = try? files.readText(path),
              let data = text.data(using: .utf8),
              let record = try? JSONDecoder().decode(KiroTokenRecord.self, from: data) else {
            return nil
        }
        guard !(record.accessToken ?? "").isEmpty ||
              !(record.refreshToken ?? "").isEmpty else {
            return nil
        }

        return KiroAuthState(tokenRecord: record, tokenPath: path)
    }

    /// Whether the sign-in on disk has run out: no access token, or an expiry
    /// that has passed. Kiro renews its own sign-in when it is opened, so it
    /// is reported, not renewed here. A key from `KIRO_API_KEY` has no
    /// expiry, and a record whose expiry cannot be read is sent as it is and
    /// judged by Kiro's answer.
    func isExpired(_ state: KiroAuthState) -> Bool {
        guard !state.tokenPath.isEmpty else { return false }
        guard let token = state.tokenRecord.accessToken, !token.isEmpty else {
            return true
        }
        guard let expiresAt = state.tokenRecord.expiresAt,
              let expiration = ProviderParsing.date(expiresAt) else {
            return false
        }
        return expiration <= dateProvider.now()
    }

    /// The region to send Kiro requests to: the token record's own value when
    /// it is a valid AWS region name, `us-east-1` otherwise.
    func region(for state: KiroAuthState) -> String {
        let region = (state.tokenRecord.region ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !region.isEmpty,
              region.range(
                of: Self.regionPattern,
                options: .regularExpression
              ) != nil else {
            return Self.defaultRegion
        }
        return region
    }

}
