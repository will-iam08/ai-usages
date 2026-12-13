import Foundation

struct CodexUsageClient: Sendable {
    static let usageURL = URL(string: "https://chatgpt.com/backend-api/wham/usage")!
    static let resetCreditsURL = URL(
        string: "https://chatgpt.com/backend-api/wham/rate-limit-reset-credits"
    )!

    let http: HTTPClient

    init(http: HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    func fetchUsage(accessToken: String, accountID: String?) async throws -> HTTPResponse {
        try await http.send(HTTPRequest(
            method: .get,
            url: Self.usageURL,
            headers: Self.headers(accessToken: accessToken, accountID: accountID)
        ))
    }

    /// Each banked rate-limit reset with its expiration. The usage response
    /// carries only their count. The extra headers mirror the Codex desktop
    /// app, which this endpoint expects. Read-only: nothing is redeemed.
    func fetchResetCredits(accessToken: String, accountID: String?) async throws -> HTTPResponse {
        var headers = Self.headers(accessToken: accessToken, accountID: accountID)
        headers["OpenAI-Beta"] = "codex-1"
        headers["originator"] = "Codex Desktop"
        return try await http.send(HTTPRequest(
            method: .get,
            url: Self.resetCreditsURL,
            headers: headers
        ))
    }

    private static func headers(accessToken: String, accountID: String?) -> [String: String] {
        var headers = [
            "Authorization": "Bearer \(accessToken)",
            "Accept": "application/json",
            "User-Agent": "AIUsage"
        ]
        if let accountID, !accountID.isEmpty {
            headers["ChatGPT-Account-Id"] = accountID
        }
        return headers
    }
}
