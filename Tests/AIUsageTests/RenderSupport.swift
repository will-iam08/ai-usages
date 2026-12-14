import AppKit
import SwiftUI
@testable import AIUsage

/// A SwiftUI view drawn offscreen into a canvas this file creates, which
/// starts fully transparent. (`ImageRenderer.cgImage` reuses its buffer, so a
/// transparent render can come back holding an earlier render's pixels.)
/// Liquid Glass does not draw offscreen: glass comes out transparent, and only
/// what a view paints for itself is opaque.
@MainActor
struct RenderedView {
    let width: Int
    let height: Int
    private let alpha: [UInt8]

    private init?(context: CGContext) {
        guard let data = context.data else { return nil }
        width = context.width
        height = context.height
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        var alpha: [UInt8] = []
        alpha.reserveCapacity(width * height)
        for y in 0..<height {
            for x in 0..<width {
                alpha.append(bytes[y * context.bytesPerRow + x * 4 + 3])
            }
        }
        self.alpha = alpha
    }

    static func of(_ view: some View) -> RenderedView? {
        capture(ImageRenderer(content: view))
    }

    static func capture(_ renderer: ImageRenderer<some View>) -> RenderedView? {
        var rendered: RenderedView?
        renderer.render(rasterizationScale: 1) { size, draw in
            guard let context = CGContext(
                data: nil,
                width: Int(size.width.rounded(.up)),
                height: Int(size.height.rounded(.up)),
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return
            }
            draw(context)
            rendered = RenderedView(context: context)
        }
        return rendered
    }

    func opacity(x: Int, y: Int) -> UInt8 {
        alpha[y * width + x]
    }

    var fourCornerOpacities: [UInt8] {
        [opacity(x: 1, y: 1), opacity(x: width - 2, y: 1),
         opacity(x: 1, y: height - 2), opacity(x: width - 2, y: height - 2)]
    }

    /// Opaqueness in the central region, beyond the rounded corners.
    var centerIsOpaque: Bool {
        let rows = (height / 3)..<(2 * height / 3)
        let columns = (width / 3)..<(2 * width / 3)
        return rows.allSatisfy { y in columns.allSatisfy { x in opacity(x: x, y: y) == 255 } }
    }

    /// Pixels short of fully opaque.
    var translucentPixels: Int { inner { $0 < 255 } }

    /// Pixels the view painted at all.
    var paintedPixels: Int { inner { $0 > 0 } }

    /// Pixels painted fully opaque.
    var opaquePixels: Int { inner { $0 == 255 } }

    /// Counts pixels by alpha. The outermost ring is left out: a size that is
    /// not a whole number of points leaves its edge partly covered.
    private func inner(_ matches: (UInt8) -> Bool) -> Int {
        guard width > 2, height > 2 else { return 0 }
        var count = 0
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) where matches(alpha[y * width + x]) {
                count += 1
            }
        }
        return count
    }
}

@MainActor
struct FakeLaunchAtLoginService: LaunchAtLoginServicing {
    var status: LaunchAtLoginStatus { .notRegistered }
    func register() throws {}
    func unregister() throws {}
}
