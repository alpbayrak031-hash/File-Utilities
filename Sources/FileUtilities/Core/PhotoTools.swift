import CoreImage
import CoreImage.CIFilterBuiltins
import UniformTypeIdentifiers
import Vision

/// On-device photo work that isn't just a format or size change.
enum PhotoTools {
    // MARK: Background removal

    /// True on systems whose Vision framework can separate a subject from its background.
    static var canRemoveBackground: Bool {
        if #available(macOS 14, *) { return true }
        return false
    }

    /// Cuts the main subject out and leaves the rest transparent.
    static func removeBackground(_ src: URL, to dst: URL) throws {
        guard #available(macOS 14, *) else {
            throw AppError("Removing backgrounds needs macOS 14 or newer. Everything else in this tool works here.")
        }
        guard let image = CIImage(contentsOf: src, options: [.applyOrientationProperty: true]) else {
            throw AppError("Can't read this photo")
        }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(ciImage: image)
        try handler.perform([request])
        guard let result = request.results?.first, !result.allInstances.isEmpty else {
            throw AppError("No clear subject found in this photo")
        }
        let maskBuffer = try result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler)
        let mask = CIImage(cvPixelBuffer: maskBuffer)

        let filter = CIFilter.blendWithMask()
        filter.inputImage = image
        filter.maskImage = mask.transformed(by: CGAffineTransform(
            scaleX: image.extent.width / mask.extent.width,
            y: image.extent.height / mask.extent.height))
        filter.backgroundImage = CIImage(color: .clear).cropped(to: image.extent)
        guard let output = filter.outputImage else { throw AppError("Couldn't separate the subject") }
        try write(output, to: dst, type: .png)   // PNG keeps the transparency
    }

    // MARK: Scan cleanup

    struct ScanSettings {
        enum Look: String, CaseIterable, Identifiable {
            case colour = "Keep colours"
            case grey = "Grayscale"
            case blackWhite = "Black & white"
            var id: Self { self }
        }

        var straighten = true
        var look = Look.colour
        var brighten = 0.12
        var contrast = 1.25
    }

    /// Straightens a photographed page and cleans it up so it reads like a scan.
    static func cleanScan(_ src: URL, to dst: URL, settings: ScanSettings, type: UTType) throws {
        guard var image = CIImage(contentsOf: src, options: [.applyOrientationProperty: true]) else {
            throw AppError("Can't read this photo")
        }
        if settings.straighten, let corrected = straightened(image) { image = corrected }

        let controls = CIFilter.colorControls()
        controls.inputImage = image
        controls.brightness = Float(settings.brighten)
        controls.contrast = Float(settings.contrast)
        controls.saturation = settings.look == .colour ? 1 : 0
        image = controls.outputImage ?? image

        if settings.look == .blackWhite {
            // Otsu picks the ink/paper split per photo, which survives uneven lighting far better
            // than a fixed threshold or a divide-by-blur trick (both of which shredded thin strokes).
            let threshold = CIFilter.colorThresholdOtsu()
            threshold.inputImage = image
            image = threshold.outputImage ?? image
        }
        try write(image.atOrigin, to: dst, type: type)
    }

    /// Finds the page in the photo and flattens it to a rectangle.
    private static func straightened(_ image: CIImage) -> CIImage? {
        let request = VNDetectRectanglesRequest()
        request.minimumAspectRatio = 0.3
        request.maximumObservations = 1
        request.minimumConfidence = 0.6
        request.minimumSize = 0.3
        try? VNImageRequestHandler(ciImage: image).perform([request])
        guard let page = request.results?.first else { return nil }

        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: p.x * image.extent.width + image.extent.minX, y: p.y * image.extent.height + image.extent.minY)
        }
        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = image
        filter.topLeft = point(page.topLeft)
        filter.topRight = point(page.topRight)
        filter.bottomLeft = point(page.bottomLeft)
        filter.bottomRight = point(page.bottomRight)
        return filter.outputImage
    }

    // MARK: Upscale & sharpen

    struct UpscaleSettings {
        var factor = 2.0
        var sharpen = 0.4
    }

    static func upscale(_ src: URL, to dst: URL, settings: UpscaleSettings, type: UTType) throws {
        guard let image = CIImage(contentsOf: src, options: [.applyOrientationProperty: true]) else {
            throw AppError("Can't read this photo")
        }
        let pixels = image.extent.width * image.extent.height * settings.factor * settings.factor
        guard pixels < 240_000_000 else { throw AppError("That would be too large — try a smaller factor") }

        let scale = CIFilter.lanczosScaleTransform()
        scale.inputImage = image.clampedToExtent().cropped(to: image.extent.insetBy(dx: -4, dy: -4))
        scale.scale = Float(settings.factor)
        scale.aspectRatio = 1
        var output = (scale.outputImage ?? image).cropped(to: CGRect(
            x: 0, y: 0,
            width: (image.extent.width * settings.factor).rounded(),
            height: (image.extent.height * settings.factor).rounded()))

        if settings.sharpen > 0 {
            let sharpen = CIFilter.unsharpMask()
            sharpen.inputImage = output
            sharpen.radius = 2.0
            sharpen.intensity = Float(settings.sharpen)
            output = sharpen.outputImage ?? output
        }
        try write(output.atOrigin, to: dst, type: type)
    }

    // MARK: Shared

    private static func write(_ image: CIImage, to dst: URL, type: UTType) throws {
        let context = ImageProcessor.context
        let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let cg = context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: space) else {
            throw AppError("Couldn't render the result")
        }
        try ImageProcessor.writeCGImage(cg, to: dst, type: type, quality: 0.95)
    }
}
