import CoreGraphics
import CoreImage
import Foundation

// MARK: - Codec effects (since 1.7.8): frame-rate drop, missing keyframe, datamosh styles

// MARK: Datamosh options

/// Look of the datamosh (freeze transition "Datamosh" and burst ⌃⌥⌘5). Raw values are stored.
enum DatamoshStyle: String, CaseIterable, Identifiable {
    /// Keyframe removed: the new picture's motion drags the pixels of the hung picture (up to 1.7.7 the only one).
    case classic
    /// P-frame duplication ("bloom"): the motion vectors are repeated, the pixels keep wandering
    /// in the direction they moved, even when the movement has stopped.
    case smear
    /// Motion vectors per macroblock: the old picture moves in hard-edged blocks, stair steps.
    case blocks
    /// Brightness decodes correctly, the colour residue lands on the wrong reference: colours trail.
    case chroma
    var id: String { rawValue }

    var label: String {
        switch self {
        case .classic: "Klassisch (Keyframe fehlt)"
        case .smear: "Bewegungs-Verschmieren"
        case .blocks: "Makroblöcke"
        case .chroma: "Farbschlieren"
        }
    }

    var summary: String {
        switch self {
        case .classic: "Die Bewegung des neuen Bilds zieht die Pixel des hängenden Bilds mit, bis ein Keyframe alles ersetzt."
        case .smear: "Die Pixel wandern mit der Bewegung immer weiter, auch wenn sie aufhört – wie wiederholte Bewegungsdaten (P-Frame-Bloom). Stärke und Dauer stellst du unten ein."
        case .blocks: "Die Bewegung greift in ganzen Makroblöcken: das alte Bild verschiebt sich in harten Blöcken und Treppen."
        case .chroma: "Die Helligkeit stimmt schon, aber die Farben hängen am alten Bild und ziehen bunte Schlieren hinter der Bewegung her."
        }
    }
}

/// Options of the datamosh, one setting for the transition and the burst (read when one starts).
struct DatamoshOptions: Equatable {
    var style: DatamoshStyle = .classic
    /// "Bewegungs-Verschmieren": how far the pixels travel and how long the motion lasts, 0 … 1.
    var smear = 0.5
    /// "Bewegungs-Verschmieren": seconds the pixels wander until the keyframe.
    var smearDuration = 1.6

    static let styleKey = "datamosh.style"
    static let smearKey = "datamosh.smearStrength"
    static let smearDurationKey = "datamosh.smearDuration"
    static let smearDurationRange = 0.5 ... 5.0
    static let smearDurationDefault = 1.6

    static var current: DatamoshOptions {
        let d = UserDefaults.standard
        return DatamoshOptions(
            style: d.string(forKey: styleKey).flatMap(DatamoshStyle.init(rawValue:)) ?? .classic,
            smear: min(max(d.object(forKey: smearKey) as? Double ?? 0.5, 0), 1),
            smearDuration: min(max(d.object(forKey: smearDurationKey) as? Double ?? smearDurationDefault,
                                   smearDurationRange.lowerBound), smearDurationRange.upperBound))
    }
}

// MARK: Motion helpers (datamosh, missing keyframe)

enum Mosh {
    /// Channels scaled by `k` around `bias` (x ← red, y ← blue or green); alpha 1.
    static func matrix(_ img: CIImage, _ k: Double, bias: Double, yFromBlue: Bool) -> CIImage {
        img.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: k, y: 0, z: 0, w: 0),
            "inputGVector": yFromBlue ? CIVector(x: 0, y: 0, z: k, w: 0) : CIVector(x: 0, y: k, z: 0, w: 0),
            "inputBVector": yFromBlue ? CIVector(x: 0, y: 0, z: 0, w: 0) : CIVector(x: 0, y: 0, z: k, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 0),
        ])
    }

    /// Signed difference `k · (b − prev)` around 0.5 (both summands opaque, alpha reset to 1).
    static func difference(_ b: CIImage, _ prev: CIImage, _ r: CGRect, _ k: Double, yFromBlue: Bool) -> CIImage {
        matrix(b, k, bias: 0.5, yFromBlue: yFromBlue)
            .applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: matrix(prev, -k, bias: 0, yFromBlue: yFromBlue)])
            .settingAlphaOne(in: r)
    }

    /// Motion map for `CIDisplacementDistortion` (0.5: still): x ← change in red, y ← change in
    /// blue, blurred into coherent patches; `block`: one vector per macroblock instead.
    static func motionMap(_ b: CIImage, _ prev: CIImage, _ r: CGRect, blur: CGFloat, block: CGFloat? = nil) -> CIImage {
        var map = difference(b, prev, r, 2.5, yFromBlue: true).clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: blur])
        if let block, block > 1 {
            map = map.applyingFilter("CIPixellate", parameters: [kCIInputCenterKey: CIVector(x: r.minX, y: r.minY), kCIInputScaleKey: block])
        }
        return map.cropped(to: r)
    }

    /// Residue of the new picture added to `base`: base + (b − prev) (linear light: base + 2·blend − 1).
    static func addResidue(_ base: CIImage, b: CIImage, prev: CIImage, _ r: CGRect, k: Double = 0.5) -> CIImage {
        difference(b, prev, r, k, yFromBlue: false)
            .applyingFilter("CILinearLightBlendMode", parameters: [kCIInputBackgroundImageKey: base])
    }

    static func clamp(_ img: CIImage, _ r: CGRect) -> CIImage {
        img.applyingFilter("CIColorClamp").settingAlphaOne(in: r).cropped(to: r)
    }
}

// MARK: Extremer FPS-Drop

/// The call sends only a few pictures a second, irregularly, and now and then nothing for a
/// while (a still picture). Holds the last delivered picture; costs nothing between deliveries.
struct FrameRateDrop {
    private(set) var hold: CGImage?
    private(set) var nextDelivery = 0.0
    /// Next longer pause (0: not scheduled yet).
    var nextPause = 0.0
    private(set) var pauseUntil = 0.0
    private var rng: SplitMix64

    init(seed: UInt64) { rng = SplitMix64(seed: seed ^ 0xF95D_2000_0000_0001) }

    /// Frame rate for a strength: 15 fps (0 %) … 3 fps (100 %), geometric.
    static func frameRate(strength s: Double) -> Double { 15 * pow(0.2, min(max(s, 0), 1)) }
    /// Mean time between two longer pauses: 20 s (selten) … 2 s (oft).
    static func pauseInterval(frequency f: Double) -> Double { 20 * pow(0.1, min(max(f, 0), 1)) }
    /// Mean length of a longer pause: 0.6 s (0 %) … 3 s (100 %).
    static func pauseLength(strength s: Double) -> Double { 0.6 + 2.4 * min(max(s, 0), 1) }

    /// The picture to send instead of a new one now (nil: deliver a new picture).
    func held(now: Double, width: Int, height: Int) -> CGImage? {
        guard let hold, hold.width == width, hold.height == height, now < nextDelivery else { return nil }
        return hold
    }

    /// In a longer pause right now (for tests and renders).
    func pausing(now: Double) -> Bool { now < pauseUntil }

    /// A new picture went out at `now`: hold it and draw when the next one comes (irregular gaps,
    /// sometimes a skipped picture; a longer pause when one is due). `maxGap`: cap (end of a burst).
    mutating func deliver(_ image: CGImage, now: Double, fps: Double, pauseEvery: Double?, pauseLength: Double, maxGap: Double = .infinity) {
        hold = image
        let fps = max(fps, 1)
        var gap = (0.65 + 0.7 * rng.unit()) / fps
        if fps < 25, rng.unit() < 0.15 { gap += 1 / fps } // a lost picture: the gap doubles
        if let every = pauseEvery {
            if nextPause == 0 { nextPause = now + every * (0.4 + 1.2 * rng.unit()) }
            if now >= nextPause {
                gap = max(pauseLength * (0.6 + 0.8 * rng.unit()), gap)
                pauseUntil = now + min(gap, maxGap)
                nextPause = now + gap + every * (0.4 + 1.2 * rng.unit())
            }
        }
        nextDelivery = now + min(gap, max(maxGap, 0))
    }
}

// MARK: Fehlender Keyframe

/// One episode of a missing keyframe: the decoder has no valid reference (a grey picture, or a
/// stale one from seconds ago), so the following P-frames paint their motion and residue on it –
/// grey and smeared areas, ghost edges where something moved, single macroblocks at wrong places.
/// Intra-coded blocks bring patches of the right picture that stay; with the next keyframe the
/// picture is clean at once. Burst: first a hang on the picture of the start.
final class KeyframeLossRun {
    let seed: UInt64
    let strength: Double
    /// Seconds the picture hangs before (burst; 0: none).
    let hang: Double
    /// Seconds from the start to the keyframe (clean from then on).
    let keyframe: Double
    private let stale: CIImage?
    private var held: CIImage?
    private var accumulator: CIImageAccumulator?
    private var previous: CIImage?
    private var frameIndex: UInt64 = 0
    /// Per run: grey or stale reference, tint, vector scale.
    private let greyReference: Bool
    private let variant: Double

    /// `stale`: an owned older picture as wrong reference (nil: grey).
    init(seed: UInt64, strength s: Double, duration: Double, hang: Double, stale: CIImage?) {
        self.seed = seed
        strength = min(max(s, 0), 1)
        var rng = SplitMix64(seed: seed ^ 0x6EF0_0000_0000_0007)
        variant = rng.unit()
        greyReference = stale == nil || rng.unit() < 0.55
        self.stale = stale
        self.hang = min(hang, duration * 0.4)
        keyframe = max(duration * (0.94 + 0.04 * rng.unit()), self.hang + 0.2)
    }

    /// Length of an episode: 0.8 s (0 %) … 3.5 s (100 %), ±25 %.
    static func duration(strength s: Double, random u: Double) -> Double {
        (0.8 + 2.7 * min(max(s, 0), 1)) * (0.75 + 0.5 * u)
    }

    var reference: String { greyReference ? "grau" : "alt" }

    func frame(_ b: CIImage, _ r: CGRect, elapsed t: Double) -> CIImage {
        if t >= keyframe { accumulator = nil; return b }
        if t < hang {
            if held == nil || held?.extent != r { held = CallCodec.snapshot(b, r) }
            previous = b
            return held ?? b
        }
        let w = r.width, s = strength
        let mb = max((16 * r.height / 360).rounded(), 4) // macroblocks of a 360p stream
        if accumulator == nil || accumulator?.extent != r {
            let acc = CIImageAccumulator(extent: r, format: .RGBAh)
            let base: CIImage
            if !greyReference, let stale, stale.extent == r {
                base = stale
            } else {
                // Decoders fill a missing reference with mid grey (slightly green in YUV).
                let g = 0.47 + 0.06 * variant
                base = CIImage(color: CIColor(red: g - 0.02, green: g + 0.01, blue: g - 0.02)).cropped(to: r)
            }
            acc?.setImage(base)
            accumulator = acc
            if previous == nil { previous = held ?? b }
        }
        guard let acc = accumulator, let prev = previous else { return b }
        frameIndex &+= 1
        var rng = SplitMix64(seed: seed ^ (frameIndex &* 0x9E37_79B9_7F4A_7C15))
        let q = min(max((t - hang) / max(keyframe - hang, 0.1), 0), 1)
        // Motion vectors per macroblock drag the wrong reference.
        let map = Mosh.motionMap(b, prev, r, blur: 6 * w / 1920, block: mb)
        var out = acc.image().clampedToExtent()
            .applyingFilter("CIDisplacementDistortion", parameters: ["inputDisplacementImage": map, kCIInputScaleKey: (120 + 380 * s) * w / 1920])
            .cropped(to: r)
        // Residue: where the picture changes, the change is painted on top (ghost edges).
        out = Mosh.addResidue(out, b: b, prev: prev, r)
        // Intra-coded blocks: patches of the right picture arrive and stay (more towards the end).
        let share = (0.0015 + 0.005 * (1 - 0.6 * s)) * (0.4 + 1.6 * q)
        out = FreezeTransitionRenderer.blockMix(b, out, r, keep: share, block: mb, rng: &rng)
        // Block errors: a few macroblocks copied from a wrong place.
        if rng.unit() < 0.35 + 0.4 * s {
            let moved = out.clampedToExtent()
                .transformed(by: CGAffineTransform(translationX: mb * CGFloat((rng.signed() * 4).rounded()),
                                                   y: mb * CGFloat((rng.signed() * 3).rounded())))
                .cropped(to: r)
            out = FreezeTransitionRenderer.blockMix(moved, out, r, keep: 0.004 + 0.02 * s, block: mb * (rng.unit() < 0.5 ? 1 : 2), rng: &rng)
        }
        acc.setImage(Mosh.clamp(out, r))
        previous = b
        return acc.image()
    }
}
