import AppKit
import CoreGraphics
import ImageIO

// NASA/LRO color albedo is from the original Answer Fireworks plug-in, never downloaded at runtime.
// Only this local asset is decoded; no application or screen content is read.
internal enum MoonRenderer {
    private static let resolution = 512
    private static let extent = 1.065
    private static func smooth(_ low: Double, _ high: Double, _ value: Double) -> Double {
        let t = max(0, min(1, (value - low) / (high - low)))
        return t * t * (3 - 2 * t)
    }

    static func makeTexture(from assetURL: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(assetURL as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let width = image.width, height = image.height
        guard width > 1, height > 1, width <= 8192, height <= 4096 else { return nil }
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        var sourcePixels = [UInt8](repeating: 0, count: width * height * 4)
        let decoded = sourcePixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let bitmap = CGContext(data: bytes.baseAddress, width: width, height: height,
                                         bitsPerComponent: 8, bytesPerRow: width * 4,
                                         space: space, bitmapInfo: info) else { return false }
            bitmap.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard decoded else { return nil }

        // Bilinear sampling prevents the source map from becoming blocky when
        // compressed near the visible limb. u=0.5 is zero longitude; north is up.
        func sample(u: Double, v: Double, channel: Int) -> Double {
            let px = max(0, min(Double(width - 1), u * Double(width - 1)))
            let py = max(0, min(Double(height - 1), v * Double(height - 1)))
            let x = Int(px), y = Int(py)
            let nx = min(width - 1, x + 1), ny = min(height - 1, y + 1)
            let fx = px - Double(x), fy = py - Double(y)
            let a = Double(sourcePixels[(y * width + x) * 4 + channel])
            let b = Double(sourcePixels[(y * width + nx) * 4 + channel])
            let c = Double(sourcePixels[(ny * width + x) * 4 + channel])
            let d = Double(sourcePixels[(ny * width + nx) * 4 + channel])
            return ((a + (b - a) * fx) * (1 - fy) + (c + (d - c) * fx) * fy) / 255
        }
        let side = resolution
        let pixelRadius = Double(side) / (extent * 2)
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for row in 0..<side {
            let y = (Double(side) * 0.5 - Double(row) - 0.5) / pixelRadius
            for column in 0..<side {
                let x = (Double(column) + 0.5 - Double(side) * 0.5) / pixelRadius
                let radius = sqrt(x * x + y * y)
                guard radius < 1.03 else { continue }
                let normalizer = max(1, radius / 0.9999)
                let sx = x / normalizer, sy = y / normalizer
                let z = sqrt(max(0, 1 - sx * sx - sy * sy))
                let u = 0.5 + atan2(sx, z) / (2 * Double.pi)
                let v = 0.5 - asin(max(-1, min(1, sy))) / Double.pi
                let red = sample(u: u, v: v, channel: 0)
                let green = sample(u: u, v: v, channel: 1)
                let blue = sample(u: u, v: v, channel: 2)
                let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
                let pale = 0.10 + 0.89 * pow(luminance, 0.88)
                let limb = 0.95 + 0.05 * pow(z, 0.4)
                // A six-percent radial feather is about 2–3 points at typical
                // window sizes. The lunar surface itself stays sharply detailed.
                let alpha = 1 - smooth(0.97, 1.03, radius)
                let channels = [red, green, blue]
                let index = (row * side + column) * 4
                for channel in 0..<3 {
                    let value = (pale + 0.20 * (channels[channel] - luminance)) * limb
                    pixels[index + channel] = UInt8(max(0, min(255, value * alpha * 255)))
                }
                pixels[index + 3] = UInt8(max(0, min(255, alpha * 255)))
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: side * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: info),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
