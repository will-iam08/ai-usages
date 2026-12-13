import Foundation

struct GrokUsageClient: Sendable {
    static let usageURL = URL(
        string: "https://cli-chat-proxy.grok.com/v1/billing?format=credits"
    )!
    static let settingsURL = URL(
        string: "https://cli-chat-proxy.grok.com/v1/settings"
    )!

    let http: HTTPClient

    init(http: HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    func fetchUsage(accessToken: String) async throws -> HTTPResponse {
        try await http.send(HTTPRequest(
            method: .get,
            url: Self.usageURL,
            headers: authHeaders(accessToken)
        ))
    }

    func fetchSettings(accessToken: String) async throws -> HTTPResponse {
        try await http.send(HTTPRequest(
            method: .get,
            url: Self.settingsURL,
            headers: authHeaders(accessToken)
        ))
    }

    private func authHeaders(_ token: String) -> [String: String] {
        [
            "Authorization": "Bearer \(token)",
            "X-XAI-Token-Auth": "xai-grok-cli",
            "Accept": "application/json",
            "User-Agent": "AIUsage/0.1"
        ]
    }
}
