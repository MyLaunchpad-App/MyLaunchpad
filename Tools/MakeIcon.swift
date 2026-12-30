import AppKit

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
}

func picture(_ pixels: Int) -> Data? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ),
          let gradient = CGGradient(
            colorsSpace: space,
            colors: [color(0.10, 0.72, 0.70), color(0.10, 0.30, 0.62)] as CFArray,
            locations: [0, 1]
          ) else { return nil }
    let scale = CGFloat(pixels) / 1024
    context.scaleBy(x: scale, y: scale)

    context.saveGState()
    context.addPath(CGPath(
        roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
        cornerWidth: 185, cornerHeight: 185, transform: nil
    ))
    context.clip()
    context.drawLinearGradient(
        gradient, start: CGPoint(x: 100, y: 924), end: CGPoint(x: 924, y: 100), options: []
    )
    context.restoreGState()

    context.setFillColor(color(1, 1, 1))
    for corner in [CGPoint(x: 272, y: 542), CGPoint(x: 272, y: 272), CGPoint(x: 542, y: 272)] {
        context.addPath(CGPath(
            roundedRect: CGRect(x: corner.x, y: corner.y, width: 210, height: 210),
            cornerWidth: 54, cornerHeight: 54, transform: nil
        ))
        context.fillPath()
    }
    context.setFillColor(color(1.0, 0.62, 0.20))
    context.fillEllipse(in: CGRect(x: 542, y: 542, width: 210, height: 210))

    guard let image = context.makeImage() else { return nil }
    return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let name = "icon_\(size)x\(size)" + (factor == 2 ? "@2x" : "") + ".png"
        guard let data = picture(size * factor) else { exit(1) }
        do {
            try data.write(to: folder.appendingPathComponent(name))
        } catch {
            print(error.localizedDescription)
            exit(1)
        }
    }
}
