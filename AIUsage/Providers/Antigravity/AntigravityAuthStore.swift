import Foundation

struct AntigravityToken: Equatable, Sendable {
    let accessToken: String?
    let expiry: Date?
}

struct AntigravityAuthStore: Sendable {
    let runner: ProcessRunning
    let dateProvider: DateProviding

    init(
        runner: ProcessRunning = SystemProcessRunner(),
        dateProvider: DateProviding = SystemDateProvider()
    ) {
        self.runner = runner
        self.dateProvider = dateProvider
    }

    func load() throws -> AntigravityToken? {
        let result = try runner.run(
            executable: "/usr/bin/security",
            arguments: [
                "find-generic-password",
                "-s", "gemini",
                "-a", "antigravity",
                "-w"
            ],
            environment: [:],
            timeout: SecurityKeychainAccessor.readTimeout
        )
        if result.exitCode == 44 {
            return nil
        }
        guard result.succeeded else {
            throw ProviderFailure(
                .storage,
                "Antigravity sign-in could not be read from Keychain."
            )
        }
        return Self.decode(result.stdout)
    }

    /// The access token, while it has at least a minute left.
    func usableAccessToken(from token: AntigravityToken) -> String? {
        guard let access = Self.nonempty(token.accessToken),
              token.expiry?.timeIntervalSince(dateProvider.now()) ?? 61 > 60
        else {
            return nil
        }
        return access
    }

    static func decode(_ raw: String) -> AntigravityToken? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("go-keyring-base64:") {
            text.removeFirst("go-keyring-base64:".count)
            guard let data = Data(base64Encoded: text) else { return nil }
            text = String(decoding: data, as: UTF8.self)
        }
        if text.hasPrefix("Bearer ") {
            text.removeFirst("Bearer ".count)
            return AntigravityToken(
                accessToken: nonempty(text),
                expiry: nil
            )
        }
        guard let data = text.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data)
        else {
            return AntigravityToken(
                accessToken: nonempty(text),
                expiry: nil
            )
        }
        if let text = value as? String {
            return AntigravityToken(
                accessToken: nonempty(text),
                expiry: nil
            )
        }
        guard let root = value as? [String: Any],
              let token = token(from: root) else {
            return nil
        }
        return token
    }

    private static func token(
        from object: [String: Any]
    ) -> AntigravityToken? {
        let source = object["token"] as? [String: Any] ?? object
        let access = firstString(
            source,
            keys: ["access_token", "accessToken", "id_token", "idToken"]
        )
        // A login holding only a refresh token is still a login; it is
        // reported as expired rather than as signed out.
        let hasRefresh = firstString(
            source,
            keys: ["refresh_token", "refreshToken"]
        ) != nil
        let expiry = firstString(
            source,
            keys: ["expiry", "expires_at", "expiresAt"]
        ).flatMap(ProviderParsing.date)
        if access != nil || hasRefresh {
            return AntigravityToken(accessToken: access, expiry: expiry)
        }
        for key in ["tokens", "oauth", "oauth2", "credentials", "auth"] {
            if let nested = object[key] as? [String: Any],
               let result = token(from: nested) {
                return result
            }
        }
        return nil
    }

    private static func firstString(
        _ object: [String: Any],
        keys: [String]
    ) -> String? {
        keys.lazy.compactMap { nonempty(object[$0] as? String) }.first
    }

    private static func nonempty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(
            in: .whitespacesAndNewlines
        ), !value.isEmpty else {
            return nil
        }
        return value
    }
}
