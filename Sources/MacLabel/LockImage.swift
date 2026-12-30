import AppKit
import ImageIO

/// Draws the lock label onto a wallpaper. Works in real pixels at 8 bits
/// per channel: NSImage.lockFocus would double the canvas on a Retina
/// display and hold gigabytes for a large wallpaper.
enum LockImage {
    struct Label {
        let name: String
        let colorHex: String
        let fontSize: Double
        let backgroundOpacity: Double
    }

    /// JPEG of the wallpaper with the label box centered on it. Centered, so
    /// the fill-crop the lock screen applies at the edges can never cut it off.
    /// `screenSize` is in points, `screenScale` is pixels per point.
    static func jpeg(wallpaperPath: String, screenSize: CGSize, screenScale: CGFloat, label: Label) -> Data? {
        guard screenSize.width > 0, screenSize.height > 0,
              let wallpaper = load(path: wallpaperPath,
                                   screenPixels: CGSize(width: screenSize.width * screenScale,
                                                        height: screenSize.height * screenScale)),
              let context = makeContext(for: wallpaper) else { return nil }

        let canvas = CGSize(width: wallpaper.width, height: wallpaper.height)
        context.draw(wallpaper, in: CGRect(origin: .zero, size: canvas))

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        draw(label, canvas: canvas, scale: canvas.height / screenSize.height)
        NSGraphicsContext.restoreGraphicsState()

        guard let result = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: result)
            .representation(using: .jpeg, properties: [.compressionFactor: 0.9])
    }

    /// Decodes the wallpaper no larger than the screen needs.
    private static func load(path: String, screenPixels: CGSize) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let info = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int else { return nil }
        // EXIF orientations 5...8 are rotated by 90 degrees.
        let isRotated = (info[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        let imageSize = isRotated ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
        return CGImageSourceCreateThumbnailAtIndex(source, index, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCache: false,
            kCGImageSourceThumbnailMaxPixelSize: Settings.bakeMaxPixelSize(image: imageSize, screenPixels: screenPixels),
        ] as CFDictionary)
    }

    /// Keeps the wallpaper's own color space when a bitmap can use it.
    private static func makeContext(for image: CGImage) -> CGContext? {
        let spaces = [image.colorSpace, CGColorSpace(name: CGColorSpace.sRGB)].compactMap { $0 }
        return spaces.lazy.filter { $0.model == .rgb }.compactMap {
            CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                      space: $0, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        }.first
    }

    private static func draw(_ label: Label, canvas: CGSize, scale: CGFloat) {
        let rgb = Settings.rgb(fromHex: label.colorHex)
        let fontSize = label.fontSize * scale
        let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
        let color = NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        let text = label.name as NSString
        let textSize = text.size(withAttributes: [.font: font])
        let padding = NSSize(width: fontSize * 0.6, height: fontSize * 0.35)
        let boxSize = NSSize(width: textSize.width + padding.width * 2,
                             height: textSize.height + padding.height * 2)
        let boxRect = NSRect(origin: Settings.centeredOrigin(container: canvas, box: boxSize), size: boxSize)

        NSColor.black.withAlphaComponent(label.backgroundOpacity).setFill()
        NSBezierPath(roundedRect: boxRect, xRadius: fontSize * 0.45, yRadius: fontSize * 0.45).fill()
        text.draw(at: NSPoint(x: boxRect.minX + padding.width, y: boxRect.minY + padding.height),
                  withAttributes: [.font: font, .foregroundColor: color])
    }
}
