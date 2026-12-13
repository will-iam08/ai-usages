// Draws the app icon: a rounded square of cool glass with a gauge arc and a
// usage bar. CoreGraphics only, so it runs under the Command Line Tools.
//
// Usage: swift scripts/render_app_icon.swift <output.png>   (writes 1024 x 1024)

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: render_app_icon.swift <output.png>\n".utf8))
    exit(2)
}
let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])

let side = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
guard let context = CGContext(
    data: nil,
    width: side,
    height: side,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: space,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    FileHandle.standardError.write(Data("could not create a bitmap context\n".utf8))
    exit(1)
}

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
}

// The macOS icon grid: an 824-point tile inside the 1024-point canvas, which
// leaves room for the shadow.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

// Shadow under the tile.
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: color(0x000000, 0.38))
context.addPath(tilePath)
context.setFillColor(color(0x1B2B6B))
context.fillPath()
context.restoreGState()

// The body: a cool gradient with a sheen across the top.
context.saveGState()
context.addPath(tilePath)
context.clip()
context.drawLinearGradient(
    gradient([color(0x6AD3FF), color(0x3B6BFF), color(0x2B1FA0)], [0, 0.55, 1]),
    start: CGPoint(x: 512, y: 924),
    end: CGPoint(x: 512, y: 100),
    options: []
)
context.drawLinearGradient(
    gradient([color(0xFFFFFF, 0.38), color(0xFFFFFF, 0)], [0, 1]),
    start: CGPoint(x: 512, y: 924),
    end: CGPoint(x: 512, y: 520),
    options: []
)
context.restoreGState()

// A rim of light around the edge.
context.saveGState()
context.addPath(tilePath)
context.setStrokeColor(color(0xFFFFFF, 0.55))
context.setLineWidth(4)
context.strokePath()
context.restoreGState()

// The gauge: a 270 degree arc that opens at the bottom, 72 percent full.
let center = CGPoint(x: 512, y: 548)
let radius: CGFloat = 236
let gaugeStart = CGFloat.pi * 1.25
let gaugeSweep = CGFloat.pi * 1.5
let filled: CGFloat = 0.72

func arc(to fraction: CGFloat) {
    context.addArc(
        center: center,
        radius: radius,
        startAngle: gaugeStart,
        endAngle: gaugeStart - gaugeSweep * fraction,
        clockwise: true
    )
}

context.saveGState()
context.setLineCap(.round)
context.setLineWidth(70)
arc(to: 1)
context.setStrokeColor(color(0xFFFFFF, 0.26))
context.strokePath()

context.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: color(0x0A1060, 0.45))
arc(to: filled)
context.setStrokeColor(color(0xFFFFFF, 0.97))
context.strokePath()
context.restoreGState()

// The knob where the arc ends.
let knobAngle = gaugeStart - gaugeSweep * filled
let knob = CGPoint(x: center.x + radius * cos(knobAngle), y: center.y + radius * sin(knobAngle))
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -5), blur: 12, color: color(0x0A1060, 0.5))
context.setFillColor(color(0xFFFFFF))
context.fillEllipse(in: CGRect(x: knob.x - 46, y: knob.y - 46, width: 92, height: 92))
context.restoreGState()
context.setFillColor(color(0x3B6BFF))
context.fillEllipse(in: CGRect(x: knob.x - 20, y: knob.y - 20, width: 40, height: 40))

// A usage bar under the gauge.
let bar = CGRect(x: 312, y: 238, width: 400, height: 46)
context.setFillColor(color(0xFFFFFF, 0.26))
context.addPath(CGPath(roundedRect: bar, cornerWidth: 23, cornerHeight: 23, transform: nil))
context.fillPath()
context.setFillColor(color(0xFFFFFF, 0.97))
context.addPath(CGPath(
    roundedRect: CGRect(x: bar.minX, y: bar.minY, width: bar.width * 0.55, height: bar.height),
    cornerWidth: 23,
    cornerHeight: 23,
    transform: nil
))
context.fillPath()

guard let image = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(
          outputURL as CFURL,
          UTType.png.identifier as CFString,
          1,
          nil
      )
else {
    FileHandle.standardError.write(Data("could not write \(outputURL.path)\n".utf8))
    exit(1)
}
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else {
    FileHandle.standardError.write(Data("could not finish \(outputURL.path)\n".utf8))
    exit(1)
}
print("wrote \(outputURL.path)")
