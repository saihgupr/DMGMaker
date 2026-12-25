import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// Fits a custom image to the DMG canvas and blurs it.
/// The window preview and the exported DMG both use this, so they match.
@MainActor
struct BackgroundRenderer {
    static let canvasSize = CGSize(width: 600, height: 600)
    private static let scale: CGFloat = 2 // Retina
    private static let maxBlurRadius: Double = 30 // points, at 100%
    private static let context = CIContext()
    private static let pixelRect = CGRect(x: 0, y: 0,
                                          width: canvasSize.width * scale,
                                          height: canvasSize.height * scale)

    private let base: CIImage

    init?(url: URL) {
        guard let source = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]),
              !source.extent.isEmpty else { return nil }

        // Aspect fill, centered
        let target = Self.pixelRect
        let fill = max(target.width / source.extent.width, target.height / source.extent.height)

        let resize = CIFilter.lanczosScaleTransform()
        resize.inputImage = source.clampedToExtent()
        resize.scale = Float(fill)
        resize.aspectRatio = 1
        guard let resized = resize.outputImage else { return nil }

        let scaled = source.extent.applying(CGAffineTransform(scaleX: fill, y: fill))
        base = resized
            .transformed(by: CGAffineTransform(translationX: target.midX - scaled.midX,
                                               y: target.midY - scaled.midY))
            .cropped(to: target)
    }

    /// `blur` ranges from 0 (untouched) to 1.
    func image(blur: Double) -> NSImage? {
        var output = base
        if blur > 0 {
            // Clamping first keeps the edges from fading to transparent
            output = base.clampedToExtent()
                .applyingGaussianBlur(sigma: blur * Self.maxBlurRadius * Double(Self.scale))
                .cropped(to: Self.pixelRect)
        }
        guard let cgImage = Self.context.createCGImage(output, from: Self.pixelRect) else { return nil }
        return NSImage(cgImage: cgImage, size: Self.canvasSize)
    }
}
