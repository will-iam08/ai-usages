import AppKit
import Foundation
import Testing
@testable import AIUsage

@MainActor
@Suite struct ProviderIconTests {
    private static let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">
        <circle cx="8" cy="8" r="7" fill="#000000"/></svg>
        """

    /// A throwaway bundle laid out like the app's: icons live under
    /// `Contents/Resources/ProviderIcons`.
    private func makeBundle(icons: [ProviderID]) throws -> Bundle {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AIUsageIconTests-\(UUID().uuidString)")
            .appendingPathComponent("Fake.bundle")
        let contents = root.appendingPathComponent("Contents")
        let folder = contents
            .appendingPathComponent("Resources")
            .appendingPathComponent("ProviderIcons")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleIdentifier": "local.aiusage.tests.\(UUID().uuidString)",
            "CFBundlePackageType": "BNDL"
        ]
        try (info as NSDictionary).write(to: contents.appendingPathComponent("Info.plist"))
        for provider in icons {
            try Self.svg.write(
                to: folder.appendingPathComponent("\(provider.iconAssetName).svg"),
                atomically: true,
                encoding: .utf8
            )
        }
        return try #require(Bundle(url: root))
    }

    private func centreAlpha(of image: NSImage) throws -> CGFloat {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 30, pixelsHigh: 30,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: 30, height: 30))
        NSGraphicsContext.restoreGraphicsState()
        return try #require(rep.colorAt(x: 15, y: 15)).alphaComponent
    }

    @Test func loadsTheSVGFromTheBundleAsATemplate() throws {
        let bundle = try makeBundle(icons: [.claude])
        let image = ProviderIcon.templateImage(for: .claude, size: 15, bundle: bundle)
        #expect(image.isTemplate)
        #expect(image.size == NSSize(width: 15, height: 15))
        #expect(!image.representations.isEmpty)
        #expect(try centreAlpha(of: image) > 0.9)
    }

    @Test func aMissingIconIsAnEmptyImageOfTheRequestedSize() throws {
        let bundle = try makeBundle(icons: [.claude])
        let image = ProviderIcon.templateImage(for: .codex, size: 18, bundle: bundle)
        #expect(image.size == NSSize(width: 18, height: 18))
        #expect(image.representations.isEmpty)
    }

    @Test func imagesAreCachedPerProviderAndSize() throws {
        let bundle = try makeBundle(icons: [.claude, .codex])
        let first = ProviderIcon.templateImage(for: .claude, size: 15, bundle: bundle)
        #expect(ProviderIcon.templateImage(for: .claude, size: 15, bundle: bundle) === first)
        #expect(ProviderIcon.templateImage(for: .claude, size: 18, bundle: bundle) !== first)
        #expect(ProviderIcon.templateImage(for: .codex, size: 15, bundle: bundle) !== first)
        #expect(ProviderIcon.templateImage(for: .claude, size: 18, bundle: bundle).size.width == 18)
    }

    @Test func everyProviderHasAnIconNameTheBuildScriptCanFind() {
        let names = ProviderID.allCases.map(\.iconAssetName)
        #expect(Set(names).count == names.count)
        #expect(names.allSatisfy { $0.hasPrefix("Provider") })
    }
}
