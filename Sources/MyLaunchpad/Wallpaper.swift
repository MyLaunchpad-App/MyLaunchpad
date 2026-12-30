import CoreImage
import Foundation
import ImageIO

enum Wallpaper {
    static func blurred(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1200
        ]
        guard let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let input = CIImage(cgImage: small)
        let output = input.clampedToExtent()
            .applyingGaussianBlur(sigma: 24)
            .cropped(to: input.extent)
        return CIContext().createCGImage(output, from: input.extent)
    }
}
