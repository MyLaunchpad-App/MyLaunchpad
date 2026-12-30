import AppKit
import QuartzCore

enum Render {
    static func canvas(_ width: CGFloat, _ height: CGFloat, _ scale: CGFloat, draw: () -> Void) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(
                data: nil, width: max(1, Int(width * scale)), height: max(1, Int(height * scale)),
                bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    private static func centered(_ text: String, font: NSFont, color: NSColor, in box: NSRect) {
        let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let size = string.size()
        string.draw(at: NSPoint(x: box.midX - size.width / 2, y: box.midY - size.height / 2))
    }

    static func calendar() -> CGImage? {
        let today = Date()
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.setLocalizedDateFormatFromTemplate("MMM")
        let month = formatter.string(from: today).uppercased()
        let day = String(Calendar(identifier: .gregorian).component(.day, from: today))
        return canvas(256, 256, 1) {
            let box = NSRect(x: 25, y: 25, width: 206, height: 206)
            let header = NSRect(x: 25, y: 173, width: 206, height: 58)
            let paper = NSRect(x: 25, y: 25, width: 206, height: 148)
            NSBezierPath(roundedRect: box, xRadius: 46, yRadius: 46).addClip()
            NSColor.white.setFill()
            box.fill()
            NSColor(srgbRed: 0.95, green: 0.27, blue: 0.23, alpha: 1).setFill()
            header.fill()
            centered(month, font: .systemFont(ofSize: 36, weight: .semibold), color: .white, in: header)
            centered(day, font: .systemFont(ofSize: 112), color: NSColor(white: 0.15, alpha: 1), in: paper)
        }
    }

    static func icon(_ path: String) -> CGImage? {
        let image = NSWorkspace.shared.icon(forFile: path)
        return canvas(256, 256, 1) {
            image.draw(in: NSRect(x: 0, y: 0, width: 256, height: 256))
        }
    }

    static func label(_ text: String, width: CGFloat, height: CGFloat, scale: CGFloat,
                      size: CGFloat = 13) -> CGImage? {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        shadow.shadowBlurRadius = 2
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        let string = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: size),
            .foregroundColor: NSColor.white,
            .paragraphStyle: style,
            .shadow: shadow
        ])
        return canvas(width, height, scale) {
            string.draw(
                with: NSRect(x: 0, y: 0, width: width, height: height),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
            )
        }
    }
}

@MainActor
final class Tile {
    let signature: String
    let root = CALayer()
    let icon = CALayer()
    var pictures: [(id: String, layer: CALayer)] = []
    var fresh = true

    init(entry: Entry, children: [String], name: String, cell: CGSize, side: CGFloat, scale: CGFloat) {
        signature = Tile.sign(entry: entry, children: children, name: name)
        let textHeight = Tile.textHeight(side)
        let block = Tile.block(side)
        let top = (cell.height + block) / 2
        root.bounds = CGRect(origin: .zero, size: cell)
        icon.frame = CGRect(x: (cell.width - side) / 2, y: top - side, width: side, height: side)
        root.addSublayer(icon)

        let label = CALayer()
        let width = max(20, cell.width - 8)
        label.frame = CGRect(x: (cell.width - width) / 2, y: top - block, width: width, height: textHeight)
        label.contents = Render.label(name, width: width, height: textHeight, scale: scale,
                                      size: Tile.fontSize(side))
        root.addSublayer(label)

        if entry.isFolder {
            let plate = CALayer()
            plate.frame = icon.bounds.insetBy(dx: side * 0.095, dy: side * 0.095)
            plate.cornerRadius = plate.bounds.width * 0.16
            plate.cornerCurve = .continuous
            plate.backgroundColor = NSColor.white.withAlphaComponent(0.45).cgColor
            icon.addSublayer(plate)
            let small = plate.bounds.width * 0.225
            let step = plate.bounds.width * 0.26
            let edge = plate.bounds.width * 0.24 - small / 2
            for (index, id) in children.prefix(9).enumerated() {
                let mini = CALayer()
                let column = CGFloat(index % 3)
                let row = CGFloat(index / 3)
                mini.frame = CGRect(
                    x: edge + column * step,
                    y: plate.bounds.height - edge - small - row * step,
                    width: small, height: small
                )
                mini.minificationFilter = .trilinear
                plate.addSublayer(mini)
                pictures.append((id, mini))
            }
        } else {
            icon.minificationFilter = .trilinear
            pictures.append((entry.id, icon))
        }
    }

    static func fontSize(_ side: CGFloat) -> CGFloat { min(17, max(11, side * 0.138)) }
    static func textHeight(_ side: CGFloat) -> CGFloat { (fontSize(side) * 1.6).rounded(.up) }
    static func block(_ side: CGFloat) -> CGFloat { side * 1.025 + textHeight(side) }

    static func sign(entry: Entry, children: [String], name: String) -> String {
        ([entry.id, name] + children).joined(separator: "\n")
    }

    func apply(_ images: [String: CGImage]) {
        for picture in pictures where picture.layer.contents == nil {
            if let image = images[picture.id] { picture.layer.contents = image }
        }
    }
}
