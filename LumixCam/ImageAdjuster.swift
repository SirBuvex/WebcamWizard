import CoreGraphics
import CoreImage
import Foundation
import LumixPTP

/// Settings for the colour stage. Neutral values leave the image untouched.
struct ImageAdjustments: Equatable {
    var enabled = true
    var contrast = 1.0       // 0.5 … 1.5
    var brightness = 0.0     // −0.3 … 0.3
    var saturation = 1.0     // 0 … 2
    var lutIntensity = 1.0   // 0 … 1
    var lut: CubeLUT?
    /// Built-in log → Rec.709 conversion (output profile), applied first. Independent of `enabled`.
    var conversion: CubeLUT?

    var isNeutral: Bool {
        conversion == nil
            && (!enabled || (contrast == 1 && brightness == 0 && saturation == 1 && (lut == nil || lutIntensity == 0)))
    }
}

/// Applies LUT and contrast/brightness/saturation to each live view frame on the GPU, before
/// it goes to the preview and the virtual camera. Settings are changed on the main thread and
/// read by the frame pump, so they are guarded by a lock. With neutral settings the frame is
/// passed through without any work.
final class ImageAdjuster: @unchecked Sendable {
    private let lock = NSLock()
    private var _settings = ImageAdjustments()
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    var settings: ImageAdjustments {
        get { lock.withLock { _settings } }
        set { lock.withLock { _settings = newValue } }
    }

    func apply(_ image: CGImage) -> CGImage {
        let s = settings
        guard !s.isNeutral else { return image }
        var output = CIImage(cgImage: image)

        // 1. Output profile: camera log → Rec.709.
        if let conversion = s.conversion {
            output = output.applyingFilter("CIColorCubeWithColorSpace", parameters: [
                "inputCubeDimension": conversion.size,
                "inputCubeData": conversion.data,
                "inputColorSpace": colorSpace,
            ])
        }
        guard s.enabled else { return render(output, image) }

        // 2. Contrast, brightness, saturation; 3. user LUT as a look on top.
        if s.contrast != 1 || s.brightness != 0 || s.saturation != 1 {
            output = output.applyingFilter("CIColorControls", parameters: [
                kCIInputContrastKey: s.contrast,
                kCIInputBrightnessKey: s.brightness,
                kCIInputSaturationKey: s.saturation,
            ])
        }

        if let lut = s.lut, s.lutIntensity > 0 {
            let graded = output.applyingFilter("CIColorCubeWithColorSpace", parameters: [
                "inputCubeDimension": lut.size,
                "inputCubeData": lut.data,
                "inputColorSpace": colorSpace,
            ])
            output = s.lutIntensity >= 1 ? graded : graded.applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: output,
                kCIInputTimeKey: 1 - s.lutIntensity,
            ])
        }

        return render(output, image)
    }

    private func render(_ output: CIImage, _ original: CGImage) -> CGImage {
        context.createCGImage(output, from: CGRect(x: 0, y: 0, width: original.width, height: original.height),
                              format: .BGRA8, colorSpace: colorSpace) ?? original
    }
}
