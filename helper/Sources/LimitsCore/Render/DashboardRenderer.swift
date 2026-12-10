import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A rendered dashboard: the logical 1-bit image, what it says, and the hash
/// that tells `PushPolicy` whether the content changed.
public struct RenderedDashboard: Sendable {
    public let content: DashboardContent
    public let layout: DashboardLayout
    /// The image at the logical size, before the panel's rotation.
    public let bitmap: MonoBitmap
    /// `content.contentHash(width:height:)`: stable across processes and
    /// independent of the "Updated" clock.
    public let contentHash: String

    /// MONO frame bytes for a panel with this rotation.
    public func frame(rotation: PanelRotation) -> Data {
        bitmap.frame(rotation: rotation)
    }
}

/// Draws the dashboard with CoreGraphics into 8-bit grayscale, with
/// antialiasing and font smoothing off, then thresholds it to 1 bit.
public enum DashboardRenderer {
    /// Renders a display state at a logical size. For a panel, take the size
    /// from `PanelRotation.logicalSize(nativeWidth:nativeHeight:)` and pack
    /// with `RenderedDashboard.frame(rotation:)`.
    public static func render(
        _ state: DisplayState,
        width: Int,
        height: Int,
        clock: ClockFormat = ClockFormat()
    ) -> RenderedDashboard {
        render(DashboardContent(state: state, clock: clock), width: width, height: height)
    }

    /// Renders content that is already formatted.
    public static func render(_ content: DashboardContent, width: Int, height: Int) -> RenderedDashboard {
        let layout = DashboardLayout(content: content, width: width, height: height)
        return RenderedDashboard(
            content: content,
            layout: layout,
            bitmap: draw(layout),
            contentHash: content.contentHash(width: width, height: height)
        )
    }

    /// Draws a layout and thresholds it at 128.
    public static func draw(_ layout: DashboardLayout) -> MonoBitmap {
        let width = layout.width, height = layout.height
        guard width > 0, height > 0 else { return MonoBitmap(width: max(0, width), height: max(0, height)) }
        var gray = [UInt8](repeating: 255, count: width * height)
        gray.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return }

            context.setAllowsAntialiasing(false)
            context.setShouldAntialias(false)
            context.setAllowsFontSmoothing(false)
            context.setShouldSmoothFonts(false)
            context.setAllowsFontSubpixelPositioning(false)
            context.setShouldSubpixelPositionFonts(false)
            context.setAllowsFontSubpixelQuantization(false)
            context.setShouldSubpixelQuantizeFonts(false)
            context.interpolationQuality = .none

            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setFillColor(gray: 0, alpha: 1)

            // Layout coordinates grow downward; CoreGraphics' grow upward.
            func fill(_ rect: DashboardLayout.Rect) {
                guard rect.width > 0, rect.height > 0 else { return }
                context.fill(CGRect(x: rect.x, y: height - rect.maxY, width: rect.width, height: rect.height))
            }

            for rule in layout.rules { fill(rule) }

            for bar in layout.bars {
                let o = bar.outline, t = bar.thickness
                fill(.init(x: o.x, y: o.y, width: o.width, height: t))
                fill(.init(x: o.x, y: o.maxY - t, width: o.width, height: t))
                fill(.init(x: o.x, y: o.y, width: t, height: o.height))
                fill(.init(x: o.maxX - t, y: o.y, width: t, height: o.height))
                guard let f = bar.fill else { continue }
                switch bar.pattern {
                case .solid:
                    fill(f)
                case .checker:
                    // Pixel (x, y) is black when x + y is even, in screen
                    // coordinates, so the pattern does not depend on the bar.
                    for y in f.y..<f.maxY {
                        var x = f.x + ((f.x + y) & 1)
                        while x < f.maxX {
                            fill(.init(x: x, y: y, width: 1, height: 1))
                            x += 2
                        }
                    }
                }
            }

            context.textMatrix = .identity
            for text in layout.texts {
                context.textPosition = CGPoint(x: CGFloat(text.x), y: CGFloat(height - text.baseline))
                CTLineDraw(DashboardLayout.line(text.string, text.font), context)
            }
        }
        return MonoBitmap(gray: gray, width: width, height: height)
    }
}

// MARK: - PNG

extension MonoBitmap {
    public enum PNGError: Error {
        case encodeFailed
        case decodeFailed
    }

    /// The bitmap as an 8-bit grayscale CGImage: 0 for black, 255 for white.
    public func cgImage() -> CGImage? {
        let gray = black.map { $0 ? UInt8(0) : UInt8(255) }
        guard let provider = CGDataProvider(data: Data(gray) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )
    }

    /// A grayscale PNG of the bitmap.
    public func pngData() throws -> Data {
        guard let image = cgImage() else { throw PNGError.encodeFailed }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw PNGError.encodeFailed }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw PNGError.encodeFailed }
        return data as Data
    }

    /// Reads a PNG (or any image ImageIO reads) and thresholds it at 128.
    public init(png data: Data) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw PNGError.decodeFailed }
        let width = image.width, height = image.height
        var gray = [UInt8](repeating: 255, count: width * height)
        let drawn = gray.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { throw PNGError.decodeFailed }
        self.init(gray: gray, width: width, height: height)
    }
}
