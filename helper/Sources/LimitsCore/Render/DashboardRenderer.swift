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
    /// independent of the clock.
    public let contentHash: String

    /// MONO frame bytes for a panel with this rotation.
    public func frame(rotation: PanelRotation) -> Data {
        bitmap.frame(rotation: rotation)
    }
}

/// Draws the dashboard with CoreGraphics into 8-bit grayscale, then
/// thresholds it to 1 bit. Shapes, logos and text are smoothed, so the threshold
/// keeps exactly the pixels more than half covered: curves come out clean and
/// the same on every run. Font smoothing and subpixel positioning stay off.
public enum DashboardRenderer {
    /// Renders a display state at a logical size. For a panel, take the size
    /// from `PanelRotation.logicalSize(nativeWidth:nativeHeight:)` and pack
    /// with `RenderedDashboard.frame(rotation:)`.
    public static func render(_ state: DisplayState, width: Int, height: Int) -> RenderedDashboard {
        render(DashboardContent(state: state), width: width, height: height)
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

            context.setAllowsAntialiasing(true)
            context.setShouldAntialias(true)
            context.setAllowsFontSmoothing(false)
            context.setShouldSmoothFonts(false)
            context.setAllowsFontSubpixelPositioning(false)
            context.setShouldSubpixelPositionFonts(false)
            context.setAllowsFontSubpixelQuantization(false)
            context.setShouldSubpixelQuantizeFonts(false)
            context.interpolationQuality = .none

            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))

            // Layout coordinates grow downward; CoreGraphics' grow upward.
            for shape in layout.shapes {
                context.setFillColor(gray: shape.ink == .black ? 0 : 1, alpha: 1)
                context.beginPath()
                for path in shape.paths where path.count > 2 {
                    context.addLines(between: path.map { CGPoint(x: $0.x, y: Double(height) - $0.y) })
                    context.closePath()
                }
                context.fillPath(using: .evenOdd)
            }

            // Logos: scaled smoothly, then thresholded with everything else.
            context.interpolationQuality = .high
            for logo in layout.logos {
                guard let image = ProviderLogo.image(for: logo.provider) else { continue }
                let r = logo.rect
                context.draw(image, in: CGRect(x: r.x, y: height - r.maxY, width: r.width, height: r.height))
            }

            context.textMatrix = .identity
            for text in layout.texts {
                context.textPosition = CGPoint(x: CGFloat(text.x), y: CGFloat(height - text.baseline))
                CTLineDraw(DashboardLayout.line(text.string, text.font, ink: text.ink), context)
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
