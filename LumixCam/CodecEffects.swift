import CoreGraphics
import CoreImage
import Foundation

// MARK: - Codec effects (since 1.7.8): frame-rate drop, missing keyframe, datamosh styles

// MARK: Datamosh options

/// Look of the datamosh (freeze transition "Datamosh" and burst ⌃⌥⌘5). Raw values are stored.
/// Since 1.7.11 the first three run on `CodecMosh` (block motion estimation, motion compensation
/// and residual on a wrong reference, like a real decoder); "Farbschlieren" stays a Core Image look.
enum DatamoshStyle: String, CaseIterable, Identifiable {
    /// Keyframe dropped: the live delta frames decode on the hung picture.
    case classic
    /// Keyframe dropped and every delta frame decoded several times ("duplicate delta frames",
    /// overdelta): the motion is applied again and again, pixels flow on and bloom.
    case smear
    /// Keyframe dropped plus packet loss (since 1.7.14 a continuous loss process: bursts, slices,
    /// frozen or misplaced blocks, colour errors, damaged keyframes, stalls).
    case blocks
    /// Brightness decodes correctly, the colour residue lands on the wrong reference: colours trail.
    case chroma
    var id: String { rawValue }

    var label: String {
        switch self {
        case .classic: "Klassisch (Keyframe fehlt)"
        case .smear: "Delta-Frames wiederholt (Smear)"
        case .blocks: "Paketverlust (Makroblöcke)"
        case .chroma: "Farbschlieren"
        }
    }

    var summary: String {
        switch self {
        case .classic: "Der Keyframe fehlt: die Bewegungsdaten des Livebilds schieben die Pixel des hängenden Bilds in Makroblöcken weiter, Änderungen malen darüber – bis ein Keyframe alles ersetzt."
        case .smear: "Wie Klassisch, aber jeder Delta-Frame wird mehrmals dekodiert: die Bewegung wird immer wieder angewendet, Pixel fließen weiter und blühen auf (Motion-Smear)."
        case .blocks: "Wie Klassisch, dazu gehen laufend Pakete verloren, oft mehrere am Stück: Makroblöcke frieren ein oder landen an falscher Stelle, Farben kippen, das Bild stockt. Die Fehler bleiben bis zum nächsten Keyframe – und auch der kann beschädigt ankommen."
        case .chroma: "Die Helligkeit stimmt schon, aber die Farben hängen am alten Bild und ziehen bunte Schlieren hinter der Bewegung her."
        }
    }

    /// Runs on the codec emulation (has Mosh-Dauer and Bitrate).
    var usesCodec: Bool { self != .chroma }
}

/// Options of the datamosh, one setting for the transition and the burst (read when one starts).
struct DatamoshOptions: Equatable {
    var style: DatamoshStyle = .classic
    /// Up to 1.7.10 "Verschmieren" 0 … 1; read only to derive `duplicates` when that is not stored.
    var smear = 0.5
    /// Seconds until the keyframe comes (all codec styles; up to 1.7.10 only "Bewegungs-Verschmieren").
    var smearDuration = 1.6
    /// "Delta-Frames wiederholt": extra decodes per delta frame, 1 … 20.
    var duplicates = 4
    /// Bitrate 0 (very low: coarse residual, errors stay) … 1 (high).
    var bitrate = 0.5
    /// "Paketverlust": how much is lost, 0 … 1.
    var corrupt = 0.4
    /// Since 1.7.14 ("Paketverlust"): clustering of the losses 0 … 1, whole slices instead of
    /// block runs, share of garbage vectors (the rest freeze) 0 … 1, colour errors 0 … 1, and
    /// damaged keyframes (the first two keyframes arrive incomplete, the third is clean).
    var lossBurst = 0.5
    var lossSlices = false
    var lossVectors = 0.5
    var lossColor = 0.3
    var lossKeyframes = true

    static let styleKey = "datamosh.style"
    static let smearKey = "datamosh.smearStrength"
    static let smearDurationKey = "datamosh.smearDuration"
    static let duplicatesKey = "datamosh.duplicates"
    static let bitrateKey = "datamosh.bitrate"
    static let corruptKey = "datamosh.corrupt"
    static let lossBurstKey = "datamosh.lossBurst"
    static let lossSlicesKey = "datamosh.lossSlices"
    static let lossVectorsKey = "datamosh.lossVectors"
    static let lossColorKey = "datamosh.lossColor"
    static let lossKeyframesKey = "datamosh.lossKeyframes"
    /// Damaged keyframes: keyframes until the clean one (the clean one included).
    static let damagedKeyframes = 2
    static let smearDurationRange = 0.5 ... 5.0
    static let smearDurationDefault = 1.6
    static let duplicatesRange = 1 ... 20

    static var current: DatamoshOptions {
        let d = UserDefaults.standard
        let smear = min(max(d.object(forKey: smearKey) as? Double ?? 0.5, 0), 1)
        func unit(_ key: String, _ def: Double) -> Double { min(max(d.object(forKey: key) as? Double ?? def, 0), 1) }
        return DatamoshOptions(
            style: d.string(forKey: styleKey).flatMap(DatamoshStyle.init(rawValue:)) ?? .classic,
            smear: smear,
            smearDuration: min(max(d.object(forKey: smearDurationKey) as? Double ?? smearDurationDefault,
                                   smearDurationRange.lowerBound), smearDurationRange.upperBound),
            duplicates: min(max(d.object(forKey: duplicatesKey) as? Int ?? (1 + Int((smear * 8).rounded())),
                                duplicatesRange.lowerBound), duplicatesRange.upperBound),
            bitrate: unit(bitrateKey, 0.5),
            corrupt: unit(corruptKey, 0.4),
            lossBurst: unit(lossBurstKey, 0.5),
            lossSlices: d.bool(forKey: lossSlicesKey),
            lossVectors: unit(lossVectorsKey, 0.5),
            lossColor: unit(lossColorKey, 0.3),
            lossKeyframes: d.object(forKey: lossKeyframesKey) as? Bool ?? true)
    }

    /// Damaged keyframes are on (only "Paketverlust").
    var damagesKeyframes: Bool { style == .blocks && lossKeyframes }

    /// Seconds from the end of the hang to the clean keyframe: the Mosh-Dauer, with damaged
    /// keyframes once per keyframe (two damaged ones every Mosh-Dauer, then the clean one).
    var moshLength: Double { smearDuration * Double(damagesKeyframes ? Self.damagedKeyframes + 1 : 1) }

    /// Share of the slices a damaged keyframe loses.
    var keyframeLoss: Double { 0.2 + 0.6 * corrupt }

    /// Residual quantiser step for a bitrate: 3 (high) … 33 (very low).
    static func quantizer(bitrate b: Double) -> Int { 3 + Int((30 * pow(1 - min(max(b, 0), 1), 1.5)).rounded()) }

    /// Parameters of the codec emulation for this style; `s`: strength of the burst/transition.
    func codecParams(strength s: Double) -> CodecMosh.Params {
        var p = CodecMosh.Params()
        p.quantizer = Self.quantizer(bitrate: bitrate)
        switch style {
        case .smear: p.speed = 1 + duplicates
        case .blocks:
            // Stronger burst: a little more loss on top.
            p.loss = min(corrupt + 0.15 * s * (1 - corrupt), 1)
            p.lossBurst = lossBurst
            p.lossSlices = lossSlices
            p.lossVectors = lossVectors
            p.lossColor = lossColor
        default: break
        }
        // A stronger burst: a little lower bitrate on top.
        p.quantizer += Int((6 * s).rounded())
        return p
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

/// One episode of a missing keyframe: only the keyframe is lost, everything else keeps running.
/// The decoder has no valid reference (a grey picture, or a stale one from seconds ago), so the
/// following P-frames apply the live motion (per macroblock) and residue to it – the picture lives
/// along on the wrong base: grey and smeared areas, ghost edges where something moves. No hang, no
/// extra disturbances, no patches of the right picture; with the next keyframe it is clean at once.
/// (`hang` stays available but the effects pass 0.)
final class KeyframeLossRun {
    let seed: UInt64
    /// 0 … 1; may change while it runs (the continuous effect follows its slider).
    var strength: Double
    /// Seconds the picture hangs before (burst; 0: none).
    let hang: Double
    /// Seconds from the start to the keyframe (clean from then on).
    let keyframe: Double
    private let stale: CIImage?
    private var held: CIImage?
    private var codec: CodecMosh?
    /// Per run: grey or stale reference, grey level.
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
        // A burst ends with its last frame (the next keyframe); continuous: `.infinity`.
        keyframe = max(duration, self.hang + 0.2)
    }

    /// Keyframe interval of the stream: 0.8 s (0 %) … 3.5 s (100 %).
    static func keyframeInterval(strength s: Double) -> Double { 0.8 + 2.7 * min(max(s, 0), 1) }

    /// Skipped keyframes of the burst ⌃⌥⌘9 (setting, 1 … 5).
    static let skippedRange = 1 ... 5

    /// A burst with `skipped` missing keyframes: wrong reference for that many intervals (±10 %),
    /// clean with the next keyframe.
    static func duration(strength s: Double, skipped: Int, random u: Double) -> Double {
        keyframeInterval(strength: s) * Double(min(max(skipped, skippedRange.lowerBound), skippedRange.upperBound)) * (0.9 + 0.2 * u)
    }

    var reference: String { greyReference ? "grau" : "alt" }

    func frame(_ b: CIImage, _ r: CGRect, elapsed t: Double) -> CIImage {
        if t >= keyframe { codec = nil; return b }
        if t < hang {
            if held == nil || held?.extent != r { held = CallCodec.snapshot(b, r) }
            return held ?? b
        }
        if codec == nil || codec?.rect != r {
            // Since 1.7.11 on the codec emulation: real block motion and residual on the wrong
            // reference (grey, slightly green like a decoder without reference, or an old picture).
            let ref: CIImage? = (!greyReference && stale?.extent == r) ? stale : nil
            codec = CodecMosh(rect: r, reference: ref, grey: 0.47 + 0.06 * variant, seed: seed)
        }
        var p = CodecMosh.Params()
        // Stronger: lower bitrate – the corrections stay coarser, errors drift more.
        p.quantizer = 4 + Int((14 * strength).rounded())
        return codec?.frame(b, params: p) ?? b
    }
}
