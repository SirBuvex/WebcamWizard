import CoreGraphics
import Foundation

/// Transition presets of the passe-partout bars (on/off and change of the passe-partout format).
/// Each one is computed time-based into a `MatteFrame` that `FrameRenderer` draws with Core
/// Graphics – the stream and the app preview use the same code.
enum MatteTransition: String, CaseIterable, Identifiable {
    case standard, glide, fade, follow, softEdge, curtain, dip, iris, vignette, rubber, wipe, blinds, glitch
    var id: String { rawValue }

    var label: String {
        switch self {
        case .standard: "Standard (sanftes Federn)"
        case .glide: "Gleiten"
        case .fade: "Einblenden"
        case .follow: "Mitführen"
        case .softEdge: "Weiche Kante"
        case .curtain: "Kinovorhang"
        case .dip: "Abblende"
        case .iris: "Irisblende"
        case .vignette: "Vignette"
        case .rubber: "Gummiband"
        case .wipe: "Wischer"
        case .blinds: "Jalousie"
        case .glitch: "Glitch"
        }
    }

    enum Category: String, CaseIterable { case standard = "", subtle = "Dezent", cinematic = "Filmisch", playful = "Verspielt", spectacular = "Spektakulär" }

    var category: Category {
        switch self {
        case .standard: .standard
        case .glide, .fade, .follow, .softEdge: .subtle
        case .curtain, .dip, .iris, .vignette: .cinematic
        case .rubber, .wipe, .blinds: .playful
        case .glitch: .spectacular
        }
    }

    var defaultDuration: Double {
        switch self {
        case .standard: 0.8
        case .glide: 0.6
        case .fade: 0.5
        case .follow: 0.9
        case .softEdge: 0.8
        case .curtain: 1.4
        case .dip: 0.8
        case .iris: 1.0
        case .vignette: 1.2
        case .rubber: 1.1
        case .wipe: 0.7
        case .blinds: 0.9
        case .glitch: 0.5
        }
    }

    var durationRange: ClosedRange<Double> {
        switch self {
        case .standard, .glide, .fade, .follow, .softEdge, .dip: 0.2 ... 2.0
        case .curtain, .vignette: 0.6 ... 3.0
        case .iris: 0.5 ... 2.5
        case .rubber: 0.6 ... 2.0
        case .wipe: 0.3 ... 1.5
        case .blinds: 0.5 ... 1.5
        case .glitch: 0.3 ... 1.0
        }
    }

    var summary: String {
        switch self {
        case .standard: "Balken gleiten mit leichtem Nachfedern und kurzem Zoom (Verhalten bis 1.4.1)."
        case .glide: "Balken fahren gleichmäßig weich ein, ohne Nachfedern und ohne Zoom."
        case .fade: "Balken stehen sofort an der Zielposition und werden eingeblendet; beim Formatwechsel alte aus-, neue einblenden."
        case .follow: "Balken gleiten; das Bild wird nicht mit dem Fenster gestaucht, sondern skaliert ruhig mit, das Gesicht bleibt gleich groß."
        case .softEdge: "Wie Gleiten, die Innenkante der Balken läuft während der Bewegung weich aus."
        case .curtain: "Balken kommen langsam von außen, oben bzw. links etwas früher – wie ein Kinovorhang."
        case .dip: "Bild blendet in die Balkenfarbe ab, das Format springt, dann wieder aufblenden."
        case .iris: "Fenster wird zur Ellipse, zieht sich zusammen und öffnet sich im neuen Format."
        case .vignette: "Abdunklung wächst von den Ecken, die Balken setzen sich, die Vignette verschwindet."
        case .rubber: "Kräftige gedämpfte Feder mit sichtbarem Nachschwingen und etwas Zoom."
        case .wipe: "Die neue Balkenkante wischt von links nach rechts bzw. von oben nach unten."
        case .blinds: "Balken bauen sich aus Streifen auf, die zeitversetzt aufziehen."
        case .glitch: "Kurzes stufiges Springen zwischen altem und neuem Format mit versetzten Bildstreifen, dann Einrasten."
        }
    }
}

/// Color of the bars (sRGB, opaque).
struct BarColor: Equatable, Hashable {
    var r: Double, g: Double, b: Double
    static let black = BarColor(r: 0, g: 0, b: 0)
    var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    func cgColor(alpha: Double) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: alpha) }
    /// Relative luminance (approximate), 0 … 1.
    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }
}

/// Rectangle in fractions of the frame, origin top left (x0 < x1, y0 < y1 in 0 … 1).
struct NRect: Equatable {
    var x0: Double, y0: Double, x1: Double, y1: Double
    static let full = NRect(x0: 0, y0: 0, x1: 1, y1: 1)

    static func centered(_ size: CGSize) -> NRect {
        let w = Double(size.width), h = Double(size.height)
        return NRect(x0: (1 - w) / 2, y0: (1 - h) / 2, x1: (1 + w) / 2, y1: (1 + h) / 2)
    }
    var width: Double { x1 - x0 }
    var height: Double { y1 - y0 }
    var size: CGSize { CGSize(width: width, height: height) }
    var isFull: Bool { x0 <= 0.0001 && y0 <= 0.0001 && x1 >= 0.9999 && y1 >= 0.9999 }

    /// Per-side interpolation (each side its own progress), kept inside the frame and non-empty.
    static func lerp(_ a: NRect, _ b: NRect, left: Double, top: Double, right: Double, bottom: Double) -> NRect {
        NRect(x0: a.x0 + (b.x0 - a.x0) * left, y0: a.y0 + (b.y0 - a.y0) * top,
              x1: a.x1 + (b.x1 - a.x1) * right, y1: a.y1 + (b.y1 - a.y1) * bottom).clamped
    }
    static func lerp(_ a: NRect, _ b: NRect, _ t: Double) -> NRect { lerp(a, b, left: t, top: t, right: t, bottom: t) }

    var clamped: NRect {
        var r = NRect(x0: min(max(x0, 0), 1), y0: min(max(y0, 0), 1), x1: min(max(x1, 0), 1), y1: min(max(y1, 0), 1))
        // An overshoot may cross the sides: keep a tiny window at their middle (the renderer
        // keeps it at least 2 px).
        if r.x1 - r.x0 < 0.0001 { let m = (r.x0 + r.x1) / 2; r.x0 = max(m - 0.00005, 0); r.x1 = min(m + 0.00005, 1) }
        if r.y1 - r.y0 < 0.0001 { let m = (r.y0 + r.y1) / 2; r.y0 = max(m - 0.00005, 0); r.y1 = min(m + 0.00005, 1) }
        return r
    }

    /// Scaled about its centre.
    func scaled(_ k: Double) -> NRect {
        let cx = (x0 + x1) / 2, cy = (y0 + y1) / 2, w = width * k / 2, h = height * k / 2
        return NRect(x0: cx - w, y0: cy - h, x1: cx + w, y1: cy + h).clamped
    }

    /// Pixel rectangle in Core Graphics coordinates (origin bottom left), at least 2 px each way.
    func pixelRect(width W: Double, height H: Double) -> CGRect {
        var x = x0 * W, w = (x1 - x0) * W, y = (1 - y1) * H, h = (y1 - y0) * H
        if w < 2 { x = min(max(x + w / 2 - 1, 0), max(W - 2, 0)); w = min(2, W) }
        if h < 2 { y = min(max(y + h / 2 - 1, 0), max(H - 2, 0)); h = min(2, H) }
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

/// Everything the renderer needs to draw one frame of the matte (bars, window, effects).
struct MatteFrame {
    /// Image visible inside the union of these (bars in the bar color outside).
    var windows: [NRect]
    /// Elliptic corner rounding of the windows: 0 = rectangle, 1 = ellipse.
    var corner: Double = 0
    /// Window size the image is laid out in (fill/fit), interpolated (geometrically) from → to.
    var layoutFrom: CGSize
    var layoutTo: CGSize
    var layoutT: Double = 0
    /// Zoom of the content (1 = none).
    var zoom: Double = 1
    /// Translucent bars outside a rectangle (only inside `windows`), with their opacity.
    var fadeBars: [(NRect, Double)] = []
    /// Extra opaque bar pieces (blinds).
    var slats: [NRect] = []
    /// Soft inner edge of the bars, as a fraction of the shorter frame side.
    var feather: Double = 0
    /// Radial darkening from the corners, 0 … 1.
    var vignette: Double = 0
    /// Whole frame covered by the bar color, 0 … 1.
    var dip: Double = 0
    /// Horizontal image strips shifted sideways: (top, bottom, dx) in fractions of the frame.
    var glitch: [(Double, Double, Double)] = []

    static func settled(_ window: NRect) -> MatteFrame {
        MatteFrame(windows: [window], layoutFrom: window.size, layoutTo: window.size)
    }
}

/// Easing curves (input clamped to 0 … 1).
enum Ease {
    static func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }
    static func cubicInOut(_ t: Double) -> Double {
        let x = clamp(t)
        return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }
    static func cubicOut(_ t: Double) -> Double { 1 - pow(1 - clamp(t), 3) }
    static func smooth(_ t: Double) -> Double { let x = clamp(t); return x * x * (3 - 2 * x) }
    static func smoother(_ t: Double) -> Double { let x = clamp(t); return x * x * x * (x * (x * 6 - 15) + 10) }
    /// Inverse of `smooth` (bisection; only needed when a transition is retargeted).
    static func smoothInverse(_ y: Double) -> Double {
        var lo = 0.0, hi = 1.0
        for _ in 0 ..< 24 { let m = (lo + hi) / 2; if smooth(m) < y { lo = m } else { hi = m } }
        return (lo + hi) / 2
    }
    /// Ease-in-out with a small overshoot (the bars spring slightly past their end position).
    static func backInOut(_ t: Double) -> Double {
        let c2 = 1.525, x = clamp(t)
        return x < 0.5
            ? (pow(2 * x, 2) * ((c2 + 1) * 2 * x - c2)) / 2
            : (pow(2 * x - 2, 2) * ((c2 + 1) * (x * 2 - 2) + c2) + 2) / 2
    }
    /// Damped spring with about 2½ visible swings, exactly 1 at the end.
    static func spring(_ t: Double) -> Double {
        let x = clamp(t)
        let raw = { (x: Double) in 1 - exp(-4.6 * x) * cos(5 * .pi * x) }
        return raw(x) + (1 - raw(1)) * x
    }
}

/// Time-based animation of the passe-partout window of one camera.
struct MatteAnimation {
    var transition: MatteTransition
    var from: NRect
    var to: NRect
    var start: Double
    var duration: Double
    /// Seed for the pseudo-random glitch steps.
    var seed: UInt64 = 0

    static func settled(at goal: NRect) -> MatteAnimation {
        MatteAnimation(transition: .glide, from: goal, to: goal, start: -.infinity, duration: 1)
    }

    func progress(at now: Double) -> Double { duration > 0 ? (now - start) / duration : 1 }
    func isDone(at now: Double) -> Bool { progress(at: now) >= 1 || from == to }

    /// A new goal: starts at the current state of this animation (also mid-animation).
    func retargeted(to goal: NRect, transition: MatteTransition, duration: Double, now: Double) -> MatteAnimation {
        var next = MatteAnimation(transition: transition, from: currentWindow(at: now), to: goal, start: now,
                                  duration: duration)
        // Seed from the formats, so stream and preview glitch alike.
        next.seed = [next.from.x0, next.from.y0, goal.x0, goal.y0].reduce(0x9E3779B97F4A7C15) { ($0 ^ $1.bitPattern) &* 0x100000001B3 }
        // Dip: continue from the current darkness instead of jumping back to the picture
        // (or to black): start the new dip where it is as dark as now.
        if transition == .dip, !isDone(at: now) {
            let a = dipAlpha(at: now)
            if a > 0 { next.start = now - 0.45 * Ease.smoothInverse(a) * duration }
        }
        return next
    }

    /// Window to start a new animation from: the geometric window, or for the non-geometric
    /// presets the format that dominates the picture right now.
    func currentWindow(at now: Double) -> NRect {
        let p = progress(at: now)
        guard p < 1, from != to else { return to }
        switch transition {
        case .fade, .dip, .blinds: return p < 0.5 ? from : to
        case .glitch: return frame(at: now).windows.last ?? to
        default:
            let f = frame(at: now)
            // Bounding box of the windows (one rect for all geometric presets).
            return f.windows.dropFirst().reduce(f.windows.first ?? to) {
                NRect(x0: min($0.x0, $1.x0), y0: min($0.y0, $1.y0), x1: max($0.x1, $1.x1), y1: max($0.y1, $1.y1))
            }
        }
    }

    private func dipAlpha(at now: Double) -> Double {
        guard transition == .dip else { return 0 }
        let p = Ease.clamp(progress(at: now))
        if p < 0.45 { return Ease.smooth(p / 0.45) }
        if p < 0.55 { return 1 }
        return 1 - Ease.smooth((p - 0.55) / 0.45)
    }

    func frame(at now: Double) -> MatteFrame {
        let p = progress(at: now)
        guard p < 1, from != to else { return .settled(to) }
        let t = max(p, 0)
        switch transition {
        case .standard:
            let w = NRect.lerp(from, to, Ease.backInOut(t))
            var f = MatteFrame.settled(w)
            f.zoom = 1 + 0.04 * sin(.pi * t)
            return f
        case .glide:
            return .settled(NRect.lerp(from, to, Ease.cubicInOut(t)))
        case .softEdge:
            var f = MatteFrame.settled(NRect.lerp(from, to, Ease.cubicInOut(t)))
            f.feather = 0.035 * min(1, 1.8 * sin(.pi * t))
            return f
        case .follow:
            let w = NRect.lerp(from, to, Ease.cubicInOut(t))
            return MatteFrame(windows: [w], layoutFrom: from.size, layoutTo: to.size, layoutT: Ease.smoother(t))
        case .fade:
            let e = Ease.cubicInOut(t)
            var f = MatteFrame(windows: [from, to], layoutFrom: from.size, layoutTo: to.size, layoutT: e)
            f.fadeBars = [(from, 1 - e), (to, e)]
            return f
        case .curtain:
            // Top/left first, bottom/right ~80 ms later; calm ease-out.
            let delay = min(0.08, duration * 0.2)
            let span = max(duration - delay, 0.01)
            let lead = Ease.cubicOut((t * duration) / span), trail = Ease.cubicOut((t * duration - delay) / span)
            let w = NRect.lerp(from, to, left: lead, top: lead, right: trail, bottom: trail)
            return MatteFrame(windows: [w], layoutFrom: w.size, layoutTo: w.size)
        case .wipe:
            // Left (top) edge first, then the right (bottom) one: the window is briefly off centre.
            let lead = Ease.cubicInOut(t / 0.6), trail = Ease.cubicInOut((t - 0.4) / 0.6)
            let w = NRect.lerp(from, to, left: lead, top: lead, right: trail, bottom: trail)
            let e = Ease.cubicInOut(t)
            return MatteFrame(windows: [w], layoutFrom: from.size, layoutTo: to.size, layoutT: e)
        case .rubber:
            let w = NRect.lerp(from, to, Ease.spring(t))
            var f = MatteFrame.settled(w)
            f.zoom = 1 + 0.06 * sin(.pi * t) * exp(-1.5 * t)
            return f
        case .dip:
            let w = t < 0.5 ? from : to
            var f = MatteFrame.settled(w)
            f.dip = dipAlpha(at: now)
            return f
        case .iris:
            let split = 0.45
            let layout = Ease.smooth(t)
            if t < split {
                let q = Ease.cubicInOut(t / split)
                return MatteFrame(windows: [from.scaled(1 - 0.65 * q)], corner: q,
                                  layoutFrom: from.size, layoutTo: to.size, layoutT: layout)
            }
            let q = Ease.cubicInOut((t - split) / (1 - split))
            return MatteFrame(windows: [to.scaled(0.35 + 0.65 * q)], corner: 1 - q,
                              layoutFrom: from.size, layoutTo: to.size, layoutT: layout)
        case .vignette:
            let w = NRect.lerp(from, to, Ease.cubicInOut((t - 0.25) / 0.5))
            var f = MatteFrame.settled(w)
            f.vignette = Ease.smooth(t / 0.35) * (1 - Ease.smooth((t - 0.65) / 0.35))
            return f
        case .blinds:
            return blindsFrame(t)
        case .glitch:
            return glitchFrame(t, now: now)
        }
    }

    /// Bars build up (or clear) in slats: every side whose bar changes is split into 4 slats
    /// parallel to its edge that open one after another (outside in; closing inside out).
    private func blindsFrame(_ t: Double) -> MatteFrame {
        let slatsPerSide = 4
        let slatTime = 0.5, stagger = (1 - slatTime) / Double(slatsPerSide - 1)
        var slats: [NRect] = []
        // Sides: (outer edge from → to along an axis), the other axis range of the band.
        func side(from a: Double, to b: Double, outward: Double, horizontal: Bool) {
            guard abs(a - b) > 0.0001 else { return }
            // Growing bar: the edge moves inward (away from the outer frame side).
            let growing = (b - a) * outward < 0
            let lo = min(a, b), hi = max(a, b), band = (hi - lo) / Double(slatsPerSide)
            // Other axis: growing → inside `from`; shrinking → inside `to` (outside both is opaque anyway).
            let other = growing ? from : to
            for i in 0 ..< slatsPerSide {
                // Slat order: outside in (index 0 = next to the frame edge).
                let fromOuter = outward < 0 ? i : slatsPerSide - 1 - i
                let start = lo + band * Double(i)
                let order = growing ? fromOuter : slatsPerSide - 1 - fromOuter
                var k = Ease.cubicInOut((t - Double(order) * stagger) / slatTime)
                if !growing { k = 1 - k }
                guard k > 0.001 else { continue }
                let mid = start + band / 2, half = band * k / 2
                slats.append(horizontal
                    ? NRect(x0: other.x0, y0: mid - half, x1: other.x1, y1: mid + half)
                    : NRect(x0: mid - half, y0: other.y0, x1: mid + half, y1: other.y1))
            }
        }
        side(from: from.y0, to: to.y0, outward: -1, horizontal: true)
        side(from: from.y1, to: to.y1, outward: 1, horizontal: true)
        side(from: from.x0, to: to.x0, outward: -1, horizontal: false)
        side(from: from.x1, to: to.x1, outward: 1, horizontal: false)
        var f = MatteFrame(windows: [from, to], layoutFrom: from.size, layoutTo: to.size, layoutT: Ease.smooth(t))
        f.slats = slats
        return f
    }

    /// Steps of ~50 ms: old or new format at random (more and more often the new one), some
    /// steps with 6–8 horizontal strips shifted sideways; the last 20 % rest on the new format.
    private func glitchFrame(_ t: Double, now: Double) -> MatteFrame {
        guard t < 0.8 else { return .settled(to) }
        let step = UInt64(max((now - start) / 0.05, 0))
        var rng = SplitMix(seed: seed ^ (step &* 0xD1B54A32D192ED03))
        let showNew = rng.unit() < 0.25 + 0.75 * (t / 0.8)
        let w = showNew ? to : from
        var f = MatteFrame.settled(w)
        if rng.unit() < 0.65 {
            let count = 6 + Int(rng.next() % 3)
            var weights = (0 ..< count).map { _ in 0.4 + rng.unit() }
            let sum = weights.reduce(0, +)
            weights = weights.map { $0 / sum }
            var y = 0.0
            let strength = 0.08 * (1 - 0.5 * t / 0.8)
            for wgt in weights {
                let shifted = rng.unit() < 0.55
                let dx = shifted ? (rng.unit() * 2 - 1) * strength : 0
                if shifted { f.glitch.append((y, y + wgt, dx)) }
                y += wgt
            }
        }
        return f
    }
}

/// Small deterministic random generator (same step → same glitch in stream and preview).
struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}
