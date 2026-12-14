import Foundation
import Testing
@testable import AIUsage

/// The Antigravity IDE's language server takes no `--csrf_token` flag. It
/// holds the token in its own environment, and the loopback request needs it
/// in `X-Codeium-Csrf-Token`.
@Suite struct AntigravityLocalClientTests {
    private let path = AntigravityLocalClient.summaryPath
    private let server = LocalProcess(
        pid: 20,
        executablePath: "/Applications/Antigravity.app/Contents/Resources/language_server"
    )
    // What the real server carries, minus anything secret.
    private let identity = [
        "--standalone", "--override_ide_name", "antigravity",
        "--app_data_dir", "antigravity"
    ]

    private func endpoints(
        arguments: [String],
        environment: [String]
    ) -> [AntigravityLocalClient.Endpoint] {
        AntigravityLocalClient(inspector: FixedProcessInspector(
            running: [server],
            commandLines: [20: ProcessCommandLine(
                arguments: ["language_server"] + arguments,
                environment: environment
            )],
            ports: [20: [6000]]
        )).endpoints()
    }

    @Test func serverWithoutTheFlagUsesTheTokenInItsEnvironment() {
        let found = endpoints(
            arguments: identity,
            environment: ["PATH=/usr/bin", "ANTIGRAVITY_SERVER_CSRF_TOKEN=server-token"]
        )

        #expect(found.map(\.url.absoluteString) == [
            "https://127.0.0.1:6000" + path,
            "http://127.0.0.1:6000" + path
        ])
        #expect(found.map(\.csrfToken) == ["server-token", "server-token"])
    }

    @Test func theServerVariableWinsOverTheGenericOne() {
        let found = endpoints(
            arguments: identity,
            environment: [
                "ANTIGRAVITY_CSRF_TOKEN=generic-token",
                "ANTIGRAVITY_SERVER_CSRF_TOKEN=server-token"
            ]
        )

        #expect(found.map(\.csrfToken) == ["server-token", "server-token"])
    }

    @Test func theGenericVariableIsTheLastResort() {
        let found = endpoints(
            arguments: identity,
            environment: ["ANTIGRAVITY_CSRF_TOKEN=generic-token"]
        )

        #expect(found.map(\.csrfToken) == ["generic-token", "generic-token"])
    }

    @Test func theFlagStillWinsOverTheEnvironment() {
        let found = endpoints(
            arguments: identity + ["--csrf_token=flag-token"],
            environment: ["ANTIGRAVITY_SERVER_CSRF_TOKEN=server-token"]
        )

        #expect(found.map(\.csrfToken) == ["flag-token", "flag-token"])
    }

    @Test func serverWithNoTokenAnywhereIsLeftAlone() {
        let found = endpoints(
            arguments: identity,
            environment: ["PATH=/usr/bin"]
        )

        #expect(found.isEmpty)
    }

    @Test func anotherEditorsServerIsNotReadEvenWithAToken() {
        let found = endpoints(
            arguments: ["--ide_name", "windsurf", "--app_data_dir", "windsurf"],
            environment: ["ANTIGRAVITY_SERVER_CSRF_TOKEN=server-token"]
        )

        #expect(found.isEmpty)
    }

    @Test func theRealServersIdentityFlagsStillBelongToAntigravity() {
        let commandLine = ProcessCommandLine(
            arguments: ["language_server"] + identity,
            environment: []
        )

        #expect(AntigravityLocalClient.belongsToAntigravity(server, commandLine: commandLine))
    }

    @Test func theSummaryRequestCarriesTheEnvironmentToken() async throws {
        let loopback = RoutedHTTPClient([
            "https://127.0.0.1:6000" + path: [httpResponse(json: """
            {"response":{"groups":[{"displayName":"Gemini Models","buckets":[
              {"bucketId":"gemini-weekly","window":"weekly","remainingFraction":0.3868888}
            ]}]}}
            """)]
        ])
        let client = AntigravityLocalClient(
            inspector: FixedProcessInspector(
                running: [server],
                commandLines: [20: ProcessCommandLine(
                    arguments: ["language_server"] + identity,
                    environment: ["ANTIGRAVITY_SERVER_CSRF_TOKEN=server-token"]
                )],
                ports: [20: [6000]]
            ),
            http: loopback
        )

        let summary = await client.summary()

        #expect(summary != nil)
        let sent = await loopback.capturedRequests()
        #expect(sent.first?.headers["X-Codeium-Csrf-Token"] == "server-token")
    }
}
