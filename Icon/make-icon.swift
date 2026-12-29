// Draws the app icon. Usage: make-icon <output.png>  (1024 x 1024)
import AppKit

let size = 1024
let context = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func color(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

// Background tile with the standard macOS margins and a soft shadow.
let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                  cornerWidth: 186, cornerHeight: 186, transform: nil)
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24,
                  color: CGColor(gray: 0, alpha: 0.35))
context.addPath(tile)
context.setFillColor(color(0x16324F))
context.fillPath()
context.restoreGState()
context.saveGState()
context.addPath(tile)
context.clip()
let gradient = CGGradient(colorsSpace: nil, colors: [color(0x2B5D8C), color(0x10263F)] as CFArray,
                          locations: [0, 1])!
context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
context.restoreGState()

// Trunk and branches, reaching up into the ring.
let center = CGPoint(x: 512, y: 575)
context.setStrokeColor(color(0xF6E7CF))
context.setLineCap(.round)
context.setLineJoin(.round)
func line(_ from: CGPoint, _ to: CGPoint, _ width: CGFloat) {
    context.setLineWidth(width)
    context.move(to: from)
    context.addLine(to: to)
    context.strokePath()
}
line(CGPoint(x: 512, y: 205), CGPoint(x: 512, y: 640), 58)
line(CGPoint(x: 512, y: 490), CGPoint(x: 432, y: 570), 40)
line(CGPoint(x: 512, y: 530), CGPoint(x: 592, y: 610), 40)

// The canopy: a usage ring whose gap at the bottom lets the trunk through.
let segments: [(share: CGFloat, hex: Int)] = [(0.40, 0x5BD67B), (0.27, 0xFFB547), (0.19, 0x2FB8A6), (0.14, 0xB6EC6A)]
let opening: CGFloat = 40, gap: CGFloat = 5
let available = 360 - opening - gap * CGFloat(segments.count - 1)
var angle: CGFloat = 270 - opening / 2
context.setLineCap(.butt)
context.setLineWidth(112)
for segment in segments {
    let end = angle - available * segment.share
    context.setStrokeColor(color(segment.hex))
    context.addArc(center: center, radius: 214, startAngle: angle * .pi / 180,
                   endAngle: end * .pi / 180, clockwise: true)
    context.strokePath()
    angle = end - gap
}

let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
try bitmap.representation(using: .png, properties: [:])!
    .write(to: URL(filePath: CommandLine.arguments[1]))
