import Foundation

public struct ArtworkPalette: Equatable, Sendable {
    public struct RGB: Equatable, Sendable {
        public let red, green, blue: Double

        init(_ value: Int) {
            red = Double(value >> 16 & 255) / 255
            green = Double(value >> 8 & 255) / 255
            blue = Double(value & 255) / 255
        }

        func blend(_ scale: Double, floor: Double) -> RGB {
            func channel(_ x: Double) -> Int { Int((floor + x * scale) * 255) }
            return RGB(channel(red) << 16 | channel(green) << 8 | channel(blue))
        }

        var luminance: Double {
            func linear(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }
    }

    public let background, highlight: RGB
    public var contrast: Double { (highlight.luminance + 0.05) / (background.luminance + 0.05) }
    public static let neutral = ArtworkPalette(base: RGB(0x24406a), tint: RGB(0x24f3df))

    private init(base: RGB, tint: RGB) {
        background = base.blend(0.33, floor: 0.03)
        let accent = tint.blend(0.55, floor: 0.45)
        highlight = (accent.luminance + 0.05) / (background.luminance + 0.05) >= 4.5 ? accent : RGB(0xffffff)
    }

    public init?(average: String?, accent: String?) {
        func parse(_ raw: String?) -> RGB? {
            guard let raw, raw.count == 7, raw.first == "#", raw.dropFirst().allSatisfy(\.isHexDigit),
                  let value = Int(raw.dropFirst(), radix: 16) else { return nil }
            return RGB(value)
        }
        guard let base = parse(average) ?? parse(accent) else { return nil }
        self.init(base: base, tint: parse(accent) ?? base)
    }

    public init?(rgba: [UInt8]) {
        guard rgba.count <= 64 * 64 * 4, rgba.count.isMultiple(of: 4) else { return nil }
        var r = 0, g = 0, b = 0, count = 0, peak = 0, color = 0
        for i in stride(from: 0, to: rgba.count, by: 4) where rgba[i + 3] >= 128 {
            let x = Int(rgba[i]), y = Int(rgba[i+1]), z = Int(rgba[i+2])
            r += x
            g += y
            b += z
            count += 1
            let saturation = max(x,y,z) - min(x,y,z)
            if saturation > peak {
                peak = saturation
                color = x << 16 | y << 8 | z
            }
        }
        guard count > 0 else { return nil }
        let base = RGB((r / count) << 16 | (g / count) << 8 | (b / count))
        self.init(base: base, tint: peak > 0 ? RGB(color) : base)
    }
}
