import Foundation

struct CodexTokens: Codable, Equatable, Sendable {
    var accessToken: String?
    var accountID: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case accountID = "account_id"
    }
}

struct CodexAuth: Codable, Equatable, Sendable {
    var tokens: CodexTokens?
    var apiKey: String?

    enum CodingKeys: String, CodingKey {
        case tokens
        case apiKey = "OPENAI_API_KEY"
    }
}

struct CodexAuthState: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        case file(path: String)
        case keychain
    }

    var auth: CodexAuth
    let source: Source

    var hasUsableAccessToken: Bool {
        auth.tokens?.accessToken?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }
}

struct CodexAuthStore: Sendable {
    static let keychainService = "Codex Auth"

    let environment: EnvironmentReading
    let files: TextFileAccessing
    let keychain: KeychainAccessing

    init(
        environment: EnvironmentReading = ProcessEnvironmentReader(),
        files: TextFileAccessing = LocalTextFileAccessor(),
        keychain: KeychainAccessing = SecurityKeychainAccessor()
    ) {
        self.environment = environment
        self.files = files
        self.keychain = keychain
    }

    func loadFileCandidates() -> [CodexAuthState] {
        authPaths().compactMap(loadAuth(at:))
    }

    func loadKeychainAuth() -> CodexAuthState? {
        guard
            let text = try? keychain.readGenericPassword(service: Self.keychainService),
            let auth = Self.parseAuth(text),
            Self.hasTokenLikeAuth(auth)
        else {
            return nil
        }
        return CodexAuthState(auth: auth, source: .keychain)
    }

    func loadAuth(at path: String) -> CodexAuthState? {
        guard
            files.exists(path),
            let text = try? files.readText(path),
            let auth = Self.parseAuth(text),
            Self.hasTokenLikeAuth(auth)
        else {
            return nil
        }
        return CodexAuthState(auth: auth, source: .file(path: path))
    }

    func authPaths() -> [String] {
        if let home = codexHome() {
            return ["\(home.trimmingTrailingSlashes)/auth.json"]
        }
        return ["~/.config/codex/auth.json", "~/.codex/auth.json"]
    }

    static func parseAuth(_ text: String) -> CodexAuth? {
        ProviderParsing.decodeWithHexFallback(text, as: CodexAuth.self)
    }

    static func hasTokenLikeAuth(_ auth: CodexAuth) -> Bool {
        if auth.tokens?.accessToken?.isEmpty == false { return true }
        return auth.apiKey?.isEmpty == false
    }

    private func codexHome() -> String? {
        guard let value = environment.value(for: "CODEX_HOME")?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }
        return value
    }
}

private extension String {
    var trimmingTrailingSlashes: String {
        var copy = self
        while copy.hasSuffix("/") {
            copy.removeLast()
        }
        return copy
    }
}
