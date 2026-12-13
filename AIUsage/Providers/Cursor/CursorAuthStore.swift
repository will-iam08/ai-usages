import Foundation

struct CursorAuthState: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        /// The editor's login in Cursor's state database.
        case sqlite
        /// The Cursor CLI's login in the Keychain.
        case keychain
    }

    let accessToken: String?
    let source: Source
}

enum CursorLogin: Equatable, Sendable {
    case session(CursorAuthState)
    /// The editor is signed in, but Cursor 3.27 and later seal that login
    /// with a key only Cursor may read, and there is no Cursor CLI login.
    case sealedEditorLogin
    case signedOut
}

struct CursorAuthStore: Sendable {
    static let stateDatabasePath =
        "~/Library/Application Support/Cursor/User/globalStorage/state.vscdb"
    static let accessTokenKey = "cursorAuth/accessToken"
    static let membershipTypeKey = "cursorAuth/stripeMembershipType"
    static let accessTokenService = "cursor-access-token"
    /// Cursor 3.27 and later store the editor's tokens as
    /// `cursor-safe-storage:v1:` plus ciphertext from Electron's safe
    /// storage. The key is Cursor's own Keychain item, which AI Usage does
    /// not open, so a sealed value is a login that cannot be read. It is not
    /// a token, and it is never sent anywhere.
    static let sealedValuePrefix = "cursor-safe-storage:"

    let sqlite: SQLiteValueReading
    let keychain: KeychainAccessing
    let dateProvider: DateProviding

    init(
        sqlite: SQLiteValueReading = SQLiteCLIValueReader(),
        keychain: KeychainAccessing = SecurityKeychainAccessor(),
        dateProvider: DateProviding = SystemDateProvider()
    ) {
        self.sqlite = sqlite
        self.keychain = keychain
        self.dateProvider = dateProvider
    }

    func load() -> CursorLogin {
        // Only the access tokens are read. Nothing here renews a login, so
        // Cursor's refresh tokens stay unread, and the CLI's Keychain item
        // for one is never opened (one less prompt to answer).
        let editorAccess = stateValue(Self.accessTokenKey)
        // Cursor seals both of the editor's tokens, so one tells.
        let editorLoginIsSealed = Self.isSealed(editorAccess)
        let sqliteAccess = editorLoginIsSealed ? nil : editorAccess
        let membership = stateValue(Self.membershipTypeKey)?.lowercased()
        let keychainAccess = keychainValue(Self.accessTokenService)

        if sqliteAccess != nil {
            let subjectsDiffer =
                tokenSubject(sqliteAccess) != nil &&
                tokenSubject(keychainAccess) != nil &&
                tokenSubject(sqliteAccess) != tokenSubject(keychainAccess)
            if membership == "free",
               subjectsDiffer,
               keychainAccess != nil {
                return .session(CursorAuthState(
                    accessToken: keychainAccess,
                    source: .keychain
                ))
            }
            return .session(CursorAuthState(
                accessToken: sqliteAccess,
                source: .sqlite
            ))
        }

        guard keychainAccess != nil else {
            return editorLoginIsSealed ? .sealedEditorLogin : .signedOut
        }
        return .session(CursorAuthState(
            accessToken: keychainAccess,
            source: .keychain
        ))
    }

    static func isSealed(_ value: String?) -> Bool {
        value?.hasPrefix(sealedValuePrefix) == true
    }

    /// Whether the access token has run out. Cursor renews its own login when
    /// it is opened, so an expired one is reported, not renewed here. A token
    /// whose expiry cannot be read is sent and judged by Cursor's answer.
    func isExpired(_ accessToken: String) -> Bool {
        guard let expiration = ProviderParsing.jwtExpiration(accessToken) else {
            return false
        }
        return expiration <= dateProvider.now()
    }

    private func stateValue(_ key: String) -> String? {
        let sql =
            "SELECT value FROM ItemTable WHERE key = " +
            "'\(Self.sqlEscaped(key))' LIMIT 1"
        guard let value = try? sqlite.queryValue(
            path: Self.stateDatabasePath,
            sql: sql
        ) else {
            return nil
        }
        return Self.nonempty(value)
    }

    private func keychainValue(_ service: String) -> String? {
        guard let value = try? keychain.readGenericPassword(
            service: service
        ) else {
            return nil
        }
        return Self.nonempty(value)
    }

    private func tokenSubject(_ token: String?) -> String? {
        guard let token,
              let data = token.split(
                separator: ".",
                omittingEmptySubsequences: false
              ).dropFirst().first.flatMap({
                  ProviderParsing.base64URLData(String($0))
              }),
              let object = try? JSONSerialization.jsonObject(
                with: data
              ) as? [String: Any]
        else {
            return nil
        }
        return ProviderParsing.string(object["sub"])
    }

    private static func nonempty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(
            in: .whitespacesAndNewlines
        ), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func sqlEscaped(_ value: String) -> String {
        value.replacingOccurrences(of: "'", with: "''")
    }
}
