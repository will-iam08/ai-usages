import AppKit
import SwiftUI

struct ProviderIcon: View {
    let provider: ProviderID
    var size: CGFloat = 16

    var body: some View {
        Image(nsImage: Self.templateImage(for: provider, size: size))
            .renderingMode(.template)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private struct CacheKey: Hashable {
        let provider: ProviderID
        let size: CGFloat
        let bundle: URL
    }

    @MainActor
    private static var cache: [CacheKey: NSImage] = [:]

    /// The icon as a template image of `size`, drawn from the SVG in the
    /// app's `Resources/ProviderIcons`. A missing file gives an empty image,
    /// so a card never loses its layout over it. Images are kept per
    /// provider and size, so a redraw does not parse the SVG again.
    @MainActor
    static func templateImage(
        for provider: ProviderID,
        size: CGFloat,
        bundle: Bundle = .main
    ) -> NSImage {
        let key = CacheKey(provider: provider, size: size, bundle: bundle.bundleURL)
        if let cached = cache[key] { return cached }

        let image: NSImage
        if let url = bundle.url(
            forResource: provider.iconAssetName,
            withExtension: "svg",
            subdirectory: "ProviderIcons"
        ), let loaded = NSImage(contentsOf: url) {
            loaded.size = NSSize(width: size, height: size)
            loaded.isTemplate = true
            image = loaded
        } else {
            image = NSImage(size: NSSize(width: size, height: size))
        }
        cache[key] = image
        return image
    }
}
