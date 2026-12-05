import CoreGraphics
import CoreImage
import Foundation

// MARK: - Transition presets (freeze ↔ live, gallery → camera)

/// Transitions of the output between live and a freeze (back to live and sending a saved freeze).
/// They work on the raw source frames, before LUT, format crop and passe-partout, so the bars stay
/// clean and every effect fills exactly the visible picture. All built from Core Image filters
/// (GPU), rendered by `FreezeTransitionRenderer`.
enum FreezeTransitionKind: String, CaseIterable, Identifiable {
    // Raw values are stored in the settings ("freezeTransitionKind"); keep them.
    case cut, crossfade, dip
    case swipe, zoomThrough, twirl, pixelate
    case glitch, flash, shatter, vhsRewind, badSignal
    case frameDrops, rowRebuild, blockRebuild, lowResolution, datamosh, frozenRegions, recovery
    var id: String { rawValue }

    var label: String {
        switch self {
        case .cut: "Sofort (harter Schnitt)"
        case .crossfade: "Überblenden"
        case .dip: "Über Schwarz"
        case .swipe: "Wischen"
        case .zoomThrough: "Zoom-Durchflug"
        case .twirl: "Wirbel"
        case .pixelate: "Pixel-Auflösung"
        case .glitch: "Glitch"
        case .flash: "Lichtblitz"
        case .shatter: "Kacheln"
        case .vhsRewind: "VHS-Rücklauf"
        case .badSignal: "Schlechter Empfang"
        case .frameDrops: "Framedrops"
        case .rowRebuild: "Neuaufbau zeilenweise"
        case .blockRebuild: "Neuaufbau in Blöcken"
        case .lowResolution: "Unscharf, dann schärfer"
        case .datamosh: "Datamosh"
        case .frozenRegions: "Teilbereiche eingefroren"
        case .recovery: "Netz erholt sich"
        }
    }

    enum Category: String, CaseIterable {
        case standard = "", dynamic = "Dynamisch", spectacular = "Spektakulär", connection = "Schlechte Verbindung"
    }

    var category: Category {
        switch self {
        case .cut, .crossfade, .dip: .standard
        case .swipe, .zoomThrough, .twirl, .pixelate: .dynamic
        case .glitch, .flash, .shatter, .vhsRewind, .badSignal: .spectacular
        case .frameDrops, .rowRebuild, .blockRebuild, .lowResolution, .datamosh, .frozenRegions, .recovery: .connection
        }
    }

    var summary: String {
        switch self {
        case .cut: "Wechselt ohne Übergang."
        case .crossfade: "Das neue Bild blendet weich über das alte."
        case .dip: "Abblenden nach Schwarz, dann das neue Bild aufblenden."
        case .swipe: "Das neue Bild schiebt das alte schnell zur Seite, mit Bewegungsunschärfe."
        case .zoomThrough: "Fahrt mit Zoom-Unschärfe ins alte Bild hinein, das neue landet aus der Nähe."
        case .twirl: "Das Bild verdreht sich zu einem Strudel und entwirbelt sich als neues Bild."
        case .pixelate: "Das Bild zerfällt stufig in immer größere Pixel und baut sich neu auf."
        case .glitch: "Digitale Störung: versetzte Zeilenblöcke, kurze Einsprengsel des anderen Bilds, leicht verschobene Farbkanäle, dann sauber das neue."
        case .flash: "Das alte Bild überstrahlt zu einem Weißblitz, aus dem das neue Bild auftaucht."
        case .shatter: "Das alte Bild zerfällt in Kacheln, die wegfliegen und das neue freilegen."
        case .vhsRewind: "Wie ein zurückspulendes Videoband: Bild rollt, Störstreifen, blasse Farben, „◀◀“."
        case .badSignal: "Wie eine wackelige Videocall-Verbindung: Das Bild stockt und springt, zerfällt dann in grobe Blöcke und wird sauber zum neuen Bild."
        case .frameDrops: "Das Bild hängt kurz, dann kommt das neue stockend: fehlende und doppelte Bilder, kurze Hänger, ruckelnde Bildrate, die sich zum Ende fängt."
        case .rowRebuild: "Das Bild hängt, dann baut sich das neue ruckweise von oben nach unten auf; darunter bleibt das alte stehen."
        case .blockRebuild: "Das Bild hängt, dann kommt das neue Bild Slice für Slice (Makroblock-Zeilen, grob von oben nach unten, einzelne verspätet) – unscharf und komprimiert, dann wird es scharf."
        case .lowResolution: "Das Bild hängt, dann kommt das neue grob und matschig und wird in wenigen Stufen scharf – wie bei knapper Bandbreite."
        case .datamosh: "Das Bild hängt, dann verschmiert die Bewegung des neuen Bilds die Pixel des alten, bis ein sauberes Bild alles ersetzt."
        case .frozenRegions: "Das Bild hängt, dann kommt das neue – nur einige Rechtecke bleiben noch alt und lösen sich nacheinander."
        case .recovery: "Wie ein Netz, das sich erholt: Das Bild hängt, ein Keyframe bringt das neue Bild klein und voller Kompressionsartefakte, dann wird es in sichtbaren Stufen bis zur vollen Schärfe besser. Zurück zu Live bricht das Netz vorher im Freeze ein (Vorlauf) – oder übernimmt einen laufenden „Verbindung bricht ein“ und schaltet ihn aus."
        }
    }
}

struct FreezeTransition: Equatable {
    var kind: FreezeTransitionKind
    var duration: Double
    /// "Netz erholt sich" back to live: seconds the connection first breaks down on the freeze
    /// (added before `duration`; 0: none). Set per switch, not stored here.
    var preroll = 0.0
    /// "Netz erholt sich" taking over a running "Verbindung bricht ein": the height (lines) it was
    /// at; the recovery starts from there (no preroll). Set per switch.
    var fromHeight: Double?
    static let durationRange = 0.1 ... 3.0

    /// Length of the breakdown before "Netz erholt sich" (Freeze → Live), stored.
    static let recoveryPrerollKey = "freezeRecoveryPreroll"
    static let recoveryPrerollRange = 0.0 ... 8.0
    static let recoveryPrerollDefault = 3.0
    static var recoveryPreroll: Double {
        min(max(UserDefaults.standard.object(forKey: recoveryPrerollKey) as? Double ?? recoveryPrerollDefault,
                recoveryPrerollRange.lowerBound), recoveryPrerollRange.upperBound)
    }

    /// Strength of the "Schlechte Verbindung" transitions (0 subtle and realistic … 1 exaggerated),
    /// one setting for the whole group, read when a transition starts.
    static let connectionStrengthKey = "freezeConnectionStrength"
    static var connectionStrength: Double {
        min(max(UserDefaults.standard.object(forKey: connectionStrengthKey) as? Double ?? 0.5, 0), 1)
    }
}

// MARK: - Renderer

/// Deterministic random numbers (the glitch and the tiles look the same for the same seed).
struct SplitMix64 {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    /// 0 ..< 1
    mutating func unit() -> Double { Double(next() >> 11) / Double(UInt64(1) << 53) }
    /// -1 ..< 1
    mutating func signed() -> Double { unit() * 2 - 1 }
}

/// Builds the Core Image graph of one transition frame. No state apart from a few cached
/// generator images; use it from one queue (the player queue) only.
final class FreezeTransitionRenderer {
    private var osdCache: (height: CGFloat, image: CIImage)?
    /// State of the running "Schlechte Verbindung" transition (hang picture, shown frame, feedback).
    fileprivate var connection: ConnectionRun?
    /// Datamosh options for the next run (nil: the stored ones, `DatamoshOptions.current`).
    var datamoshOptions: DatamoshOptions?

    /// One frame: `from` and `to` cover `rect` (origin 0,0) exactly; `progress` 0 … 1 (linear),
    /// `elapsed` seconds since the start (for effects with their own rhythm), `seed` per transition,
    /// `duration` of the whole transition, `strength` 0 … 1 (only the "Schlechte Verbindung" group).
    /// `preroll`, `fromHeight`: only "Netz erholt sich" (see `FreezeTransition`); `duration`
    /// includes the preroll.
    /// Call the frames of one transition in order: some effects keep state between frames.
    func render(_ kind: FreezeTransitionKind, from a: CIImage, to b: CIImage, rect: CGRect,
                progress: Double, elapsed: Double, seed: UInt64, duration: Double = 1, strength: Double = 0.5,
                preroll: Double = 0, fromHeight: Double? = nil) -> CIImage {
        let p = Self.clamp01(progress)
        if kind.category == .connection {
            return renderConnection(kind, from: a, to: b, rect: rect, progress: p, elapsed: elapsed, seed: seed,
                                    duration: max(duration, 0.1), strength: Self.clamp01(strength),
                                    preroll: max(preroll, 0), fromHeight: fromHeight).cropped(to: rect)
        }
        connection = nil
        let out: CIImage
        switch kind {
        case .cut: out = b
        case .crossfade: out = Self.dissolve(a, b, Self.smooth(p))
        case .dip:
            let black = CIImage(color: .black).cropped(to: rect)
            let e = Self.smooth(p)
            out = p < 0.5 ? Self.dissolve(a, black, min(e * 2, 1)) : Self.dissolve(black, b, min(max(e * 2 - 1, 0), 1))
        case .swipe: out = swipe(a, b, rect, p)
        case .zoomThrough: out = zoomThrough(a, b, rect, p)
        case .twirl: out = twirl(a, b, rect, p)
        case .pixelate: out = pixelate(a, b, rect, p)
        case .glitch: out = glitch(a, b, rect, p, elapsed: elapsed, seed: seed)
        case .flash: out = flash(a, b, rect, p)
        case .shatter: out = shatter(a, b, rect, p, seed: seed)
        case .vhsRewind: out = vhsRewind(a, b, rect, p, elapsed: elapsed, seed: seed)
        case .badSignal: out = badSignal(a, b, rect, p, elapsed: elapsed, seed: seed)
        case .frameDrops, .rowRebuild, .blockRebuild, .lowResolution, .datamosh, .frozenRegions, .recovery: out = b
        }
        return out.cropped(to: rect)
    }

    // MARK: Dynamic

    /// Push from the right; motion blur follows the speed.
    private func swipe(_ a: CIImage, _ b: CIImage, _ r: CGRect, _ p: Double) -> CIImage {
        let w = r.width
        let e = Self.easeInOutCubic(p)
        let speed = (Self.easeInOutCubic(min(p + 0.01, 1)) - Self.easeInOutCubic(max(p - 0.01, 0))) / 0.02 // 0 … 3
        let dx = w * e
        let shiftedA = a.transformed(by: CGAffineTransform(translationX: -dx, y: 0))
        let shiftedB = b.transformed(by: CGAffineTransform(translationX: w - dx, y: 0))
        var out = shiftedB.composited(over: shiftedA).cropped(to: r)
        let radius = min(speed / 3, 1) * 70 * w / 1920
        if radius > 0.5 {
            out = out.clampedToExtent().applyingFilter("CIMotionBlur", parameters: [kCIInputRadiusKey: radius, kCIInputAngleKey: 0])
                .cropped(to: r)
        }
        return out
    }

    /// Accelerating zoom into the old picture with zoom blur; the new one lands decelerating.
    private func zoomThrough(_ a: CIImage, _ b: CIImage, _ r: CGRect, _ p: Double) -> CIImage {
        let scale = r.width / 1920
        func zoomed(_ img: CIImage, _ s: Double, blur: Double) -> CIImage {
            var z = img.clampedToExtent().transformed(by: Self.scaleAbout(r, s))
            if blur > 0.5 {
                z = z.applyingFilter("CIZoomBlur", parameters: [kCIInputCenterKey: CIVector(x: r.midX, y: r.midY), kCIInputAmountKey: blur])
            }
            return z.cropped(to: r)
        }
        let qa = Self.clamp01(p / 0.58), qb = Self.clamp01((p - 0.42) / 0.58)
        let ea = qa * qa * qa, eb = pow(1 - qb, 3)
        let outA = p < 0.58 ? zoomed(a, 1 + 3.5 * ea, blur: 55 * ea * scale) : nil
        let inB = p > 0.42 ? zoomed(b, 1 + 1.8 * eb, blur: 45 * eb * scale) : nil
        switch (outA, inB) {
        case let (x?, y?): return Self.dissolve(x, y, Self.smoothstep(0.42, 0.58, p))
        case let (x?, nil): return x
        case let (nil, y?): return y
        default: return b
        }
    }

    /// Twirl in, swap at the peak, twirl out.
    private func twirl(_ a: CIImage, _ b: CIImage, _ r: CGRect, _ p: Double) -> CIImage {
        let tri = sin(.pi * p)
        let mix = Self.dissolve(a, b, Self.smoothstep(0.38, 0.62, p))
        let radius = hypot(r.width, r.height) / 2 * (0.2 + 0.8 * tri)
        let angle = pow(tri, 1.4) * 3.2 * .pi
        guard angle > 0.01 else { return mix }
        return mix.clampedToExtent()
            .transformed(by: Self.scaleAbout(r, 1 + 0.12 * tri))
            .applyingFilter("CITwirlDistortion", parameters: [
                kCIInputCenterKey: CIVector(x: r.midX, y: r.midY), kCIInputRadiusKey: radius, kCIInputAngleKey: angle,
            ])
            .cropped(to: r)
    }

    /// Stepped pixelation up to coarse blocks and back down.
    private func pixelate(_ a: CIImage, _ b: CIImage, _ r: CGRect, _ p: Double) -> CIImage {
        let tri = 1 - abs(2 * p - 1)
        let e = Self.smooth(tri)
        let steps = 7.0
        let k = (e * steps).rounded()
        let block = pow(max(r.width / 16, 2), k / steps)
        let mix = Self.dissolve(a, b, Self.smoothstep(0.44, 0.56, p))
        guard block > 1.5 else { return mix }
        return mix.clampedToExtent()
            .applyingFilter("CIPixellate", parameters: [kCIInputCenterKey: CIVector(x: r.midX, y: r.midY), kCIInputScaleKey: block])
            .cropped(to: r)
    }

    // MARK: Spectacular

    /// Digital glitch: the picture crossfades softly underneath; on top, 15 times a second
    /// (every second output frame, seeded) a few shifted line blocks, short slivers of the other
    /// picture, a slight RGB split, scanlines and grain. No full-frame jumps between old and new
    /// picture and no inverted blocks: it disturbs, but does not strobe. Ends on the clean new picture.
    private func glitch(_ a: CIImage, _ b: CIImage, _ r: CGRect, _ p: Double, elapsed: Double, seed: UInt64) -> CIImage {
        let step = UInt64(max(elapsed, 0) * 15)
        var rng = SplitMix64(seed: seed ^ (step &* 0xD6E8_FEB8_6659_FD93))
        let attack = Self.smoothstep(0, 0.12, p), release = 1 - Self.smoothstep(0.7, 1, p)
        let env = attack * release * (0.75 + 0.25 * rng.unit())
        let mixed = Self.dissolve(a, b, Self.smoothstep(0.35, 0.65, p))
        guard env > 0.02 else { return mixed }
        let other = p < 0.5 ? b : a

        let out = Self.glitchLayer(mixed, other: other, r, env: env, rng: &rng)
        return out.cropped(to: r)
    }

    /// Bad connection: first the picture stutters (hangs on an earlier frame, slips, tears),
    /// then it breaks into coarse macroblocks while it changes to the new picture, finally the
    /// blocks shrink and the clean new picture remains.
    private func badSignal(_ a: CIImage, _ b: CIImage, _ r: CGRect, _ p: Double, elapsed: Double, seed: UInt64) -> CIImage {
        let step = UInt64(max(elapsed, 0) * 12)
        var rng = SplitMix64(seed: seed ^ (step &* 0x9E37_79B9_7F4A_7C15))
        // Phase 1 (stutter, old picture): hangs on the picture of an earlier step, slips and tears.
        if p < 0.38 {
            let k = Self.smoothstep(0, 0.3, p)
            let current = a
            if rng.unit() < 0.35 * k, let held = stutterHeld { return held.image }
            var img = current
            let roll = rng.unit()
            if roll < 0.3 * k {
                img = Self.slip(img, r, dy: r.height * (0.03 + 0.12 * rng.unit()) * (rng.unit() < 0.5 ? 1 : -1))
            } else if roll < 0.55 * k, let held = stutterHeld {
                img = Self.tear(new: img, old: held.image, r, at: r.height * (0.25 + 0.5 * rng.unit()))
            }
            if p > 0.22 {
                img = Self.macroblocks(img, r, amount: Self.smoothstep(0.22, 0.38, p) * 0.35, block: r.width / 60, rng: &rng)
            }
            if stutterHeld?.step != step, rng.unit() < 0.5 { stutterHeld = (step, img) }
            return img.cropped(to: r)
        }
        stutterHeld = nil
        // Phase 2: coarse blocks; patches of the old picture hang on while the new one arrives.
        let q = Self.clamp01((p - 0.38) / 0.62)
        let decay = 1 - Self.smoothstep(0.55, 0.92, q)
        let block = max(r.width / 48 * (0.4 + 0.6 * decay), 1)
        let mix = Self.smoothstep(0.05, 0.6, q)
        var base = Self.dissolve(a, b, Self.smoothstep(0.1, 0.35, q))
        if mix < 1 {
            base = Self.blockMix(b, base, r, keep: mix, block: block * 2, rng: &rng)
        }
        guard decay > 0.01 else { return b }
        return Self.macroblocks(base, r, amount: 0.15 + 0.6 * decay, block: block, rng: &rng).cropped(to: r)
    }

    private var stutterHeld: (step: UInt64, image: CIImage)?

    /// Overexpose into white, the new picture emerges from the flash.
    private func flash(_ a: CIImage, _ b: CIImage, _ r: CGRect, _ p: Double) -> CIImage {
        let white = CIImage(color: .white).cropped(to: r)
        if p < 0.3 {
            let q = p / 0.3
            let hot = a.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: 3 * q * q])
            return Self.dissolve(hot, white, q * q * q)
        }
        if p < 0.38 { return white }
        let q = (p - 0.38) / 0.62
        let hot = b.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: 2.2 * pow(1 - q, 2)])
        return Self.dissolve(white, hot, 1 - pow(1 - q, 2.5))
    }

    /// The old picture breaks into tiles that fly towards the viewer and away, revealing the new one.
    private func shatter(_ a: CIImage, _ b: CIImage, _ r: CGRect, _ p: Double, seed: UInt64) -> CIImage {
        let w = r.width, h = r.height
        let cols = 8, rows = max(2, Int((8 * h / w).rounded()))
        let tw = w / CGFloat(cols), th = h / CGFloat(rows)
        var rng = SplitMix64(seed: seed)
        // New picture settles from a slight zoom and darkening.
        var out = b.clampedToExtent().transformed(by: Self.scaleAbout(r, 1 + 0.06 * (1 - p))).cropped(to: r)
            .applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -1.2 * pow(1 - p, 2)])
        let travel = 0.6
        for j in 0 ..< rows {
            for i in 0 ..< cols {
                let tile = CGRect(x: CGFloat(i) * tw, y: CGFloat(j) * th, width: tw, height: th)
                // Tiles near the centre go first.
                let dist = hypot((tile.midX - r.midX) / w, (tile.midY - r.midY) / h) / 0.71
                let delay = (1 - travel) * (0.55 * dist + 0.45 * rng.unit())
                let jx = rng.signed(), jy = rng.signed(), spin = rng.signed(), far = rng.unit()
                let t = Self.clamp01((p - delay) / travel)
                if t >= 1 { continue }
                var piece = a.cropped(to: tile)
                if t > 0 {
                    let e = t * t
                    var dir = CGVector(dx: tile.midX - r.midX + jx * tw, dy: tile.midY - r.midY + jy * th)
                    let len = max(hypot(dir.dx, dir.dy), 1)
                    dir = CGVector(dx: dir.dx / len, dy: dir.dy / len)
                    let move = e * w * (0.5 + 0.7 * far)
                    let transform = CGAffineTransform(translationX: -tile.midX, y: -tile.midY)
                        .concatenating(CGAffineTransform(rotationAngle: e * spin * 2.4))
                        .concatenating(CGAffineTransform(scaleX: 1 + 0.9 * e, y: 1 + 0.9 * e))
                        .concatenating(CGAffineTransform(translationX: tile.midX + dir.dx * move,
                                                         y: tile.midY + dir.dy * move - e * h * 0.35))
                    piece = piece.transformed(by: transform)
                    let alpha = 1 - Self.smoothstep(0.55, 1, t)
                    if alpha < 0.999 {
                        piece = piece.applyingFilter("CIColorMatrix", parameters: [
                            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha), // works on unpremultiplied colour
                        ])
                    }
                }
                out = piece.composited(over: out)
            }
        }
        return out
    }

    /// Video tape rewinding: the picture rolls once, pale smeared colours, tracking noise bars,
    /// blinking "◀◀" in the corner; the new picture appears during the roll.
    private func vhsRewind(_ a: CIImage, _ b: CIImage, _ r: CGRect, _ p: Double, elapsed: Double, seed: UInt64) -> CIImage {
        let w = r.width, h = r.height
        let env = pow(sin(.pi * p), 0.6)
        let base = Self.dissolve(a, b, Self.smoothstep(0.45, 0.55, p))
        // Vertical roll with a black blanking bar at the seam.
        let roll = h * Self.easeInOutCubic(p)
        var img = base.transformed(by: CGAffineTransform(translationX: 0, y: -roll))
            .composited(over: base.transformed(by: CGAffineTransform(translationX: 0, y: h - roll)))
        let barHeight = h * 0.05 * env
        let bar = CIImage(color: .black).cropped(to: CGRect(x: 0, y: h - roll - barHeight / 2, width: w, height: barHeight))
        img = bar.composited(over: img).cropped(to: r)
        // Pale, slightly bright, smeared sideways, chroma bleed.
        img = img.applyingFilter("CIColorControls", parameters: [
            kCIInputSaturationKey: 1 - 0.6 * env, kCIInputContrastKey: 1 + 0.12 * env, kCIInputBrightnessKey: 0.04 * env,
        ])
        let smear = 14 * env * w / 1920
        if smear > 0.5 {
            img = img.clampedToExtent().applyingFilter("CIMotionBlur", parameters: [kCIInputRadiusKey: smear, kCIInputAngleKey: 0]).cropped(to: r)
        }
        img = Self.rgbSplit(img, r, dx: w * 0.007 * env, dy: 0)
        // Tracking bars running up fast: shifted picture plus white snow.
        var rng = SplitMix64(seed: seed ^ UInt64(max(elapsed, 0) * 30))
        for k in 0 ..< 2 {
            let bh = h * (k == 0 ? 0.09 : 0.05)
            let y = (elapsed * (k == 0 ? 1.6 : 2.3) + Double(k) * 0.47).truncatingRemainder(dividingBy: 1) * (h + bh) - bh
            let band = CGRect(x: 0, y: y, width: w, height: bh)
            let shifted = img.clampedToExtent().transformed(by: CGAffineTransform(translationX: w * 0.05 * env * (0.5 + rng.unit()), y: 0))
                .cropped(to: band)
            img = shifted.composited(over: img)
            let snow = Self.snow(r, density: 0.3, brightness: 0.9 * env, offset: CGPoint(x: rng.unit() * 4000, y: rng.unit() * 4000), grain: max(1, h / 360))
                .cropped(to: band)
            img = snow.applyingFilter("CILightenBlendMode", parameters: [kCIInputBackgroundImageKey: img]).cropped(to: r)
        }
        // Light snow everywhere, scanlines.
        let fullSnow = Self.snow(r, density: 0.025, brightness: 0.55 * env, offset: CGPoint(x: rng.unit() * 4000, y: rng.unit() * 4000), grain: max(1, h / 540))
        img = fullSnow.applyingFilter("CILightenBlendMode", parameters: [kCIInputBackgroundImageKey: img])
        img = Self.scanlines(r, alpha: 0.22 * env).composited(over: img)
        // On-screen "◀◀", blinking.
        if env > 0.25, Int(elapsed * 3) % 2 == 0 {
            let osd = osdImage(height: h * 0.075)
            img = osd.transformed(by: CGAffineTransform(translationX: w * 0.05, y: h * 0.9 - osd.extent.height)).composited(over: img)
        }
        return img.cropped(to: r)
    }

    private func osdImage(height: CGFloat) -> CIImage {
        if let c = osdCache, c.height == height { return c.image }
        let text = CIFilter(name: "CITextImageGenerator", parameters: [
            "inputText": "◀◀ REW", "inputFontName": "Menlo-Bold", "inputFontSize": height, "inputScaleFactor": 1.0,
        ])?.outputImage ?? CIImage.empty()
        // White with a soft dark shadow, whatever colour the generator uses.
        let zero = CIVector(x: 0, y: 0, z: 0, w: 0)
        let white = text.applyingFilter("CIColorMatrix", parameters: [ // unpremultiplied: rgb 1, alpha kept
            "inputRVector": zero, "inputGVector": zero, "inputBVector": zero,
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1), "inputBiasVector": CIVector(x: 1, y: 1, z: 1, w: 0),
        ])
        let shadow = text.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.6),
        ]).transformed(by: CGAffineTransform(translationX: height * 0.06, y: -height * 0.06))
        let image = white.composited(over: shadow)
        let moved = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        osdCache = (height, moved)
        return moved
    }

    // MARK: Building blocks

    /// Glitch disturbances on top of `base`: slight jitter, shifted line blocks (a few showing
    /// `other`), a few channel-tinted blocks, RGB split, scanlines, grain. `env` 0 … 1.
    static func glitchLayer(_ base: CIImage, other: CIImage, _ r: CGRect, env: Double, rng: inout SplitMix64) -> CIImage {
        let w = r.width, h = r.height
        var out = base.clampedToExtent().transformed(by: CGAffineTransform(translationX: rng.signed() * w * 0.006 * env, y: 0)).cropped(to: r)
        let bands = 1 + Int(Double(5) * env * rng.unit())
        for _ in 0 ..< bands {
            let bh = h * (0.006 + 0.08 * rng.unit() * rng.unit())
            let y = rng.unit() * (h - bh)
            let dx = rng.signed() * w * 0.08 * env
            let source = rng.unit() < 0.25 ? other : base
            var band = source.clampedToExtent().transformed(by: CGAffineTransform(translationX: dx, y: 0))
                .cropped(to: CGRect(x: 0, y: y, width: w, height: bh))
            if rng.unit() < 0.2 * env {
                band = channels(band, r: rng.unit() < 0.5 ? 1 : 0, g: 1, b: rng.unit() < 0.5 ? 1 : 0)
            }
            out = band.composited(over: out)
        }
        let off = w * (0.002 + 0.01 * env * (0.5 + 0.5 * rng.unit()))
        out = rgbSplit(out, r, dx: off, dy: h * 0.003 * env * rng.signed())
        out = scanlines(r, alpha: 0.16 * env).composited(over: out)
        out = noise(r, alpha: 0.1 * env, offset: CGPoint(x: rng.unit() * 4000, y: rng.unit() * 4000), grain: max(1, h / 540))
            .composited(over: out)
        return out.cropped(to: r)
    }

    /// Picture slipped vertically (wraps around, like a lost frame sync).
    static func slip(_ img: CIImage, _ r: CGRect, dy: CGFloat) -> CIImage {
        let d = dy.truncatingRemainder(dividingBy: r.height)
        let shifted = img.transformed(by: CGAffineTransform(translationX: 0, y: d))
        let wrapped = img.transformed(by: CGAffineTransform(translationX: 0, y: d > 0 ? d - r.height : d + r.height))
        return shifted.composited(over: wrapped).cropped(to: r)
    }

    /// Torn frame: above `at` (CI y, from the bottom) the old picture, below the new one.
    static func tear(new: CIImage, old: CIImage, _ r: CGRect, at y: CGFloat) -> CIImage {
        old.cropped(to: CGRect(x: r.minX, y: y, width: r.width, height: r.maxY - y)).composited(over: new).cropped(to: r)
    }

    /// Random block mask on a grid of `block` pixels: white where a block is "on" (share `share`).
    static func blockMask(_ r: CGRect, block: CGFloat, share: Double, rng: inout SplitMix64) -> CIImage {
        let offset = CGPoint(x: (rng.unit() * 2000).rounded(), y: (rng.unit() * 2000).rounded())
        let k = 1 / max(share, 0.0001)
        let cut = -(1 - share) * k
        let v = CIVector(x: k, y: 0, z: 0, w: 0)
        return randomField.transformed(by: CGAffineTransform(translationX: offset.x, y: offset.y))
            .samplingNearest()
            .transformed(by: CGAffineTransform(scaleX: max(block, 1), y: max(block, 1)))
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": v, "inputGVector": v, "inputBVector": v, "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: cut, y: cut, z: cut, w: 1),
            ])
            .applyingFilter("CIColorThreshold", parameters: ["inputThreshold": 0.0001])
            .cropped(to: r)
    }

    /// Shows `fresh` in a random share `keep` of the blocks and `stale` elsewhere (hanging patches).
    static func blockMix(_ fresh: CIImage, _ stale: CIImage, _ r: CGRect, keep: Double, block: CGFloat, rng: inout SplitMix64) -> CIImage {
        if keep >= 1 { return fresh }
        let mask = blockMask(r, block: block, share: clamp01(keep), rng: &rng)
        return fresh.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: stale, kCIInputMaskImageKey: mask])
            .cropped(to: r)
    }

    /// Compression breakdown: a share `amount` of the picture turns into flat macroblocks
    /// (two block sizes), some with a green/magenta colour error, some slightly displaced.
    static func macroblocks(_ img: CIImage, _ r: CGRect, amount: Double, block: CGFloat, rng: inout SplitMix64) -> CIImage {
        guard amount > 0.01 else { return img }
        let b = max(block.rounded(), 2)
        let center = CIVector(x: r.minX, y: r.minY)
        let coarse = img.clampedToExtent().applyingFilter("CIPixellate", parameters: [kCIInputCenterKey: center, kCIInputScaleKey: b * 2])
            .cropped(to: r)
        let fine = img.clampedToExtent().applyingFilter("CIPixellate", parameters: [kCIInputCenterKey: center, kCIInputScaleKey: b])
            .cropped(to: r)
        var out = blockMix(fine, img, r, keep: min(1, amount * 0.9), block: b * 2, rng: &rng)
        out = blockMix(coarse, out, r, keep: min(1, amount * 0.55), block: b * 4, rng: &rng)
        // Colour errors in a few blocks.
        let tint = coarse.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0.6, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 1.0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0.6, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": rng.unit() < 0.5 ? CIVector(x: 0, y: 0.08, z: 0, w: 0) : CIVector(x: 0.1, y: -0.03, z: 0.1, w: 0),
        ])
        out = blockMix(tint, out, r, keep: min(1, amount * 0.06), block: b * 2, rng: &rng)
        // Displaced blocks (motion vectors gone wrong).
        let moved = img.clampedToExtent().transformed(by: CGAffineTransform(translationX: b * CGFloat(rng.signed() * 3).rounded(),
                                                                            y: b * CGFloat(rng.signed() * 2).rounded()))
            .applyingFilter("CIPixellate", parameters: [kCIInputCenterKey: center, kCIInputScaleKey: b]).cropped(to: r)
        out = blockMix(moved, out, r, keep: min(1, amount * 0.15), block: b * 3, rng: &rng)
        return out.cropped(to: r)
    }

    static func clamp01(_ x: Double) -> Double { min(max(x, 0), 1) }
    static func smooth(_ x: Double) -> Double { let t = clamp01(x); return t * t * (3 - 2 * t) }
    static func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double { smooth((x - e0) / (e1 - e0)) }
    static func easeInOutCubic(_ x: Double) -> Double {
        let t = clamp01(x)
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    static func dissolve(_ a: CIImage, _ b: CIImage, _ t: Double) -> CIImage {
        if t <= 0 { return a }
        if t >= 1 { return b }
        return a.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: b, kCIInputTimeKey: t])
    }

    static func scaleAbout(_ r: CGRect, _ s: Double) -> CGAffineTransform {
        CGAffineTransform(translationX: -r.midX, y: -r.midY)
            .concatenating(CGAffineTransform(scaleX: s, y: s))
            .concatenating(CGAffineTransform(translationX: r.midX, y: r.midY))
    }

    /// Keeps the chosen channels (1 or 0 each), alpha unchanged.
    static func channels(_ img: CIImage, r: Double, g: Double, b: Double) -> CIImage {
        img.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: r, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
        ])
    }

    /// Red moved by (dx, dy), blue by the opposite, green stays. Each channel as an opaque image,
    /// joined with "maximum" (no alpha tricks: every pixel keeps alpha 1).
    static func rgbSplit(_ img: CIImage, _ r: CGRect, dx: CGFloat, dy: CGFloat) -> CIImage {
        guard abs(dx) > 0.3 || abs(dy) > 0.3 else { return img }
        let c = img.clampedToExtent()
        let red = channels(c, r: 1, g: 0, b: 0).transformed(by: CGAffineTransform(translationX: dx, y: dy))
        let green = channels(c, r: 0, g: 1, b: 0)
        let blue = channels(c, r: 0, g: 0, b: 1).transformed(by: CGAffineTransform(translationX: -dx, y: -dy))
        return red.applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: green])
            .applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: blue])
            .cropped(to: r)
    }

    /// Dark horizontal lines every few pixels.
    static func scanlines(_ r: CGRect, alpha: Double) -> CIImage {
        guard alpha > 0.005 else { return CIImage.empty() }
        let width = max(1, r.height / 540)
        let stripes = CIFilter(name: "CIStripesGenerator", parameters: [
            "inputCenter": CIVector(x: 0, y: 0), "inputColor0": CIColor(red: 0, green: 0, blue: 0, alpha: alpha),
            "inputColor1": CIColor(red: 0, green: 0, blue: 0, alpha: 0), "inputWidth": width, "inputSharpness": 1,
        ])?.outputImage ?? CIImage.empty()
        return stripes.transformed(by: CGAffineTransform(rotationAngle: .pi / 2)).cropped(to: r)
    }

    /// Uniform random values in r, g, b with alpha 1 (the generator's alpha is random too, and
    /// colour filters work on unpremultiplied values).
    private static let randomField: CIImage = {
        let random = CIFilter(name: "CIRandomGenerator")?.outputImage ?? CIImage.empty()
        return random.settingAlphaOne(in: CGRect(x: -1e5, y: -1e5, width: 2e5, height: 2e5))
    }()

    /// Grey noise to lay over (premultiplied, coverage `alpha`).
    static func noise(_ r: CGRect, alpha: Double, offset: CGPoint, grain: CGFloat) -> CIImage {
        guard alpha > 0.005 else { return CIImage.empty() }
        let random = randomField
        let grey = CIVector(x: 1, y: 0, z: 0, w: 0) // unpremultiplied: grey value, coverage via alpha
        return random.transformed(by: CGAffineTransform(translationX: offset.x, y: offset.y))
            .samplingNearest()
            .transformed(by: CGAffineTransform(scaleX: grain, y: grain))
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": grey, "inputGVector": grey, "inputBVector": grey,
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: alpha),
            ])
            .cropped(to: r)
    }

    /// Sparse white specks on opaque black, to join with "lighten".
    /// `density`: share of lit specks, `brightness`: their brightness.
    static func snow(_ r: CGRect, density: Double, brightness: Double, offset: CGPoint, grain: CGFloat) -> CIImage {
        guard density > 0.001, brightness > 0.01 else { return CIImage(color: .black).cropped(to: r) }
        let random = randomField
        let k = brightness / density, cut = -(1 - density) * k
        let v = CIVector(x: k, y: 0, z: 0, w: 0)
        return random.transformed(by: CGAffineTransform(translationX: offset.x, y: offset.y))
            .samplingNearest()
            .transformed(by: CGAffineTransform(scaleX: grain, y: grain))
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": v, "inputGVector": v, "inputBVector": v, "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: cut, y: cut, z: cut, w: 1),
            ])
            .applyingFilter("CIColorClamp")
            .cropped(to: r)
    }
}

// MARK: - Realistic video call (codec, timeline)

/// The look of a real video call at low bandwidth: the picture is scaled down to the rung the
/// call sends at, really JPEG-encoded at a low quality (8×8 blocks, ringing, banding and – Apple's
/// encoder subsamples the chroma at low qualities – colour bleeding come from the codec itself),
/// slightly deblocked like H.264 (smeared rather than blocky) and scaled up bilinearly.
/// Only the small picture is encoded (at most ~1 MP), never the full frame.
enum CallCodec {
    static let context = CIContext(options: [.cacheIntermediates: false])
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    /// Height (lines) that stands for "full resolution" (never scaled).
    static let full = 100_000.0
    /// Rungs a call steps through (picture height in lines); also the ladder of "Schlechte Auflösung".
    static let ladder: [Double] = [1080, 720, 540, 432, 360, 288, 240, 180, 144, 108]

    /// JPEG quality a call reaches at a rung (lower rungs come with a coarser quantiser too).
    static func quality(height h: Double) -> Double {
        let table: [(Double, Double)] = [(108, 0.08), (144, 0.1), (180, 0.13), (270, 0.2), (360, 0.28), (540, 0.45), (720, 0.6), (1080, 0.8)]
        if h <= table[0].0 { return table[0].1 }
        for i in 1 ..< table.count where h <= table[i].0 {
            let (h0, q0) = table[i - 1], (h1, q1) = table[i]
            return q0 + (q1 - q0) * (log(h) - log(h0)) / (log(h1) - log(h0))
        }
        return table[table.count - 1].1
    }

    /// `img` covers `r` (origin 0, 0). `height`: lines the call sends (≥ r.height: full size),
    /// `quality` 0 … 1 (≥ 0.95: no compression).
    static func degrade(_ img: CIImage, _ r: CGRect, height: Double, quality q: Double) -> CIImage {
        let f = min(height / r.height, 1)
        if f >= 0.98, q >= 0.95 { return img }
        let w = f >= 0.98 ? r.width : max((r.width * f).rounded(), 16)
        let h = f >= 0.98 ? r.height : max((r.height * f).rounded(), 16)
        let sr = CGRect(x: 0, y: 0, width: w, height: h)
        var small = img
        if f < 0.98 {
            small = img.applyingFilter("CILanczosScaleTransform", parameters: [
                kCIInputScaleKey: h / r.height, kCIInputAspectRatioKey: (w / r.width) / (h / r.height),
            ])
            small = small.transformed(by: CGAffineTransform(translationX: -small.extent.minX, y: -small.extent.minY))
                .clampedToExtent().cropped(to: sr)
        }
        if q < 0.95 {
            if w * h <= 1_100_000,
               let data = context.jpegRepresentation(of: small, colorSpace: space, options: [
                   CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): max(q, 0.01),
               ]),
               let decoded = CIImage(data: data) {
                small = decoded.transformed(by: CGAffineTransform(translationX: -decoded.extent.minX, y: -decoded.extent.minY))
            } else {
                // Too big to encode every frame: soften like a coarser quantiser.
                small = small.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: (1 - q) * 3 * h / 1080])
                    .cropped(to: sr)
            }
            // H.264 deblocking: block edges smear instead of standing out.
            small = small.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 0.45]).cropped(to: sr)
        }
        if f >= 0.98 { return small.cropped(to: r) }
        return small.clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: r.width / w, y: r.height / h))
            .cropped(to: r)
    }

    /// Owned copy of a picture (a frame to hang on must not point into a capture pool).
    static func snapshot(_ img: CIImage, _ r: CGRect) -> CIImage {
        guard let cg = context.createCGImage(img, from: r, format: .BGRA8, colorSpace: space) else { return img }
        return CIImage(cgImage: cg)
    }
}

/// Timeline of a struggling call, drawn from a seed: every run looks different (number and length
/// of the drops, length of the long hang, which rungs and when, slice layout, tempo ±25 %), always
/// within the ranges of docs/verbindung-design.md. Times in seconds from the start.
struct CallScript {
    struct Step {
        var at: Double
        var height: Double
        var quality: Double
    }

    /// A run of macroblocks in raster order (share of the picture, 0 … 1) arriving at `arrive`.
    struct Slice {
        var arrive: Double
        var from: Double
        var to: Double
    }

    /// The keyframe after a hang arrives slice by slice; the rest still shows the hung picture.
    struct Rebuild {
        var start: Double
        var end: Double
        /// Rung of the new picture (macroblocks are 16 lines of it).
        var stageHeight: Double
        var slices: [Slice]
        /// Error concealment: the hung picture drifts a little in the first frames (1080p pixels).
        var drift: CGVector
        var driftUntil: Double
    }

    var duration: Double = 0
    var hangs: [ClosedRange<Double>] = []
    var steps: [Step] = []
    var rebuilds: [Rebuild] = []
    /// Short quality dips (motion, keyframe pumping).
    var pumps: [ClosedRange<Double>] = []
    var seed: UInt64

    static let frame = 1.0 / 30

    func hang(at t: Double) -> Int? { hangs.firstIndex { $0.contains(t) } }
    func step(at t: Double) -> Step { steps.last { $0.at <= t } ?? Step(at: 0, height: CallCodec.full, quality: 1) }
    func rebuild(at t: Double) -> Rebuild? { rebuilds.first { t >= $0.start && t < $0.end } }
    var endHeight: Double { steps.last?.height ?? CallCodec.full }

    /// Quality at `t`: the step's value, flickering per frame by ±0.04, dipping in a pump.
    func quality(at t: Double) -> Double {
        let s = step(at: t)
        guard s.quality < 0.95 else { return s.quality }
        var rng = SplitMix64(seed: seed ^ (UInt64(max(t, 0) * 30) &* 0x9E37_79B9_7F4A_7C15))
        var q = s.quality + 0.04 * rng.signed()
        if pumps.contains(where: { $0.contains(t) }) { q -= 0.1 }
        return min(max(q, 0.05), 0.94)
    }

    /// All times multiplied by `k`.
    func scaled(by k: Double) -> CallScript {
        var c = self
        c.duration *= k
        c.hangs = hangs.map { ($0.lowerBound * k) ... ($0.upperBound * k) }
        c.pumps = pumps.map { ($0.lowerBound * k) ... ($0.upperBound * k) }
        c.steps = steps.map { Step(at: $0.at * k, height: $0.height, quality: $0.quality) }
        c.rebuilds = rebuilds.map { rb in
            var r = rb
            r.start *= k; r.end *= k; r.driftUntil *= k
            r.slices = rb.slices.map { Slice(arrive: $0.arrive * k, from: $0.from, to: $0.to) }
            return r
        }
        return c
    }

    /// `other` appended at `t` (its steps, hangs, … shifted).
    mutating func append(_ other: CallScript, at t: Double) {
        hangs += other.hangs.map { ($0.lowerBound + t) ... ($0.upperBound + t) }
        pumps += other.pumps.map { ($0.lowerBound + t) ... ($0.upperBound + t) }
        steps += other.steps.map { Step(at: $0.at + t, height: $0.height, quality: $0.quality) }
        rebuilds += other.rebuilds.map { rb in
            var r = rb
            r.start += t; r.end += t; r.driftUntil += t
            r.slices = rb.slices.map { Slice(arrive: $0.arrive + t, from: $0.from, to: $0.to) }
            return r
        }
        duration = max(duration, t + other.duration)
    }

    /// Tempo of one run: 0.75 … 1.3.
    static func tempo(_ rng: inout SplitMix64) -> Double { 0.75 + 0.55 * rng.unit() }

    /// Rungs strictly between two heights: a random choice of `count` of them (WebRTC steps by 3/4
    /// and 2/3, sometimes two rungs at once), ordered from `a` towards `b`.
    static func rungs(from a: Double, to b: Double, count: ClosedRange<Int>, rng: inout SplitMix64) -> [Double] {
        let lo = min(a, b), hi = max(a, b)
        var between = CallCodec.ladder.filter { $0 > lo * 1.05 && $0 < hi * 0.95 }
        let n = min(count.lowerBound + Int(rng.unit() * Double(count.count)), between.count)
        var picked: [Double] = []
        for _ in 0 ..< n {
            let i = min(Int(rng.unit() * Double(between.count)), between.count - 1)
            picked.append(between.remove(at: i))
        }
        return a > b ? picked.sorted(by: >) : picked.sorted()
    }

    /// The keyframe after a hang, arriving in 5 … 16 slices, 1–3 per frame, roughly top to bottom;
    /// 1–3 slices are lost and come 2–6 frames late. `frame`: seconds per frame.
    static func rebuild(start: Double, stageHeight: Double, strength s: Double, frame: Double, rng: inout SplitMix64) -> Rebuild {
        let n = 5 + Int(rng.unit() * (5 + 6 * s))
        let weights = (0 ..< n).map { _ in 0.35 + rng.unit() }
        let total = weights.reduce(0, +)
        var slices: [Slice] = []
        var acc = 0.0, frameIndex = 1, inFrame = 0, perFrame = 1 + Int(rng.unit() * 3)
        for wgt in weights {
            slices.append(Slice(arrive: start + Double(frameIndex) * frame, from: acc / total, to: (acc + wgt) / total))
            acc += wgt
            inFrame += 1
            if inFrame >= perFrame { frameIndex += 1; inFrame = 0; perFrame = 1 + Int(rng.unit() * 3) }
        }
        let lost = 1 + Int(rng.unit() * (1 + 2 * s))
        for _ in 0 ..< lost {
            let i = min(Int(rng.unit() * Double(n)), n - 1)
            slices[i].arrive += Double(2 + Int(rng.unit() * 5)) * frame
        }
        let end = (slices.map(\.arrive).max() ?? start) + frame * 0.5
        let drift = rng.unit() < 0.5 ? CGVector(dx: rng.signed() * (1 + 3 * rng.unit()), dy: rng.signed() * 2) : .zero
        return Rebuild(start: start, end: end, stageHeight: stageHeight, slices: slices, drift: drift, driftUntil: start + 3 * frame)
    }

    /// "Verbindung bricht ein": short drops (3–6, 2–5 frames each, irregular), a little stutter,
    /// the long hang (20–45 frames), then the keyframe a rung or two lower (often slice by slice)
    /// and further rungs down to `target`, with single drops in between. `episode`: then it stays
    /// down for a while (quality pumping) and recovers to full (one burst of the effect).
    static func breakdown(seed: UInt64, strength s: Double, to target: Double, episode: Bool) -> CallScript {
        var rng = SplitMix64(seed: seed ^ 0xB4EA_4D0E_0000_0001)
        var c = CallScript(seed: seed)
        let k = tempo(&rng), fr = frame
        c.steps.append(Step(at: 0, height: CallCodec.full, quality: 1))
        var t = (0.1 + 0.3 * rng.unit()) * k
        // 1. Short drops; the quantiser gets coarser meanwhile (skin smoother, slight ringing).
        let drops = 3 + Int(rng.unit() * (1.5 + 2.5 * s))
        let qpRise = t + (0.5 + 0.5 * rng.unit()) * k
        for _ in 0 ..< drops {
            let len = Double(2 + Int(rng.unit() * 4)) * fr
            c.hangs.append(t ... t + len)
            t += len + Double(4 + Int(rng.unit() * 12)) * fr * k
        }
        c.steps.append(Step(at: min(qpRise, t), height: CallCodec.full, quality: 0.75 - 0.1 * rng.unit()))
        // 2. Stutter: 15 or 10 fps for a moment.
        if rng.unit() < 0.75 {
            let period = rng.unit() < 0.6 ? 2 : 3
            let end = t + (0.3 + 0.4 * rng.unit()) * k
            while t < end {
                c.hangs.append((t + fr * 0.5) ... (t + fr * (Double(period) - 0.5)))
                t += Double(period) * fr
            }
        }
        // 3. The long hang: waiting for the keyframe.
        t += Double(2 + Int(rng.unit() * 4)) * fr
        let long = Double(20 + Int(rng.unit() * 12 + 13 * s)) * fr
        c.hangs.append(t ... t + long)
        t += long
        // 4. Keyframe a rung or two lower, then down to the target.
        var down = rungs(from: 1080, to: target, count: 1 ... 3, rng: &rng)
        down.append(target)
        let first = down.removeFirst()
        c.steps.append(Step(at: t, height: first, quality: CallCodec.quality(height: first) - 0.06))
        c.steps.append(Step(at: t + (0.3 + 0.3 * rng.unit()) * k, height: first, quality: CallCodec.quality(height: first)))
        if rng.unit() < 0.55 + 0.35 * s {
            c.rebuilds.append(rebuild(start: t, stageHeight: first, strength: s, frame: fr, rng: &rng))
        }
        for h in down {
            let gap = (0.9 + 1.1 * rng.unit()) * k
            let u = t + (0.4 + 0.5 * rng.unit()) * gap
            if rng.unit() < 0.4 + 0.4 * s {
                c.hangs.append(u ... u + Double(2 + Int(rng.unit() * 3)) * fr)
            }
            t += gap
            c.steps.append(Step(at: t, height: h, quality: CallCodec.quality(height: h) - 0.05))
            c.steps.append(Step(at: t + (0.3 + 0.3 * rng.unit()) * k, height: h, quality: CallCodec.quality(height: h)))
        }
        guard episode else {
            c.duration = t + (0.4 + 0.3 * rng.unit()) * k
            return c
        }
        // 5. Down for a while: quality pumping, now and then a drop.
        let plateau = (1.5 + 2.5 * rng.unit() + 1.5 * s) * k
        var u = t + 0.4 + 0.4 * rng.unit()
        while u < t + plateau - 0.3 {
            if rng.unit() < 0.3 {
                c.hangs.append(u ... u + Double(2 + Int(rng.unit() * 3)) * fr)
            } else {
                c.pumps.append(u ... u + Double(5 + Int(rng.unit() * 6)) * fr)
            }
            u += (0.8 + 1.6 * rng.unit()) * k
        }
        t += plateau
        // 6. Recovery (sometimes after one more hang and a keyframe).
        let hang = rng.unit() < 0.4 ? Double(8 + Int(rng.unit() * 12)) * fr : 0
        c.append(recovery(seed: seed ^ 0x4EC0_7E41_0000_0002, strength: s, from: target, hang: hang, rebuild: hang > 0 ? 0.7 : 0), at: t)
        return c
    }

    /// Network recovering from `h0` lines: (optionally a hang and a keyframe, slice by slice with
    /// probability `rebuild`) the quality creeps up at this rung, then rungs up in visible jumps
    /// (0.6 … 1.0 s apart, each a little soft at first), finally full and clean.
    static func recovery(seed: UInt64, strength s: Double, from h0: Double, hang: Double, rebuild chance: Double) -> CallScript {
        var rng = SplitMix64(seed: seed ^ 0x4EC0_7E41_0000_0001)
        var c = CallScript(seed: seed)
        let k = tempo(&rng), fr = frame
        var t = 0.0
        if hang > 0 {
            c.hangs.append(0 ... hang)
            t = hang
        }
        c.steps.append(Step(at: 0, height: h0, quality: CallCodec.quality(height: h0) - 0.07))
        if rng.unit() < chance {
            c.rebuilds.append(rebuild(start: t, stageHeight: h0, strength: s, frame: fr, rng: &rng))
        }
        c.steps.append(Step(at: t + (0.3 + 0.4 * rng.unit()) * k, height: h0, quality: CallCodec.quality(height: h0) + 0.06))
        t += (0.6 + 0.5 * rng.unit()) * k
        for h in rungs(from: h0, to: 1080, count: 1 ... 3, rng: &rng) {
            c.steps.append(Step(at: t, height: h, quality: CallCodec.quality(height: h) - 0.07))
            c.steps.append(Step(at: t + (0.25 + 0.2 * rng.unit()) * k, height: h, quality: CallCodec.quality(height: h) + 0.05))
            let gap = (0.6 + 0.4 * rng.unit()) * k
            if rng.unit() < 0.25 {
                let u = t + gap * (0.5 + 0.3 * rng.unit())
                c.hangs.append(u ... u + 2 * fr)
            }
            t += gap
        }
        c.steps.append(Step(at: t, height: CallCodec.full, quality: 0.8))
        let clean = t + (0.25 + 0.2 * rng.unit()) * k
        c.steps.append(Step(at: clean, height: CallCodec.full, quality: 1))
        c.duration = clean + fr
        return c
    }

    /// "Neuaufbau in Blöcken" within `d` seconds: hang on the old picture, the keyframe slice by
    /// slice (about 45 % of the time, a low rung, heavily compressed), then one or two rungs up to
    /// the clean picture at ~90 %.
    static func blocks(seed: UInt64, strength s: Double, duration d: Double) -> CallScript {
        var rng = SplitMix64(seed: seed ^ 0xB10C_5EED_0000_0001)
        var c = CallScript(seed: seed)
        let k = tempo(&rng)
        let hang = d * (0.1 + 0.08 * s) * k
        c.hangs.append(0 ... hang)
        let stage = CallCodec.ladder.min { abs($0 - 360 * pow(0.5, s)) < abs($1 - 360 * pow(0.5, s)) } ?? 270
        let span = d * (0.35 + 0.15 * rng.unit())
        // Frame time so the slices fill the span (about 10 frames incl. the late ones).
        var rb = rebuild(start: hang, stageHeight: stage, strength: s, frame: span / 11, rng: &rng)
        rb.end = min(rb.end, d * 0.8)
        c.rebuilds.append(rb)
        c.steps.append(Step(at: 0, height: stage, quality: CallCodec.quality(height: stage) - 0.06))
        let rest = d * 0.9 - rb.end
        let ups = rungs(from: stage, to: 1080, count: 1 ... 2, rng: &rng)
        var t = rb.end
        c.steps.append(Step(at: t, height: stage, quality: CallCodec.quality(height: stage) + 0.06))
        for (i, h) in ups.enumerated() {
            t = rb.end + rest * Double(i + 1) / Double(ups.count + 1) * (0.85 + 0.3 * rng.unit())
            c.steps.append(Step(at: t, height: h, quality: CallCodec.quality(height: h)))
        }
        c.steps.append(Step(at: d * 0.9, height: CallCodec.full, quality: 1))
        c.duration = d
        return c
    }
}

/// Plays a `CallScript` on a running picture (keeps the hung picture between frames).
final class CallStream {
    let script: CallScript
    private var held: CIImage?
    private var heldHang = -1
    /// Height and quality of the last frame (for a recovery that follows).
    private(set) var lastHeight = CallCodec.full

    /// `initialHeld`: picture for a hang starting at 0 (the old picture of a transition).
    init(script: CallScript, initialHeld: CIImage? = nil) {
        self.script = script
        if let initialHeld, script.hang(at: 0) == 0 {
            held = initialHeld
            heldHang = 0
        }
    }

    var duration: Double { script.duration }

    /// `height`: instead of the script's rung (gliding height); the quality follows it, the
    /// script's flicker and pumps stay.
    func frame(_ live: CIImage, _ r: CGRect, t: Double, height override: Double? = nil) -> CIImage {
        let step = script.step(at: t)
        let h = override ?? step.height
        let q = override.map { min(max(CallCodec.quality(height: $0) + script.quality(at: t) - step.quality, 0.05), 0.94) }
            ?? script.quality(at: t)
        lastHeight = h
        if let k = script.hang(at: t) {
            if heldHang != k || held == nil || held?.extent != r {
                held = CallCodec.snapshot(CallCodec.degrade(live, r, height: h, quality: q), r)
                heldHang = k
            }
            if let held { return held }
        }
        let out = CallCodec.degrade(live, r, height: h, quality: q)
        guard let rb = script.rebuild(at: t), let held, held.extent == r else { return out }
        return Self.compose(new: out, old: held, rb, r, t: t)
    }

    /// The slices that arrived show the new picture, the rest the hung one (hard edges on the
    /// macroblock grid: a slice ends in the middle of a row).
    static func compose(new: CIImage, old: CIImage, _ rb: CallScript.Rebuild, _ r: CGRect, t: Double) -> CIImage {
        let mb = max((r.height * 16 / min(rb.stageHeight, r.height)).rounded(), 4)
        let cols = Int(ceil(r.width / mb)), rows = Int(ceil(r.height / mb))
        let total = cols * rows
        var mask = CIImage(color: .black).cropped(to: r)
        func add(_ rect: CGRect) {
            let c = rect.intersection(r)
            if !c.isEmpty { mask = CIImage(color: .white).cropped(to: c).composited(over: mask) }
        }
        func rowRect(_ row: Int, _ c0: Int, _ c1: Int, rowsDown: Int = 1) -> CGRect {
            CGRect(x: r.minX + CGFloat(c0) * mb, y: r.maxY - CGFloat(row + rowsDown) * mb,
                   width: CGFloat(c1 - c0) * mb, height: CGFloat(rowsDown) * mb)
        }
        for sl in rb.slices where sl.arrive <= t {
            let a = Int((sl.from * Double(total)).rounded()), b = Int((sl.to * Double(total)).rounded())
            guard b > a else { continue }
            let ra = a / cols, ca = a % cols, rb2 = b / cols, cb = b % cols
            if ra == rb2 {
                add(rowRect(ra, ca, cb))
            } else {
                add(rowRect(ra, ca, cols))
                if rb2 - ra - 1 > 0 { add(rowRect(ra + 1, 0, cols, rowsDown: rb2 - ra - 1)) }
                if cb > 0 { add(rowRect(rb2, 0, cb)) }
            }
        }
        var stale = old
        if t < rb.driftUntil, rb.drift != .zero {
            let u = r.height / 1080
            stale = old.clampedToExtent().transformed(by: CGAffineTransform(translationX: (rb.drift.dx * u).rounded(), y: (rb.drift.dy * u).rounded()))
                .cropped(to: r)
        }
        return new.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: stale, kCIInputMaskImageKey: mask])
            .cropped(to: r)
    }
}

// MARK: - Bad connection ("Schlechte Verbindung")

/// One running transition of the "Schlechte Verbindung" group (kept between its frames).
/// Modelled on real video-call artefacts: a lost packet freezes the picture until the next
/// keyframe (every transition starts with that hang); then the picture comes back the way a
/// struggling decoder delivers it – stuttering, in rows or slices, at low resolution, smeared by
/// motion vectors on the wrong reference (datamosh) or with patches that are not refreshed yet.
fileprivate final class ConnectionRun {
    let seed: UInt64
    let kind: FreezeTransitionKind
    let strength: Double
    /// The old picture at the start: the hang every transition of the group begins with.
    let held: CIImage
    /// Per run: tempo and structure differ every time (0.75 … 1.3, and a second free number).
    let tempo: Double
    let variant: Double
    // Framedrops: times (s) at which a new picture "arrives", the picture shown now.
    var deliveries: [Double] = []
    var shown: CIImage?
    var shownSlot = -1
    // Datamosh: feedback buffer, the previous live picture, the options at the start and (smear)
    // the persistent motion field.
    var accumulator: CIImageAccumulator?
    var previousLive: CIImage?
    var datamosh = DatamoshOptions()
    var flow: CIImageAccumulator?
    // Realistic call (blocks, recovery).
    var stream: CallStream?
    /// "Netz erholt sich" with preroll: the breakdown on the freeze and its last frame.
    var preStream: CallStream?
    var lastPre: CIImage?

    init(seed: UInt64, kind: FreezeTransitionKind, strength: Double, held: CIImage) {
        self.seed = seed
        self.kind = kind
        self.strength = strength
        self.held = held
        var rng = SplitMix64(seed: seed ^ 0x7E3D_0000_0000_00AA)
        tempo = CallScript.tempo(&rng)
        variant = rng.unit()
    }
}

extension FreezeTransitionRenderer {
    /// `p` 0 … 1, `s` strength 0 … 1. Every transition: hang on the old picture, its own way back,
    /// the clean new picture well before the end.
    fileprivate func renderConnection(_ kind: FreezeTransitionKind, from a: CIImage, to b: CIImage, rect r: CGRect,
                                      progress p: Double, elapsed: Double, seed: UInt64, duration: Double, strength s: Double,
                                      preroll: Double = 0, fromHeight: Double? = nil) -> CIImage {
        let run: ConnectionRun
        if let c = connection, c.seed == seed, c.kind == kind, c.strength == s {
            run = c
        } else {
            run = ConnectionRun(seed: seed, kind: kind, strength: s, held: a)
            if kind == .datamosh { run.datamosh = datamoshOptions ?? .current }
            connection = run
        }
        if p >= 1 { connection = nil; return b }
        if kind == .recovery {
            return recovery(run, a, b, r, elapsed: elapsed, duration: duration, s: s, preroll: preroll, fromHeight: fromHeight)
        }
        if kind == .blockRebuild {
            if run.stream == nil {
                run.stream = CallStream(script: .blocks(seed: seed, strength: s, duration: duration), initialHeld: run.held)
            }
            return run.stream?.frame(b, r, t: elapsed) ?? b
        }
        let hang = min((0.08 + 0.14 * s) * run.tempo, 0.3)
        if p < hang {
            run.previousLive = b
            return run.held
        }
        let q = (p - hang) / (1 - hang) // 0 … 1 after the hang
        switch kind {
        case .frameDrops: return frameDrops(run, b, elapsed: elapsed, duration: duration, hang: hang, s: s)
        case .rowRebuild: return rowRebuild(run, b, r, q, s: s)
        case .lowResolution: return lowResolution(run, b, r, q, s: s)
        case .datamosh: return datamosh(run, b, r, q, s: s, elapsed: elapsed, duration: duration, hang: hang)
        case .frozenRegions: return frozenRegions(run, b, r, q, s: s)
        default: return b
        }
    }

    /// "Netz erholt sich": (preroll) the connection breaks down on the running freeze – drops,
    /// stutter, the long hang, rungs down to the blurry rung – then it hangs on the last of
    /// those pictures, a keyframe brings the new picture small and compressed, and it climbs in
    /// rungs to full. `fromHeight`: a running "Verbindung bricht ein" hands over at that rung.
    private func recovery(_ run: ConnectionRun, _ a: CIImage, _ b: CIImage, _ r: CGRect, elapsed: Double, duration: Double,
                          s: Double, preroll: Double, fromHeight: Double?) -> CIImage {
        let ladder = CallCodec.ladder
        let natural0 = 300 * pow(0.5, s)
        let blurry = ladder.min { abs($0 - natural0) < abs($1 - natural0) } ?? 240
        let h0 = fromHeight.flatMap { $0 < 1080 ? max($0, ladder.last ?? 108) : nil } ?? blurry
        let pre = min(preroll, duration * 0.9)
        if pre > 0, elapsed < pre {
            if run.preStream == nil {
                let natural = CallScript.breakdown(seed: run.seed ^ 0x9E7E_0000_0000_0001, strength: s, to: blurry, episode: false)
                run.preStream = CallStream(script: natural.scaled(by: pre / max(natural.duration, 0.1)))
            }
            let out = run.preStream?.frame(a, r, t: elapsed) ?? a
            run.lastPre = out
            return out
        }
        if run.stream == nil {
            let rest = max(duration - pre, 0.1)
            let natural = CallScript.recovery(seed: run.seed, strength: s, from: h0, hang: (0.3 + 0.4 * s) * run.tempo, rebuild: 0.5)
            // The hang shows the picture as it was sent last: the end of the preroll, or the freeze
            // at the rung of the handed-over effect (the plain freeze when neither).
            let held: CIImage
            if let last = run.lastPre {
                held = CallCodec.snapshot(last, r)
            } else if fromHeight != nil {
                held = CallCodec.snapshot(CallCodec.degrade(a, r, height: h0, quality: CallCodec.quality(height: h0)), r)
            } else {
                held = run.held
            }
            run.stream = CallStream(script: natural.scaled(by: rest * 0.92 / max(natural.duration, 0.1)), initialHeld: held)
        }
        return run.stream?.frame(b, r, t: elapsed - pre) ?? b
    }

    /// Live comes back stuttering: pictures arrive at an irregular, low rate (15 … 5 fps), now and
    /// then a short hang; between arrivals the last picture stays (doubled frames, skipped motion).
    /// The rate recovers to the full 30 fps towards the end.
    private func frameDrops(_ run: ConnectionRun, _ b: CIImage, elapsed: Double, duration d: Double, hang: Double, s: Double) -> CIImage {
        let settle = d * min(0.66 + 0.12 * s + 0.12 * run.variant, 0.9)
        if elapsed >= settle { return b }
        if run.deliveries.isEmpty {
            var rng = SplitMix64(seed: run.seed ^ 0xF4A3_D20F_0B1E_55AA)
            let start = hang * d
            let low = (15 - 10 * s) * (0.8 + 0.4 * run.variant)
            var t = start
            while t < settle {
                run.deliveries.append(t)
                let k = Self.smoothstep(start, settle, t)
                let fps = low + (30 - low) * k * k
                var gap = (0.6 + 0.8 * rng.unit()) / fps
                if k < 0.75, rng.unit() < 0.06 + 0.2 * s { gap += 0.06 + (0.08 + 0.3 * s) * rng.unit() }
                t += gap
            }
        }
        let slot = run.deliveries.lastIndex { $0 <= elapsed } ?? 0
        if slot != run.shownSlot || run.shown == nil {
            run.shown = b
            run.shownSlot = slot
        }
        return run.shown ?? b
    }

    /// The new picture builds up from the top in strips (4 … 16), the edge jumps in steps, slightly
    /// tilted, the newest strip a little displaced; below it the old picture stays. Weak: the
    /// edge glides down smoothly.
    private func rowRebuild(_ run: ConnectionRun, _ b: CIImage, _ r: CGRect, _ q: Double, s: Double) -> CIImage {
        let done = min((0.86 - 0.08 * s) * (0.9 + 0.1 * run.tempo), 0.95)
        if q >= done { return b }
        let n = max(Int((3 + 12 * s + 3 * run.variant).rounded()), 3)
        var rng = SplitMix64(seed: run.seed ^ 0x5EB0_11ED_ABCD_0001)
        var arrivals: [Double] = []
        var total = 0.0
        for _ in 0 ..< n {
            var w = 0.5 + rng.unit()
            if rng.unit() < 0.3 * s { w += 1.2 + 2.5 * s * rng.unit() } // the transfer stalls
            total += w
            arrivals.append(total)
        }
        arrivals = arrivals.map { done * $0 / total }
        let arrived = arrivals.filter { $0 <= q }.count
        var k = Double(arrived)
        if arrived < n {
            let from = arrived == 0 ? 0 : arrivals[arrived - 1]
            k += Self.clamp01((q - from) / max(arrivals[arrived] - from, 0.0001)) * (1 - Self.smoothstep(0, 0.35, s))
        }
        if k <= 0.001 { return run.held }
        let w = r.width, h = r.height
        let edge = r.maxY - h * k / Double(n)
        var srng = SplitMix64(seed: run.seed ^ (UInt64(arrived + 1) &* 0x9E37_79B9_7F4A_7C15))
        let slope = srng.signed() * 0.02 * s * h / w
        let dx = (srng.signed() * w * 0.025 * s).rounded()
        var live = b
        if arrived >= 1, arrived < n, abs(dx) >= 1 {
            let top = r.maxY - h * Double(arrived - 1) / Double(n)
            live = b.clampedToExtent().transformed(by: CGAffineTransform(translationX: dx, y: 0))
                .cropped(to: CGRect(x: r.minX, y: edge, width: w, height: max(top - edge, 0)))
                .composited(over: b)
        }
        // Hard edge along the (tilted) line: white above, black below.
        let len = hypot(slope, 1)
        let nx = -slope / len, ny = 1 / len
        let mask = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: r.midX - nx * 0.5, y: edge - ny * 0.5),
            "inputPoint1": CIVector(x: r.midX + nx * 0.5, y: edge + ny * 0.5),
            "inputColor0": CIColor.black, "inputColor1": CIColor.white,
        ])?.outputImage?.cropped(to: r) ?? CIImage.empty()
        return live.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: run.held, kCIInputMaskImageKey: mask])
    }

    /// Bandwidth too low: the new picture comes coarse and mushy (1/6 … 1/16 of the resolution,
    /// fewer tones, pale) and sharpens in 2–3 steps; strong: a short oversharpening at the end.
    private func lowResolution(_ run: ConnectionRun, _ b: CIImage, _ r: CGRect, _ q: Double, s: Double) -> CIImage {
        let done = 0.8, sharpenEnd = 0.92
        if q >= sharpenEnd { return b }
        if q >= done {
            guard s > 0.2 else { return b }
            let fade = 1 - (q - done) / (sharpenEnd - done)
            return b.clampedToExtent().applyingFilter("CIUnsharpMask", parameters: [
                kCIInputRadiusKey: 2.5 * r.width / 1920, kCIInputIntensityKey: (0.6 + 1.6 * s) * fade,
            ]).cropped(to: r)
        }
        let steps = 2 + Int(run.variant * (1.5 + s))
        var rng = SplitMix64(seed: run.seed ^ 0x10E5_0000_0000_0005)
        var level = 0
        for i in 1 ..< steps where q >= done * (Double(i) + 0.3 * rng.signed()) / Double(steps) { level = i }
        let f0 = 1 / ((6 + 10 * s) * (0.8 + 0.3 * run.tempo))
        let f = pow(f0, 1 - Double(level) / Double(steps))
        let rough = 1 - Double(level) / Double(steps) // 1 … coarse
        var small = b.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: f, kCIInputAspectRatioKey: 1])
        small = small.applyingFilter("CIColorControls", parameters: [
            kCIInputSaturationKey: 1 - 0.45 * s * rough, kCIInputContrastKey: 1 - 0.08 * rough, kCIInputBrightnessKey: 0,
        ])
        if level == 0 {
            small = small.applyingFilter("CIColorPosterize", parameters: ["inputLevels": 28 - 18 * s])
        }
        let e = small.extent
        return small.clampedToExtent()
            .transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY)
                .concatenating(CGAffineTransform(scaleX: r.width / e.width, y: r.height / e.height)))
            .cropped(to: r)
    }

    /// Datamosh: the new stream's motion is applied to the old picture as reference – its pixels
    /// get dragged and smeared by the movement, the new picture leaks in as residue; then a hard
    /// jump to the clean picture (the keyframe). Feedback buffer: a `CIImageAccumulator`.
    /// Styles (`DatamoshOptions`): classic, smear (the motion field persists, pixels keep
    /// wandering; own strength and duration), macroblocks (one vector per block), chroma (the
    /// brightness is right, the colours trail on the old reference).
    private func datamosh(_ run: ConnectionRun, _ b: CIImage, _ r: CGRect, _ q: Double, s: Double,
                          elapsed: Double, duration: Double, hang: Double) -> CIImage {
        let o = run.datamosh
        let keyframeReached: Bool
        if o.style == .smear {
            keyframeReached = elapsed >= min(hang * duration + o.smearDuration, duration * 0.95)
        } else {
            keyframeReached = q >= 0.55 + 0.25 * s + 0.1 * run.variant
        }
        let prev = run.previousLive ?? b
        run.previousLive = b
        if keyframeReached {
            run.accumulator = nil
            run.flow = nil
            return b
        }
        if run.accumulator == nil {
            run.accumulator = CIImageAccumulator(extent: r, format: .RGBAh)
            run.accumulator?.setImage(run.held)
        }
        guard let acc = run.accumulator else { return b }
        let w = r.width
        switch o.style {
        case .classic, .chroma:
            // Motion map: x ← change in red, y ← change in blue, blurred into coherent patches.
            let map = Mosh.motionMap(b, prev, r, blur: 10 * w / 1920)
            let displaced = acc.image().clampedToExtent()
                .applyingFilter("CIDisplacementDistortion", parameters: ["inputDisplacementImage": map, kCIInputScaleKey: (300 + 900 * s) * w / 1920])
                .cropped(to: r)
            var moshed = Mosh.addResidue(displaced, b: b, prev: prev, r)
            // A little of the new picture leaks in on every frame (intra refresh).
            moshed = Self.dissolve(moshed, b, 0.008 + 0.02 * (1 - s)).settingAlphaOne(in: r).cropped(to: r)
            if o.style == .classic {
                acc.setImage(moshed)
                return acc.image()
            }
            // Chroma: the accumulator keeps the moshed colours, the brightness comes from the new
            // picture; the trailing colours shown a little more saturated.
            acc.setImage(Mosh.clamp(moshed, r))
            let colours = acc.image().applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.15 + 0.35 * s])
            return b.applyingFilter("CILuminosityBlendMode", parameters: [kCIInputBackgroundImageKey: colours]).cropped(to: r)
        case .blocks:
            let mb = max((16 * r.height / 270).rounded(), 4)
            let map = Mosh.motionMap(b, prev, r, blur: 4 * w / 1920, block: mb)
            let displaced = acc.image().clampedToExtent()
                .applyingFilter("CIDisplacementDistortion", parameters: ["inputDisplacementImage": map, kCIInputScaleKey: (250 + 750 * s) * w / 1920])
                .cropped(to: r)
            var moshed = Mosh.addResidue(displaced, b: b, prev: prev, r)
            var rng = SplitMix64(seed: run.seed ^ UInt64(max(elapsed, 0) * 30) &* 0xA24B_AED4_963E_E407)
            moshed = Self.blockMix(b, moshed, r, keep: 0.006 + 0.02 * (1 - s), block: mb, rng: &rng)
            acc.setImage(Mosh.clamp(moshed, r))
            return acc.image()
        case .smear:
            // The motion field persists: new motion is added, old motion fades only slowly, so the
            // pixels keep wandering where something moved.
            let k = o.smear
            let fresh = Mosh.motionMap(b, prev, r, blur: 12 * w / 1920)
            if run.flow == nil {
                run.flow = CIImageAccumulator(extent: r, format: .RGBAh)
                run.flow?.setImage(fresh)
            } else if let flow = run.flow {
                // field = 0.5 + keep · (field − 0.5) + (fresh − 0.5)
                let keep = 0.88 + 0.1 * k // per frame
                let decayed = flow.image().applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: keep, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: keep, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: keep, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                    "inputBiasVector": CIVector(x: 0.5 - 0.5 * keep, y: 0.5 - 0.5 * keep, z: 0.5 - 0.5 * keep, w: 0),
                ])
                let added = Mosh.matrix(fresh, 0.5, bias: 0.25, yFromBlue: false)
                    .applyingFilter("CILinearLightBlendMode", parameters: [kCIInputBackgroundImageKey: decayed])
                flow.setImage(Mosh.clamp(added, r))
            }
            guard let flow = run.flow else { return b }
            // Amplify the persistent field around 0.5 so slow drift stays visible.
            let gain = 1 + 1.5 * k
            let field = flow.image().applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: gain, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: gain, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: gain, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: 0.5 - 0.5 * gain, y: 0.5 - 0.5 * gain, z: 0.5 - 0.5 * gain, w: 0),
            ]).applyingFilter("CIColorClamp")
            let displaced = acc.image().clampedToExtent()
                .applyingFilter("CIDisplacementDistortion", parameters: ["inputDisplacementImage": field, kCIInputScaleKey: (40 + 260 * k) * (0.6 + 0.8 * s) * w / 1920])
                .cropped(to: r)
            let moshed = Mosh.addResidue(displaced, b: b, prev: prev, r, k: 0.35)
            acc.setImage(Mosh.clamp(moshed, r))
            return acc.image()
        }
    }

    /// Live is back, but 2–4 rectangles (on the macroblock grid) still show the old picture,
    /// slightly offset, and are released one after the other.
    private func frozenRegions(_ run: ConnectionRun, _ b: CIImage, _ r: CGRect, _ q: Double, s: Double) -> CIImage {
        let done = 0.9
        if q >= done { return b }
        var rng = SplitMix64(seed: run.seed ^ 0xF20E_0000_0000_0006)
        let count = 2 + Int((2 * s).rounded()) + (run.variant > 0.6 ? 1 : 0)
        let grid = max(8, (16 * r.width / 1920).rounded())
        func snap(_ v: Double) -> CGFloat { (v / grid).rounded() * grid }
        var out = b
        for i in 0 ..< count {
            let rw = snap(r.width * (0.12 + 0.16 * rng.unit()) * (0.8 + 0.5 * s))
            let rh = snap(r.height * (0.14 + 0.2 * rng.unit()) * (0.8 + 0.5 * s))
            let x = r.minX + snap(rng.unit() * (r.width - rw)), y = r.minY + snap(rng.unit() * (r.height - rh))
            let release = done * (0.15 + 0.85 * Double(i + 1) / Double(count)) * (0.88 + 0.12 * rng.unit())
            let unit = r.width / 1920
            let dx = ((1 + 7 * s) * rng.signed() * unit).rounded(), dy = ((1 + 4 * s) * rng.signed() * unit).rounded()
            if q >= release { continue }
            let piece = run.held.clampedToExtent().transformed(by: CGAffineTransform(translationX: dx, y: dy))
                .cropped(to: CGRect(x: x, y: y, width: rw, height: rh))
            out = piece.composited(over: out)
        }
        return out
    }
}
