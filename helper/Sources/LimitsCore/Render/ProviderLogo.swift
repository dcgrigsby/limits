import CoreGraphics
import Foundation
import ImageIO

/// The mark drawn under each of a provider's dials: Claude's for `claude`,
/// the ChatGPT (OpenAI) mark for `codex`. The images are 1-bit-style
/// grayscale PNGs, black on white, embedded by `scripts/gen-provider-logos.sh`.
public enum ProviderLogo {
    /// Whether a provider has a logo; one without shows its name instead.
    public static func has(_ id: String) -> Bool {
        pngBase64[id] != nil
    }

    /// The logo for a provider id, decoded from its embedded PNG.
    public static func image(for id: String) -> CGImage? {
        guard let text = pngBase64[id],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
