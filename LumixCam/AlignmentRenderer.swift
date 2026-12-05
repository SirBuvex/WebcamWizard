import CoreGraphics
import CoreImage
import Foundation

// MARK: - Alignment aid (preview only)

/// How the frozen picture is laid over the live picture to get back into position.
enum AlignmentMode: String, CaseIterable, Identifiable, Sendable {
    /// Freeze half transparent over live (onion skin).
    case overlay
    /// |live − freeze|: black where both match.
    case difference
    /// Edges of the freeze in cyan (`LiveTint.alignment`) over the (dimmed) live picture.
    case edges

    var id: String { rawValue }
    var label: String {
        switch self {
        case .overlay: "Halbtransparent"
        case .difference: "Differenz"
        case .edges: "Konturen"
        }
    }
    var help: String {
        switch self {
        case .overlay: "Das Freeze-Bild liegt halbtransparent über dem Live-Bild (Deckkraft per Regler)."
        case .difference: "Zeigt den Unterschied zwischen Live und Freeze: je schwärzer, desto besser deckungsgleich."
        case .edges: "Die Konturen des Freeze-Bilds liegen cyanfarben über dem abgedunkelten Live-Bild."
        }
    }
}

/// Which frame of a loop freeze serves as reference (a still has only one).
enum AlignmentReference: String, CaseIterable, Identifiable, Sendable {
    /// The frame going out right now: the transition back to live starts from exactly this one.
    case current
    /// Last frame of the loop: for a fresh loop the moment Freeze was pressed. Does not move.
    case last
    /// First frame of the loop. Does not move.
    case first

    var id: String { rawValue }
    var label: String {
        switch self {
        case .current: "Gesendetes Bild"
        case .last: "Letztes Bild"
        case .first: "Erstes Bild"
        }
    }
}

struct AlignmentSettings: Equatable, Sendable {
    var mode: AlignmentMode = .overlay
    /// Opacity of the freeze in the overlay mode (0 … 1).
    var opacity: Double = 0.5
    var reference: AlignmentReference = .current
}

/// Lays the freeze over the live picture (Core Image, GPU) and measures how well both match.
/// Both images are output previews of the same renderer (same format, crop, bars, mirroring),
/// so pixel positions correspond exactly. Only ever used for the app preview.
final class AlignmentRenderer: @unchecked Sendable { // CIContext is thread safe; `lock` serialises use
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private let lock = NSLock()

    /// Side length (pixels) of the low resolution copy the match is measured on: ignores noise
    /// and fine texture, reacts to position.
    static let matchSide = 96.0
    /// Structural difference (0 … 1) still counted as 100 % (sensor noise) …
    static let tolerance = 0.008
    /// … and the one that counts as 0 %.
    static let mismatchAt = 0.13

    /// `area`: part of the frame that holds the picture (fractions, origin top left) – bars are
    /// identical in both images and would only inflate the match.
    func compose(live: CGImage, reference: CGImage, settings: AlignmentSettings,
                 area: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) -> (image: CGImage, match: Double?)? {
        lock.withLock {
            let rect = CGRect(x: 0, y: 0, width: live.width, height: live.height)
            let base = CIImage(cgImage: live)
            var ref = CIImage(cgImage: reference)
            if reference.width != live.width || reference.height != live.height {
                ref = ref.transformed(by: CGAffineTransform(scaleX: rect.width / ref.extent.width,
                                                            y: rect.height / ref.extent.height))
            }
            let out: CIImage
            switch settings.mode {
            case .overlay:
                let a = CGFloat(min(max(settings.opacity, 0), 1))
                let faded = ref.applyingFilter("CIColorMatrix", parameters: [
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: a),
                ])
                out = faded.applyingFilter("CISourceOverCompositing", parameters: [kCIInputBackgroundImageKey: base])
            case .difference:
                // A touch of blur on both keeps sensor noise from lighting up a matching picture.
                let r = max(rect.width / 640, 0.75)
                func soft(_ i: CIImage) -> CIImage {
                    i.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: r]).cropped(to: rect)
                }
                out = soft(ref).applyingFilter("CIDifferenceBlendMode", parameters: [kCIInputBackgroundImageKey: soft(base)])
                    // Small differences stay visible.
                    .applyingFilter("CIColorMatrix", parameters: [
                        "inputRVector": CIVector(x: 1.6, y: 0, z: 0, w: 0),
                        "inputGVector": CIVector(x: 0, y: 1.6, z: 0, w: 0),
                        "inputBVector": CIVector(x: 0, y: 0, z: 1.6, w: 0),
                    ])
                    .applyingFilter("CIColorClamp")
            case .edges:
                let edges = ref.clampedToExtent()
                    .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: max(rect.width / 960, 0.6)])
                    .applyingFilter("CIEdges", parameters: [kCIInputIntensityKey: 8])
                    .cropped(to: rect)
                // Cyan, alpha = edge strength.
                let tinted = edges.applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputAVector": CIVector(x: 0.9, y: 1.8, z: 0.3, w: 0),
                    "inputBiasVector": CIVector(x: 0.1, y: 0.95, z: 1, w: 0),
                ]).applyingFilter("CIColorClamp")
                // Live grey and darker, so the cyan lines stand out on any picture.
                let grey = CIVector(x: 0.3 * 0.55, y: 0.59 * 0.55, z: 0.11 * 0.55, w: 0)
                let dimmed = base.applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": grey, "inputGVector": grey, "inputBVector": grey,
                ])
                out = tinted.applyingFilter("CISourceOverCompositing", parameters: [kCIInputBackgroundImageKey: dimmed])
            }
            guard let image = context.createCGImage(out.cropped(to: rect), from: rect, format: .BGRA8, colorSpace: colorSpace)
            else { return nil }
            return (image, match(base, ref, rect: rect, area: area))
        }
    }

    /// 1 = deckungsgleich, 0 = far off. Mean absolute difference of strongly reduced copies,
    /// minus the part a global brightness change explains.
    private func match(_ a: CIImage, _ b: CIImage, rect: CGRect, area: CGRect) -> Double? {
        // Fractions (top left) → pixels (Core Image: origin bottom left).
        let px = CGRect(x: area.minX * rect.width, y: (1 - area.maxY) * rect.height,
                        width: area.width * rect.width, height: area.height * rect.height)
            .intersection(rect).integral
        guard !px.isNull, px.width >= 8, px.height >= 8 else { return nil }
        let k = min(1, Self.matchSide / max(px.width, px.height))
        func small(_ i: CIImage) -> CIImage {
            i.cropped(to: px)
                .transformed(by: CGAffineTransform(translationX: -px.minX, y: -px.minY))
                .applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: k, kCIInputAspectRatioKey: 1])
        }
        let sa = small(a), sb = small(b)
        let extent = sa.extent.intersection(sb.extent).insetBy(dx: 1, dy: 1)
        guard !extent.isNull, extent.width > 2, extent.height > 2 else { return nil }
        func average(_ i: CIImage) -> [Double]? {
            var pixel = [Float](repeating: 0, count: 4)
            context.render(i.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: extent)]),
                           toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBAf, colorSpace: nil)
            let v = pixel.prefix(3).map(Double.init)
            return v.allSatisfy(\.isFinite) ? v : nil
        }
        guard let diff = average(sa.applyingFilter("CIDifferenceBlendMode", parameters: [kCIInputBackgroundImageKey: sb])),
              let ma = average(sa), let mb = average(sb) else { return nil }
        // mean|a − b| ≥ |mean a − mean b|: subtracting the brightness shift leaves the structural
        // part, so the camera's auto exposure moving a little does not count as misalignment.
        let structural = (0 ..< 3).map { max(diff[$0] - abs(ma[$0] - mb[$0]), 0) }.reduce(0, +) / 3
        return min(max(1 - (structural - Self.tolerance) / (Self.mismatchAt - Self.tolerance), 0), 1)
    }
}
