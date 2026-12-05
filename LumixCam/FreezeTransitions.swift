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
        }
    }

    enum Category: String, CaseIterable { case standard = "", dynamic = "Dynamisch", spectacular = "Spektakulär" }

    var category: Category {
        switch self {
        case .cut, .crossfade, .dip: .standard
        case .swipe, .zoomThrough, .twirl, .pixelate: .dynamic
        case .glitch, .flash, .shatter, .vhsRewind, .badSignal: .spectacular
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
        }
    }
}

struct FreezeTransition: Equatable {
    var kind: FreezeTransitionKind
    var duration: Double
    static let durationRange = 0.1 ... 3.0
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

    /// One frame: `from` and `to` cover `rect` (origin 0,0) exactly; `progress` 0 … 1 (linear),
    /// `elapsed` seconds since the start (for effects with their own rhythm), `seed` per transition.
    func render(_ kind: FreezeTransitionKind, from a: CIImage, to b: CIImage, rect: CGRect,
                progress: Double, elapsed: Double, seed: UInt64) -> CIImage {
        let p = Self.clamp01(progress)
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
