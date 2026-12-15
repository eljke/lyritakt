import ImageIO
import PlaybackCore
import SwiftUI
import UIKit

extension ArtworkPalette.RGB {
    var color: Color { Color(red: red, green: green, blue: blue) }
}

struct Artwork {
    let url: URL
    let image: UIImage
    let fallback: ArtworkPalette?

    static func decode(_ data: Data, url: URL, sample: Bool) async -> Artwork? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 320,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return Artwork(url: url, image: UIImage(cgImage: image), fallback: sample ? palette(image) : nil)
    }

    private static func palette(_ image: CGImage) -> ArtworkPalette? {
        var pixels = [UInt8](repeating: 0, count: 48 * 48 * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 48, height: 48, bitsPerComponent: 8,
                                          bytesPerRow: 192, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: 48, height: 48))
            return true
        }
        return drawn ? ArtworkPalette(rgba: pixels) : nil
    }
}
