import CoreGraphics
import CoreImage
import Foundation
import SwiftUI

// MARK: - Permanent effects ("pranks") on the sent picture

/// Effects that run on the sent picture as long as they are switched on: they act on the
/// source picture after LUT/adjustments and before format crop and passe-partout (the bars stay
/// clean), for every source and also during a freeze. Built from Core Image filters only.
enum LiveEffectKind: String, CaseIterable, Identifiable {
    // Raw values are part of the settings keys; keep them.
    case badSignal, glitch, vhs, freezeFake
    /// Continuous: the call sends at a reduced resolution (group "Schlechte Verbindung").
    case lowResolution
    /// Bursts built from the "Schlechte Verbindung" transitions (hang, artefacts, back to live).
    case connFrameDrops, connRowRebuild, connBlockRebuild, connBlurSharpen, connDatamosh, connFrozenRegions
    /// Burst "Verbindung bricht ein": drops, long hang, rungs down, a while down, recovery.
    case connBreakdown
    var id: String { rawValue }

    enum Group { case classic, connection }

    var group: Group {
        switch self {
        case .badSignal, .glitch, .vhs, .freezeFake: .classic
        default: .connection
        }
    }

    static let classic = allCases.filter { $0.group == .classic }
    /// The burst effects of the group "Schlechte Verbindung" (with "Jetzt auslösen").
    static let connectionBursts = allCases.filter { $0.transition != nil || $0 == .connBreakdown }

    /// Transition whose renderer draws one burst.
    var transition: FreezeTransitionKind? {
        switch self {
        case .connFrameDrops: .frameDrops
        case .connRowRebuild: .rowRebuild
        case .connBlockRebuild: .blockRebuild
        case .connBlurSharpen: .lowResolution
        case .connDatamosh: .datamosh
        case .connFrozenRegions: .frozenRegions
        default: nil
        }
    }

    var label: String {
        switch self {
        case .badSignal: "Schlechter Empfang"
        case .glitch: "Glitch"
        case .vhs: "VHS / Rauschen"
        case .freezeFake: "Einfrieren-Fake"
        case .lowResolution: "Schlechte Auflösung"
        case .connBreakdown: "Verbindung bricht ein"
        default: transition?.label ?? rawValue
        }
    }

    var systemImage: String {
        switch self {
        case .badSignal: "wifi.exclamationmark"
        case .glitch: "bolt.horizontal"
        case .vhs: "tv"
        case .freezeFake: "pause.rectangle"
        case .lowResolution: "square.grid.3x3"
        case .connFrameDrops: "film.stack"
        case .connRowRebuild: "text.alignleft"
        case .connBlockRebuild: "square.grid.2x2"
        case .connBlurSharpen: "camera.filters"
        case .connDatamosh: "paintbrush.pointed"
        case .connFrozenRegions: "rectangle.dashed"
        case .connBreakdown: "chart.line.downtrend.xyaxis"
        }
    }

    var summary: String {
        switch self {
        case .badSignal: "Ab und zu stockt das Bild, springt und zerfällt kurz in grobe Blöcke – wie eine wackelige Verbindung."
        case .glitch: "Ab und zu kurze digitale Störungen: versetzte Zeilen, verschobene Farbkanäle, Körnung."
        case .vhs: "Dauernd wie ein altes Videoband: blasse, verschmierte Farben, Rauschen, Zeilen; ab und zu Spurlage-Störungen."
        case .freezeFake: "Das Bild bleibt ab und zu kurz hängen, als wäre die Verbindung weg, und läuft dann weiter."
        case .lowResolution: "Dauernd so, als hätte der Call die Auflösung heruntergeregelt: echte JPEG-Kompression auf dem verkleinerten Bild (Blöcke, Ringe an Kanten, Farbbluten, Stufen in Verläufen), ab und zu ein kurzer Hänger, bei viel Stärke stockender. Beim Einschalten bricht die Verbindung erst ein, beim Ausschalten erholt sie sich in Stufen. Schwankend: wechselt in Stufen wie eine adaptive Bitrate."
        case .connFrameDrops: "Das Bild hängt kurz, dann läuft es stockend weiter (fehlende und doppelte Bilder), bis es sich fängt."
        case .connRowRebuild: "Das Bild hängt, dann baut sich das aktuelle ruckweise von oben nach unten neu auf."
        case .connBlockRebuild: "Das Bild hängt, dann kommt das aktuelle Bild Slice für Slice zurück (Makroblock-Zeilen, einzelne verspätet), erst komprimiert, dann scharf."
        case .connBreakdown: "Ein ganzer Einbruch: einige kurze Framedrops, ein längerer Hänger, dann wird das Bild in Stufen kleiner und artefaktreicher, bleibt eine Weile schlecht und erholt sich in Stufen. Jedes Mal anders. Mit „Dauerhaft“ bleibt die Verbindung danach instabil, bis du sie beendest."
        case .connBlurSharpen: "Das Bild hängt, dann kommt es grob und matschig zurück und wird in wenigen Stufen wieder scharf."
        case .connDatamosh: "Das Bild hängt, dann verschmiert die Bewegung die Pixel des hängenden Bilds, bis ein sauberes Bild alles ersetzt."
        case .connFrozenRegions: "Das Bild hängt, dann läuft es weiter – nur einige Rechtecke bleiben noch stehen und lösen sich nacheinander."
        }
    }

    /// Shortcut to switch it on/off: ⌥⌘1 … ⌥⌘5 (⌥⌘0: all off). The bursts have none (they have a trigger).
    var shortcutKey: Character? {
        switch self {
        case .badSignal: "1"
        case .glitch: "2"
        case .vhs: "3"
        case .freezeFake: "4"
        case .lowResolution: "5"
        default: nil
        }
    }

    var shortcutLabel: String { shortcutKey.map { "⌥⌘\($0)" } ?? "" }

    /// Shortcut "Jetzt auslösen" of a burst: ⌃⌥⌘1 … ⌃⌥⌘7 ("Verbindung bricht ein" is the 7th).
    var triggerKey: Character? {
        Self.connectionBursts.firstIndex(of: self).map { Character(String($0 + 1)) }
    }

    var triggerLabel: String { triggerKey.map { "⌃⌥⌘\($0)" } ?? "" }

    /// What "Häufigkeit" means for this effect (VHS is always on, its frequency is for the bursts).
    var frequencyHelp: String {
        switch self {
        case .vhs: "Wie oft zusätzlich Spurlage-Störungen durchs Bild laufen (selten: etwa alle 25 s, oft: alle 1–2 s)."
        case .lowResolution: "Wie oft die Auflösung wechselt (selten: etwa alle 25 s, oft: alle 1–2 s)."
        case .connBreakdown: "Wie oft ein Einbruch kommt (selten: etwa alle 25 s, oft: alle 1–2 s). Dauerhaft: wie unruhig die Verbindung ist (selten: ruhig, ab und zu ein Hänger; oft: ständig Drops, Hänger und Stufenwechsel)."
        default: "Wie oft der Effekt auftritt (selten: etwa alle 25 s, oft: alle 1–2 s)."
        }
    }
}

struct LiveEffectSetting: Equatable {
    var enabled = false
    /// 0 … 1
    var strength = 0.5
    /// 0 … 1
    var frequency = 0.5
    /// Only "Schlechte Auflösung": the resolution changes in steps over time.
    var fluctuating = false
    /// Only "Verbindung bricht ein": after the breakdown it stays bad (unstable) until switched
    /// off or triggered again, then recovers in rungs. Stored; `enabled` is off at every start.
    var permanent = false

    /// "Verbindung bricht ein" running permanently (switched on with the option "Dauerhaft").
    var permanentOn: Bool { enabled && permanent }
}

typealias LiveEffectSettings = [LiveEffectKind: LiveEffectSetting]

// MARK: Processor

/// Applies the switched-on effects to each sent frame. Thread-safe: settings come from the main
/// thread, frames from the frame pump or the player queue (never two at once for the output,
/// but guarded anyway). Idle effects (between two bursts) cost nothing: the frame passes through.
final class LiveEffectsProcessor: @unchecked Sendable { // all state behind `lock`
    private struct Event {
        let start: Double
        let duration: Double
        let seed: UInt64
        /// Strength fixed for the whole burst (the transition renderers expect it constant).
        var strength = 0.5
        /// Started with "Jetzt auslösen": runs to its end even if the effect is not switched on.
        var triggered = false
        /// "Schlechte Verbindung" bursts: the picture at the start (owned copy) the burst hangs on.
        var held: CGImage?
    }
    private struct State {
        var nextAt: Double
        var event: Event?
    }

    private let lock = NSLock()
    private var _settings: LiveEffectSettings = [:]
    private var states: [LiveEffectKind: State] = [:]
    /// Bursts requested with "Jetzt auslösen", started with the next frame.
    private var pending: [LiveEffectKind: Event] = [:]
    /// One renderer per burst effect (they keep state between the frames of a burst).
    private var renderers: [LiveEffectKind: FreezeTransitionRenderer] = [:]
    /// Picture held by the fake freeze.
    private var held: CGImage?
    /// Last sent picture (for the stutter of "bad signal").
    private var previous: (time: Double, image: CGImage)?
    private var stutterHold: (step: UInt64, image: CGImage)?
    /// "Schlechte Auflösung": current rung of the resolution ladder, next change (fluctuating),
    /// last sent picture for the reduced frame rate.
    private var lowResRung: Int?
    private var lowResNextAt = 0.0
    private var lowResHold: (slot: Int, image: CGImage)?
    /// "Verbindung bricht ein" while a burst runs.
    private var streams: [LiveEffectKind: CallStream] = [:]
    /// "Schlechte Auflösung" switched on last frame; the breakdown after switching on (intro) or the
    /// recovery after switching off; the height sent last; single drops and quality dips.
    private var lowResWasOn = false
    private var lowResRamp: (stream: CallStream, start: Double, intro: Bool)?
    private var lowResLastHeight = CallCodec.full
    private var lowResNextDrop = 0.0, lowResDropUntil = 0.0
    private var lowResNextPump = 0.0, lowResPumpUntil = 0.0
    /// "Verbindung bricht ein" dauerhaft: the breakdown (intro), then stretches of an unstable
    /// connection one after the other, after switching off the recovery.
    private struct Permanent {
        enum Phase { case intro, unstable, recovery }
        var phase: Phase
        var seed: UInt64
        /// Number of the current unstable stretch (each drawn from `seed` and it).
        var index: Int
        var stream: CallStream
        var start: Double
        func height(at now: Double) -> Double { stream.script.step(at: max(now - start, 0)).height }
    }
    private var permanent: Permanent?
    /// Seed of a permanent breakdown (random; fixed in tests and renders).
    var seedSource: () -> UInt64 = { UInt64.random(in: .min ... .max) }
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    var settings: LiveEffectSettings {
        get { lock.withLock { _settings } }
        set { lock.withLock { _settings = newValue } }
    }

    var anyEnabled: Bool { lock.withLock { _settings.values.contains { $0.enabled } } }

    /// Running burst of an effect (start, duration in monotonic seconds); for diagnostics and tests.
    func burst(_ kind: LiveEffectKind) -> (start: Double, duration: Double)? {
        lock.withLock { states[kind]?.event.map { ($0.start, $0.duration) } }
    }

    /// "Verbindung bricht ein" dauerhaft runs (also while it recovers after switching off).
    var permanentBreakdownRunning: Bool { lock.withLock { permanent != nil } }

    /// Phase and height of the permanent breakdown at `now`; for tests and renders.
    func permanentBreakdownState(now: Double) -> (phase: String, height: Double, hang: Bool)? {
        lock.withLock {
            permanent.map { p in
                let t = max(now - p.start, 0)
                return ("\(p.phase)", p.height(at: now), p.stream.script.hang(at: t) != nil)
            }
        }
    }

    /// Height of the current rung of "Schlechte Auflösung" when fluctuating (else nil); for tests.
    var lowResRungHeight: Double? { lock.withLock { lowResRung.map { Self.lowResLadder[$0] } } }

    /// Starts one burst of a "Schlechte Verbindung" effect with the next frame, also when it is
    /// not switched on (ignored while one of it runs). Returns its duration in seconds.
    @discardableResult
    func trigger(_ kind: LiveEffectKind) -> Double {
        lock.withLock {
            guard LiveEffectKind.connectionBursts.contains(kind) else { return 0 }
            if kind == .connBreakdown, permanent != nil { return 0 }
            if let e = states[kind]?.event { return e.duration }
            let strength = _settings[kind]?.strength ?? 0.5
            let seed = UInt64.random(in: .min ... .max)
            let e = Event(start: 0, duration: Self.eventDuration(kind, strength: strength, seed: seed),
                          seed: seed, strength: strength, triggered: true)
            pending[kind] = e
            return e.duration
        }
    }

    /// Ends every running burst at once (back to the clean picture with the next frame).
    func cancelAll() {
        lock.withLock {
            states = [:]
            pending = [:]
            renderers = [:]
            streams = [:]
            permanent = nil
            lowResWasOn = false
            lowResRamp = nil
            lowResLastHeight = CallCodec.full
            held = nil
            stutterHold = nil
            lowResRung = nil
            lowResHold = nil
        }
    }

    /// Mean pause between two bursts for a frequency 0 … 1: 25 s … 1.5 s (geometric).
    static func meanInterval(_ frequency: Double) -> Double {
        25 * pow(1.5 / 25, min(max(frequency, 0), 1))
    }

    /// Length of a burst with this seed ("Verbindung bricht ein": its whole timeline).
    static func eventDuration(_ kind: LiveEffectKind, strength: Double, seed: UInt64) -> Double {
        if kind == .connBreakdown { return breakdownScript(seed: seed, strength: strength).duration }
        var rng = SplitMix64(seed: seed ^ 0xD0_7A71_0000_0001)
        return burstDuration(kind, strength: strength, random: rng.unit())
    }

    /// Lowest rung of "Verbindung bricht ein": about 360 lines (0 %) … 144 lines (100 %).
    static func breakdownTarget(strength s: Double) -> Double {
        let h = 360 * pow(0.4, min(max(s, 0), 1))
        return CallCodec.ladder.min { abs($0 - h) < abs($1 - h) } ?? 240
    }

    static func breakdownScript(seed: UInt64, strength s: Double) -> CallScript {
        .breakdown(seed: seed, strength: s, to: breakdownTarget(strength: s), episode: true)
    }

    /// Bursts of "Schlechte Verbindung": 0.6 s (subtle) … 2.5 s (strong) ±15 %. The length comes
    /// from the strength (no extra slider): a heavier outage hangs longer and needs longer to
    /// recover, and the renderers scale their artefacts with the same strength.
    static func burstDuration(_ kind: LiveEffectKind, strength s: Double, random u: Double) -> Double {
        let k = 0.6 + 0.8 * u
        switch kind {
        case .badSignal: return (0.8 + 2.4 * s) * k
        case .glitch: return (0.15 + 0.7 * s) * k
        case .vhs: return (0.5 + 1.5 * s) * k
        case .freezeFake: return (0.5 + 3.5 * s) * k
        case .lowResolution: return 0
        default: return min(max((0.6 + 1.9 * min(max(s, 0), 1)) * (0.85 + 0.3 * u), 0.6), 2.5)
        }
    }

    /// One frame. `now`: monotonic seconds.
    func apply(_ image: CGImage, now: Double = ProcessInfo.processInfo.systemUptime) -> CGImage {
        lock.lock()
        defer { lock.unlock() }
        let settings = _settings
        updatePermanent(settings[.connBreakdown] ?? LiveEffectSetting(), now: now)
        // Burst scheduling.
        var active: [LiveEffectKind: (Event, LiveEffectSetting)] = [:]
        for kind in LiveEffectKind.allCases where kind != .lowResolution {
            let s = settings[kind] ?? LiveEffectSetting()
            if kind == .connBreakdown, permanent != nil {
                // The permanent breakdown replaces the bursts (also while it recovers).
                states[kind] = nil
                pending[kind] = nil
                streams[kind] = nil
                continue
            }
            var state = states[kind]
            if let e = state?.event, now - e.start >= e.duration {
                state?.event = nil
                state?.nextAt = now + Self.meanInterval(s.frequency) * Double.random(in: 0.4 ... 1.6)
                renderers[kind] = nil
                streams[kind] = nil
            }
            if var e = pending.removeValue(forKey: kind), state?.event == nil {
                e = Event(start: now, duration: e.duration, seed: e.seed, strength: e.strength, triggered: true)
                if state == nil { state = State(nextAt: now + Self.meanInterval(s.frequency) * Double.random(in: 0.4 ... 1.6), event: nil) }
                state?.event = e
            }
            guard s.enabled else {
                // A burst started with "Jetzt auslösen" runs to its end.
                if let st = state, let e = st.event, e.triggered {
                    states[kind] = st
                    active[kind] = (e, s)
                } else {
                    states[kind] = nil
                    renderers[kind] = nil
                    streams[kind] = nil
                }
                continue
            }
            // Freshly switched on: the first burst comes soon, so you see that it works.
            var st = state ?? State(nextAt: now + 0.4 + 0.6 * Double.random(in: 0 ... 1), event: nil)
            if st.event == nil, now >= st.nextAt {
                let seed = UInt64.random(in: .min ... .max)
                st.event = Event(start: now, duration: Self.eventDuration(kind, strength: s.strength, seed: seed),
                                 seed: seed, strength: s.strength)
            }
            states[kind] = st
            if let e = st.event { active[kind] = (e, s) }
        }

        // Fake freeze wins: the picture just hangs (nothing else moves on it).
        if active[.freezeFake] != nil {
            if held == nil { held = previous?.image ?? JPEG.copy(image) ?? image }
            if let held { return held }
        } else {
            held = nil
        }

        let vhsOn = settings[.vhs]?.enabled == true
        let lowRes = settings[.lowResolution].flatMap { $0.enabled ? $0 : nil }
        // Switched on: the connection breaks down to the chosen resolution first. Switched off:
        // it recovers in rungs (⌥⌘0 "Alle aus" cancels everything and is clean at once).
        if (lowRes != nil) != lowResWasOn {
            lowResWasOn = lowRes != nil
            let seed = UInt64.random(in: .min ... .max)
            if let lowRes {
                let target = lowResHeight(lowRes, now: now)
                lowResRamp = (CallStream(script: .breakdown(seed: seed, strength: lowRes.strength, to: target, episode: false)), now, true)
            } else if lowResLastHeight < CallCodec.full {
                let strength = settings[.lowResolution]?.strength ?? 0.5
                lowResRamp = (CallStream(script: .recovery(seed: seed, strength: strength, from: lowResLastHeight, hang: 0, rebuild: 0)), now, false)
            } else {
                lowResRamp = nil
            }
        }
        if let ramp = lowResRamp, now - ramp.start >= ramp.stream.duration {
            lowResRamp = nil
            lowResRung = nil
            lowResNextDrop = 0
            lowResNextPump = 0
        }
        if lowRes == nil, lowResRamp == nil {
            lowResRung = nil
            lowResHold = nil
            lowResLastHeight = CallCodec.full
            lowResNextDrop = 0
            lowResNextPump = 0
        }
        guard vhsOn || lowRes != nil || lowResRamp != nil || permanent != nil || !active.isEmpty else {
            stutterHold = nil
            remember(image, now: now, owned: false)
            return image
        }

        // Reduced frame rate of "Schlechte Auflösung": repeat the last sent picture.
        var lowResSlot: Int?
        if let lowRes, lowResRamp == nil {
            // Now and then a single drop of 2–3 frames (every 3–6 s, more often when strong).
            if now >= lowResNextDrop {
                if lowResNextDrop > 0 { lowResDropUntil = now + Double(Int.random(in: 2 ... 3)) / 30 }
                lowResNextDrop = now + Double.random(in: 3 ... 6) * (1.4 - 0.6 * lowRes.strength)
            }
            if now < lowResDropUntil, let prev = previous?.image, prev.width == image.width, prev.height == image.height {
                return prev
            }
            let fps = Self.lowResFrameRate(strength: lowRes.strength)
            if fps < 30 {
                let slot = Int(now * fps)
                if let hold = lowResHold, hold.slot == slot,
                   hold.image.width == image.width, hold.image.height == image.height { return hold.image }
                lowResSlot = slot
            }
        }

        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        var img = CIImage(cgImage: image)
        // "Schlechte Verbindung" bursts: hang on the picture of the start, then the transition's
        // artefacts back to the running picture.
        if let (e, _) = active[.connBreakdown] {
            let stream = streams[.connBreakdown] ?? CallStream(script: Self.breakdownScript(seed: e.seed, strength: e.strength))
            streams[.connBreakdown] = stream
            img = stream.frame(img, rect, t: max(now - e.start, 0))
        }
        if let p = permanent {
            img = p.stream.frame(img, rect, t: max(now - p.start, 0))
        }
        for kind in LiveEffectKind.connectionBursts {
            guard let (e, _) = active[kind], let transition = kind.transition else { continue }
            var event = e
            if event.held == nil {
                event.held = JPEG.copy(image)
                states[kind]?.event = event
            }
            guard let heldImage = event.held, heldImage.width == image.width, heldImage.height == image.height else {
                // Picture size changed (other source): end the burst cleanly.
                states[kind]?.event = nil
                renderers[kind] = nil
                continue
            }
            let renderer = renderers[kind] ?? FreezeTransitionRenderer()
            renderers[kind] = renderer
            let elapsed = max(now - event.start, 0)
            img = renderer.render(transition, from: CIImage(cgImage: heldImage), to: img, rect: rect,
                                  progress: elapsed / event.duration, elapsed: elapsed, seed: event.seed,
                                  duration: event.duration, strength: event.strength)
        }
        if let ramp = lowResRamp {
            img = ramp.stream.frame(img, rect, t: max(now - ramp.start, 0))
            lowResLastHeight = ramp.stream.lastHeight
        } else if let lowRes {
            let h = lowResHeight(lowRes, now: now)
            // Quality flickers a little per frame and dips for 5–10 frames every 1–3 s.
            if now >= lowResNextPump {
                if lowResNextPump > 0 { lowResPumpUntil = now + Double(Int.random(in: 5 ... 10)) / 30 }
                lowResNextPump = now + Double.random(in: 1 ... 3)
            }
            let q = CallCodec.quality(height: h) - 0.02 * lowRes.strength + Double.random(in: -0.04 ... 0.04)
                - (now < lowResPumpUntil ? 0.08 : 0)
            img = Self.lowResolution(img, rect, height: h, strength: lowRes.strength, quality: min(max(q, 0.05), 0.9))
            lowResLastHeight = h
        }
        if vhsOn, let s = settings[.vhs] {
            var burst = 0.0
            var seed = UInt64(now * 30)
            if let (e, _) = active[.vhs] {
                let q = (now - e.start) / e.duration
                burst = sin(.pi * min(max(q, 0), 1))
                seed ^= e.seed
            }
            img = Self.vhs(img, rect, strength: s.strength, burst: burst, time: now, seed: seed)
        }
        if let (e, s) = active[.badSignal] {
            img = badSignal(img, rect, event: e, strength: s.strength, now: now)
        } else {
            stutterHold = nil
        }
        if let (e, s) = active[.glitch] {
            let q = min(max((now - e.start) / e.duration, 0), 1)
            let step = UInt64((now - e.start) * 15)
            var rng = SplitMix64(seed: e.seed ^ (step &* 0xD6E8_FEB8_6659_FD93))
            let env = (0.35 + 0.65 * s.strength) * pow(sin(.pi * q), 0.5) * (0.7 + 0.3 * rng.unit())
            img = FreezeTransitionRenderer.glitchLayer(img, other: img, rect, env: env, rng: &rng)
        }
        guard let out = context.createCGImage(img.cropped(to: rect), from: rect, format: .BGRA8, colorSpace: colorSpace) else {
            return image
        }
        remember(out, now: now, owned: true)
        if let lowResSlot { lowResHold = (lowResSlot, out) } else { lowResHold = nil }
        return out
    }

    // MARK: Permanent breakdown

    /// Starts, continues and ends "Verbindung bricht ein" dauerhaft. Switched on: the breakdown
    /// as in a burst (down to the rung of the strength), then unstable stretches one after the
    /// other. Switched off: recovery in rungs from where it is. Switched on again while it
    /// recovers: unstable again from there (no second breakdown from full).
    private func updatePermanent(_ s: LiveEffectSetting, now: Double) {
        if s.permanentOn {
            if permanent == nil || permanent?.phase == .recovery {
                // Coming from a running burst or a recovery: carry on from its height.
                let h = permanent?.height(at: now)
                    ?? states[.connBreakdown]?.event.flatMap { e in streams[.connBreakdown].map { $0.script.step(at: now - e.start).height } }
                    ?? CallCodec.full
                let seed = seedSource()
                if h >= CallCodec.full {
                    let script = CallScript.breakdown(seed: seed, strength: s.strength, to: Self.breakdownTarget(strength: s.strength), episode: false)
                    permanent = Permanent(phase: .intro, seed: seed, index: 0, stream: CallStream(script: script), start: now)
                } else {
                    let script = CallScript.unstable(seed: seed, index: 0, strength: s.strength, frequency: s.frequency,
                                                     from: h, base: Self.breakdownTarget(strength: s.strength))
                    permanent = Permanent(phase: .unstable, seed: seed, index: 0, stream: CallStream(script: script), start: now)
                }
            }
        } else if let p = permanent, p.phase != .recovery {
            let h = p.height(at: now)
            if h < CallCodec.full {
                let script = CallScript.recovery(seed: p.seed ^ 0x0FF0_0000_0000_0001, strength: s.strength, from: h, hang: 0, rebuild: 0)
                permanent = Permanent(phase: .recovery, seed: p.seed, index: p.index, stream: CallStream(script: script), start: now)
            } else {
                permanent = nil
            }
        }
        // Next stretch (strength and frequency as set now), or done after the recovery.
        if let p = permanent, now - p.start >= p.stream.duration {
            if p.phase == .recovery {
                permanent = nil
            } else {
                let index = p.phase == .intro ? 0 : p.index + 1
                let script = CallScript.unstable(seed: p.seed, index: index, strength: s.strength, frequency: s.frequency,
                                                 from: p.stream.script.endHeight, base: Self.breakdownTarget(strength: s.strength))
                permanent = Permanent(phase: .unstable, seed: p.seed, index: index, stream: CallStream(script: script),
                                      start: max(p.start + p.stream.duration, now - CallScript.frame))
            }
        }
    }

    /// Keeps the last sent picture (a source frame that may point into a capture pool is only
    /// copied when it is needed: at the start of a fake freeze).
    private func remember(_ image: CGImage, now: Double, owned: Bool) {
        previous = owned ? (now, image) : nil
    }

    // MARK: Low resolution

    /// Resolution ladder of a video call (picture height in lines).
    static let lowResLadder = CallCodec.ladder

    /// Height the strength stands for: 720 lines (0 %) … 144 lines (100 %), geometric.
    static func lowResTargetHeight(strength s: Double) -> Double {
        720 * pow(144.0 / 720, min(max(s, 0), 1))
    }

    /// Frame rate the call sends at: 30 (up to 40 %), 20 (up to 75 %), else 15 fps.
    static func lowResFrameRate(strength s: Double) -> Double {
        s < 0.4 ? 30 : (s < 0.75 ? 20 : 15)
    }

    /// Current height: constant, or (fluctuating) a rung of the ladder around the target that
    /// changes like an adaptive bitrate – sudden drops by one or two rungs, slow climbs back.
    private func lowResHeight(_ s: LiveEffectSetting, now: Double) -> Double {
        let target = Self.lowResTargetHeight(strength: s.strength)
        guard s.fluctuating else { lowResRung = nil; return target }
        let ladder = Self.lowResLadder
        let t = ladder.indices.min { abs(ladder[$0] - target) < abs(ladder[$1] - target) } ?? 1
        let lo = max(t - 2, 0), hi = min(t + 2, ladder.count - 1)
        guard var rung = lowResRung else {
            lowResRung = t
            lowResNextAt = now + Self.meanInterval(s.frequency) * Double.random(in: 0.5 ... 1.5)
            return ladder[t]
        }
        if now >= lowResNextAt {
            if Double.random(in: 0 ... 1) < 0.35 || rung <= lo {
                rung += Double.random(in: 0 ... 1) < 0.4 ? 2 : 1 // congestion: drop
            } else {
                rung -= 1 // recovering: one rung better
            }
            lowResNextAt = now + Self.meanInterval(s.frequency) * Double.random(in: 0.5 ... 1.5)
        }
        rung = min(max(rung, lo), hi)
        lowResRung = rung
        return ladder[rung]
    }

    /// Sent as if the call had turned the resolution down to `height` lines: scaled down, really
    /// JPEG-encoded at the quality of that rung (or `quality`), deblocked, scaled up bilinearly.
    static func lowResolution(_ img: CIImage, _ r: CGRect, height: Double, strength s: Double, quality: Double? = nil) -> CIImage {
        CallCodec.degrade(img, r, height: height, quality: quality ?? max(CallCodec.quality(height: height) - 0.02 * s, 0.05))
    }

    // MARK: Bad signal

    /// Burst of a bad connection: stutter (hang on an earlier picture, slip, tear), then blocks,
    /// then clean again. `strength` scales how heavy the blocks get and how long it hangs.
    private func badSignal(_ img: CIImage, _ r: CGRect, event e: Event, strength s: Double, now: Double) -> CIImage {
        let q = min(max((now - e.start) / e.duration, 0), 1)
        let step = UInt64((now - e.start) * 10)
        var rng = SplitMix64(seed: e.seed ^ (step &* 0x9E37_79B9_7F4A_7C15))
        // Stutter all along, blocks in the middle.
        let blocks = FreezeTransitionRenderer.smoothstep(0.25, 0.45, q) * (1 - FreezeTransitionRenderer.smoothstep(0.8, 1, q))
        var out = img
        let roll = rng.unit()
        if roll < 0.3 + 0.2 * s, let hold = stutterHold {
            out = CIImage(cgImage: hold.image)
        } else if roll < 0.45 + 0.2 * s {
            out = FreezeTransitionRenderer.slip(out, r, dy: r.height * (0.02 + 0.1 * rng.unit()) * (rng.unit() < 0.5 ? 1 : -1))
        } else if roll < 0.6 + 0.2 * s, let hold = stutterHold {
            out = FreezeTransitionRenderer.tear(new: out, old: CIImage(cgImage: hold.image), r, at: r.height * (0.2 + 0.6 * rng.unit()))
        }
        if blocks > 0.01 {
            let block = max(r.width / (70 - 40 * s), 4)
            out = FreezeTransitionRenderer.macroblocks(out, r, amount: blocks * (0.3 + 0.7 * s), block: block, rng: &rng)
        }
        // Hold on to a picture of this step for later hangs (the last sent one).
        if stutterHold?.step != step, let prev = previous, rng.unit() < 0.6 { stutterHold = (step, prev.image) }
        return out.cropped(to: r)
    }

    // MARK: VHS

    /// Old video tape: pale, chroma smeared sideways (luminance stays sharp), slight RGB split,
    /// noise, scanlines, a noisy head-switching band at the bottom; bursts add a tracking band
    /// running up and a slight vertical jitter.
    static func vhs(_ img: CIImage, _ r: CGRect, strength s: Double, burst: Double, time: Double, seed: UInt64) -> CIImage {
        let w = r.width, h = r.height
        var rng = SplitMix64(seed: seed)
        var out = img.applyingFilter("CIColorControls", parameters: [
            kCIInputSaturationKey: 1 - 0.4 * s, kCIInputContrastKey: 1 - 0.1 * s, kCIInputBrightnessKey: 0.03 * s,
        ])
        // Chroma smear: colours from a sideways-blurred copy, luminance from the sharp picture.
        let smear = (4 + 14 * s) * w / 1920
        let blurred = out.clampedToExtent().applyingFilter("CIMotionBlur", parameters: [kCIInputRadiusKey: smear, kCIInputAngleKey: 0])
            .transformed(by: CGAffineTransform(translationX: smear * 0.6, y: 0)).cropped(to: r)
        out = out.applyingFilter("CILuminosityBlendMode", parameters: [kCIInputBackgroundImageKey: blurred]).cropped(to: r)
        out = FreezeTransitionRenderer.rgbSplit(out, r, dx: w * 0.0015 * (0.5 + s), dy: 0)
        // Burst: vertical jitter and a tracking band running up.
        if burst > 0.01 {
            out = out.clampedToExtent().transformed(by: CGAffineTransform(translationX: rng.signed() * w * 0.004 * burst,
                                                                        y: rng.signed() * h * 0.006 * burst)).cropped(to: r)
            let bh = h * (0.06 + 0.06 * s)
            let y = (time * 0.9).truncatingRemainder(dividingBy: 1) * (h + bh) - bh
            let band = CGRect(x: 0, y: y, width: w, height: bh)
            let shifted = out.clampedToExtent().transformed(by: CGAffineTransform(translationX: w * 0.03 * burst * (0.5 + rng.unit()), y: 0))
                .cropped(to: band)
            out = shifted.composited(over: out)
            let snow = FreezeTransitionRenderer.snow(r, density: 0.35, brightness: 0.85 * burst, offset: CGPoint(x: rng.unit() * 4000, y: rng.unit() * 4000),
                                                     grain: max(1, h / 360)).cropped(to: band)
            out = snow.applyingFilter("CILightenBlendMode", parameters: [kCIInputBackgroundImageKey: out]).cropped(to: r)
        }
        // Head-switching noise at the bottom edge.
        let headH = h * 0.025 * (0.5 + s)
        let head = CGRect(x: 0, y: 0, width: w, height: headH)
        let headShift = out.clampedToExtent().transformed(by: CGAffineTransform(translationX: w * (0.01 + 0.02 * rng.unit()) * (0.5 + s), y: 0))
            .cropped(to: head)
        out = headShift.composited(over: out)
        let headSnow = FreezeTransitionRenderer.snow(r, density: 0.2, brightness: 0.6, offset: CGPoint(x: rng.unit() * 4000, y: rng.unit() * 4000),
                                                     grain: max(1, h / 540)).cropped(to: head)
        out = headSnow.applyingFilter("CILightenBlendMode", parameters: [kCIInputBackgroundImageKey: out]).cropped(to: r)
        // Grain and scanlines.
        out = FreezeTransitionRenderer.noise(r, alpha: 0.05 + 0.1 * s, offset: CGPoint(x: rng.unit() * 4000, y: rng.unit() * 4000),
                                             grain: max(1, h / 720)).composited(over: out)
        out = FreezeTransitionRenderer.scanlines(r, alpha: 0.06 + 0.12 * s).composited(over: out)
        return out.cropped(to: r)
    }
}

// MARK: - Unstable connection ("Verbindung bricht ein" dauerhaft)

extension CallScript {
    /// One stretch of a connection that stays bad, starting at `h0` lines: maybe first a change
    /// of rung – another breakdown one (rarely two) rungs lower (short drops, a hang waiting for
    /// the keyframe, often slice by slice) or a partial recovery one rung higher (soft at first) –
    /// then a while at that rung with pumping quality, short drops, now and then stutter or a
    /// longer hang. The rung swings around `base` (one better, two worse), drawn towards it.
    /// `frequency` 0 … 1: how restless (stretch ≈ 8–20 s … 2–5 s, events ≈ every 1–4 s … 0.4–1.4 s).
    /// Drawn from `seed` and `index`: every stretch different, the same again for the same pair.
    static func unstable(seed: UInt64, index: Int, strength s: Double, frequency f: Double, from h0: Double, base: Double) -> CallScript {
        var rng = SplitMix64(seed: seed ^ 0x0D5A_B1E0_0000_0001 ^ (UInt64(index + 1) &* 0x9E37_79B9_7F4A_7C15))
        var c = CallScript(seed: seed ^ UInt64(index + 1) &* 0xBF58_476D_1CE4_E5B9)
        let s = min(max(s, 0), 1), f = min(max(f, 0), 1)
        let k = tempo(&rng), fr = frame
        let ladder = CallCodec.ladder
        func rung(_ h: Double) -> Int { ladder.indices.min { abs(ladder[$0] - h) < abs(ladder[$1] - h) } ?? 4 }
        func q(_ h: Double) -> Double { CallCodec.quality(height: h) - 0.02 * s }
        let b = rung(base)
        let better = max(b - 1, 0), worse = min(b + 2, ladder.count - 1)
        var r = min(max(rung(min(h0, 1080)), better), worse)
        // A rung of the ladder outside the band (strength changed): move one towards it.
        if rung(min(h0, 1080)) < better { r = min(rung(min(h0, 1080)) + 1, worse) }
        var t = 0.0
        c.steps.append(Step(at: 0, height: ladder[r], quality: q(ladder[r])))
        // 1. Change of rung (not in the first stretch: that one follows the breakdown).
        if index > 0, rng.unit() < 0.55 + 0.3 * f {
            let downChance = r < b ? 0.8 : (r > b ? 0.3 : 0.55)
            if (rng.unit() < downChance || r <= better), r < worse {
                // Another breakdown: a few drops, the hang, the keyframe lower.
                t = (0.2 + 0.4 * rng.unit()) * k
                for _ in 0 ..< 1 + Int(rng.unit() * (2 + 2 * s)) {
                    let len = Double(2 + Int(rng.unit() * 4)) * fr
                    c.hangs.append(t ... t + len)
                    t += len + Double(4 + Int(rng.unit() * 10)) * fr * k
                }
                let long = Double(12 + Int(rng.unit() * 14 + 12 * s)) * fr
                c.hangs.append(t ... t + long)
                t += long
                r = min(r + (rng.unit() < 0.2 + 0.2 * s && r + 2 <= worse ? 2 : 1), worse)
                let h = ladder[r]
                c.steps.append(Step(at: t, height: h, quality: q(h) - 0.06))
                if rng.unit() < 0.45 + 0.3 * s {
                    c.rebuilds.append(rebuild(start: t, stageHeight: h, strength: s, frame: fr, rng: &rng))
                }
                c.steps.append(Step(at: t + (0.4 + 0.4 * rng.unit()) * k, height: h, quality: q(h)))
                t += (0.6 + 0.4 * rng.unit()) * k
            } else if r > better {
                // Partial recovery: one rung up, a little soft at first.
                t = (0.2 + 0.4 * rng.unit()) * k
                c.steps.append(Step(at: t, height: ladder[r], quality: q(ladder[r]) + 0.04))
                t += (0.4 + 0.5 * rng.unit()) * k
                r -= 1
                let h = ladder[r]
                if rng.unit() < 0.3 { c.hangs.append(t - 2 * fr ... t) }
                c.steps.append(Step(at: t, height: h, quality: q(h) - 0.07))
                c.steps.append(Step(at: t + (0.25 + 0.2 * rng.unit()) * k, height: h, quality: q(h)))
                t += (0.3 + 0.3 * rng.unit()) * k
            }
        }
        // 2. A while at this rung: pumping, drops, stutter, now and then a longer hang.
        let length = 14 * pow(3.5 / 14, f) * (0.6 + 0.8 * rng.unit()) * k
        let end = t + length
        let spacing = (1.6 - 1.1 * f) * k
        var u = t + (0.3 + 0.6 * rng.unit()) * spacing
        while u < end - 0.3 {
            let roll = rng.unit()
            if roll < 0.45 {
                c.pumps.append(u ... u + Double(5 + Int(rng.unit() * 6)) * fr)
            } else if roll < 0.8 {
                c.hangs.append(u ... u + Double(2 + Int(rng.unit() * 4)) * fr)
            } else if roll < 0.92 {
                // Stutter: 15 or 10 fps for a moment.
                let period = rng.unit() < 0.6 ? 2.0 : 3.0
                let stop = min(u + (0.4 + 0.8 * rng.unit()) * k, end - 0.1)
                var v = u
                while v < stop {
                    c.hangs.append((v + fr * 0.5) ... (v + fr * (period - 0.5)))
                    v += period * fr
                }
                u = v
            } else {
                // A longer hang (8–18 frames, longer when strong), then a keyframe at the same rung.
                let len = Double(8 + Int(rng.unit() * 8 + 4 * s)) * fr
                c.hangs.append(u ... u + len)
                c.pumps.append(u + len ... u + len + 6 * fr)
                u += len
            }
            u += (0.25 + 0.75 * rng.unit()) * spacing
        }
        c.duration = end
        return c
    }
}

// MARK: - Controller (UI state)

/// Settings of the permanent effects for the UI and the menu. Switched off at every start (only
/// strength, frequency and "schwankend" are stored). One per app: the menu commands and the window share it.
@MainActor
final class LiveEffectsController: ObservableObject {
    static let shared = LiveEffectsController()

    let processor = LiveEffectsProcessor()

    @Published var settings: LiveEffectSettings {
        didSet {
            processor.settings = settings
            for (kind, s) in settings {
                UserDefaults.standard.set(s.strength, forKey: Self.key(kind, "strength"))
                UserDefaults.standard.set(s.frequency, forKey: Self.key(kind, "frequency"))
                if kind == .lowResolution { UserDefaults.standard.set(s.fluctuating, forKey: Self.key(kind, "fluctuating")) }
                if kind == .connBreakdown { UserDefaults.standard.set(s.permanent, forKey: Self.key(kind, "permanent")) }
            }
            // Permanent breakdown ended: it still shows while the picture recovers.
            if oldValue[.connBreakdown]?.permanentOn == true, settings[.connBreakdown]?.permanentOn != true {
                watchRecovery(.connBreakdown)
            }
        }
    }

    /// Bursts started with "Jetzt auslösen" that are running now (for the notice in the preview).
    @Published private(set) var firing: Set<LiveEffectKind> = []
    private var firingToken: [LiveEffectKind: Int] = [:]

    private static func key(_ kind: LiveEffectKind, _ name: String) -> String { "liveEffect.\(kind.rawValue).\(name)" }

    private init() {
        var s: LiveEffectSettings = [:]
        for kind in LiveEffectKind.allCases {
            let d = UserDefaults.standard
            func value(_ name: String) -> Double {
                min(max(d.object(forKey: Self.key(kind, name)) as? Double ?? 0.5, 0), 1)
            }
            s[kind] = LiveEffectSetting(enabled: false, strength: value("strength"), frequency: value("frequency"),
                                        fluctuating: d.bool(forKey: Self.key(kind, "fluctuating")),
                                        permanent: kind == .connBreakdown && d.bool(forKey: Self.key(kind, "permanent")))
        }
        settings = s
        processor.settings = s
    }

    var active: [LiveEffectKind] { LiveEffectKind.allCases.filter { settings[$0]?.enabled == true } }

    /// Switched on or running right now (triggered burst): what the notice lists.
    var shown: [LiveEffectKind] { LiveEffectKind.allCases.filter { settings[$0]?.enabled == true || firing.contains($0) } }

    func binding(_ kind: LiveEffectKind) -> Binding<LiveEffectSetting> {
        Binding(get: { self.settings[kind] ?? LiveEffectSetting() }, set: { self.settings[kind] = $0 })
    }

    func toggle(_ kind: LiveEffectKind) {
        settings[kind, default: LiveEffectSetting()].enabled.toggle()
    }

    /// One burst of a "Schlechte Verbindung" effect now, also when it is not switched on.
    /// "Verbindung bricht ein" with "Dauerhaft": starts the permanent breakdown, or ends it
    /// (recovery in rungs) when it runs.
    func trigger(_ kind: LiveEffectKind) {
        if kind == .connBreakdown, settings[kind]?.permanent == true {
            toggle(kind)
            return
        }
        let duration = processor.trigger(kind)
        guard duration > 0 else { return }
        firing.insert(kind)
        let token = (firingToken[kind] ?? 0) + 1
        firingToken[kind] = token
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration + 0.15))
            guard let self, self.firingToken[kind] == token else { return }
            self.firing.remove(kind)
        }
    }

    /// Keeps `kind` in `firing` while the processor still recovers from the permanent breakdown.
    private func watchRecovery(_ kind: LiveEffectKind) {
        firing.insert(kind)
        let token = (firingToken[kind] ?? 0) + 1
        firingToken[kind] = token
        Task { @MainActor [weak self] in
            // The processor sees the change with the next frame; a recovery takes a few seconds.
            for _ in 0 ..< 240 {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, self.firingToken[kind] == token else { return }
                if !self.processor.permanentBreakdownRunning || self.settings[kind]?.permanentOn == true { break }
            }
            guard let self, self.firingToken[kind] == token else { return }
            self.firing.remove(kind)
        }
    }

    /// Everything off, running bursts end at once.
    func allOff() {
        for kind in LiveEffectKind.allCases { settings[kind, default: LiveEffectSetting()].enabled = false }
        processor.cancelAll()
        firing = []
        firingToken = [:]
    }
}

// MARK: - Views

/// Sidebar section "Effekte": per effect on/off (with shortcut), strength and frequency; the
/// group "Schlechte Verbindung" folded into a disclosure group.
struct EffectsSection: View {
    @ObservedObject var effects = LiveEffectsController.shared
    @AppStorage("liveEffect.connectionGroupExpanded") private var connectionExpanded = false

    var body: some View {
        ForEach(LiveEffectKind.classic) { kind in
            EffectRow(kind: kind)
        }
        DisclosureGroup(isExpanded: $connectionExpanded) {
            EffectRow(kind: .lowResolution)
            Divider()
            Text("Ausbrüche: Hänger auf dem aktuellen Bild, dann Artefakte, dann sauber zurück. Zufällig wiederkehrend, wenn eingeschaltet – oder einmal mit „Jetzt auslösen“.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(LiveEffectKind.connectionBursts) { kind in
                BurstEffectRow(kind: kind)
            }
        } label: {
            let on = LiveEffectKind.allCases.filter { $0.group == .connection && effects.shown.contains($0) }.count
            HStack {
                Label("Schlechte Verbindung", systemImage: "antenna.radiowaves.left.and.right.slash")
                Spacer()
                if on > 0 {
                    Text("\(on) aktiv").font(.caption.weight(.semibold)).foregroundStyle(Color(red: 1, green: 0.2, blue: 0.55))
                }
            }
        }
        HStack {
            Text("Wirkt auf das gesendete Bild (vor dem Passe-partout), für jede Quelle und auch während eines Freeze. Beim Start der App sind alle Effekte aus.")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button("Alle aus") { effects.allOff() }
                .disabled(effects.shown.isEmpty)
                .help("Alle Effekte ausschalten und laufende Ausbrüche abbrechen – ⌥⌘0")
        }
    }
}

/// On/off with shortcut; when on: description, strength, frequency (and for "Schlechte Auflösung"
/// the option "schwankend").
private struct EffectRow: View {
    let kind: LiveEffectKind
    @ObservedObject var effects = LiveEffectsController.shared

    var body: some View {
        let setting = effects.binding(kind)
        Toggle(isOn: setting.enabled) {
            HStack {
                Label(kind.label, systemImage: kind.systemImage)
                Spacer()
                Text(kind.shortcutLabel).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
        }
        .help("\(kind.summary) Umschalten mit \(kind.shortcutLabel).")
        if setting.wrappedValue.enabled {
            Text(kind.summary).font(.caption).foregroundStyle(.secondary)
            EffectSlider(title: "Stärke", value: setting.strength)
                .help(kind == .lowResolution ? "Wie weit die Auflösung heruntergeregelt ist: von etwa 720p (0 %) bis etwa 144p (100 %)." : "")
            if kind == .lowResolution {
                Toggle("Schwankend", isOn: setting.fluctuating)
                    .help("Die Auflösung wechselt in Stufen, wie bei einer adaptiven Bitrate: plötzlich schlechter, langsam wieder besser.")
                if setting.wrappedValue.fluctuating {
                    EffectSlider(title: "Häufigkeit", value: setting.frequency)
                        .help(kind.frequencyHelp)
                }
            } else {
                EffectSlider(title: "Häufigkeit", value: setting.frequency)
                    .help(kind.frequencyHelp)
            }
        }
    }
}

/// Burst effect: on/off (random bursts), "Jetzt auslösen"; folded: strength and frequency.
private struct BurstEffectRow: View {
    let kind: LiveEffectKind
    @ObservedObject var effects = LiveEffectsController.shared
    @State private var expanded = false

    var body: some View {
        let setting = effects.binding(kind)
        DisclosureGroup(isExpanded: $expanded) {
            Text(kind.summary).font(.caption).foregroundStyle(.secondary)
            EffectSlider(title: "Stärke", value: setting.strength)
                .help(kind == .connBreakdown
                    ? "Wie tief die Auflösung fällt (etwa 360p bei 0 % bis 144p bei 100 %), wie lang der Hänger ist und wie lange es schlecht bleibt."
                    : "Wie heftig und wie lang ein Ausbruch ist (0,6 s bei 0 % bis 2,5 s bei 100 %).")
            EffectSlider(title: "Häufigkeit", value: setting.frequency)
                .help(kind.frequencyHelp + " Nur wenn der Effekt eingeschaltet ist.")
        } label: {
            HStack(spacing: 6) {
                Toggle(isOn: setting.enabled) {
                    Label(kind.label, systemImage: kind.systemImage).lineLimit(1)
                }
                .help("\(kind.summary) Eingeschaltet: Ausbrüche in zufälligen Abständen.")
                Spacer(minLength: 4)
                Button {
                    effects.trigger(kind)
                } label: {
                    Image(systemName: effects.firing.contains(kind) ? "bolt.fill" : "bolt")
                }
                .buttonStyle(.borderless)
                .help("Jetzt auslösen: ein einzelner Ausbruch – \(kind.triggerLabel)")
                Text(kind.triggerLabel).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
        }
    }
}

private struct EffectSlider: View {
    let title: String
    @Binding var value: Double

    var body: some View {
        LabeledContent {
            HStack {
                Slider(value: $value, in: 0 ... 1)
                Text("\(Int((value * 100).rounded())) %")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        } label: {
            Text(title)
        }
    }
}

/// Menu "Effekte" with the shortcuts ⌥⌘1 … ⌥⌘5, ⌃⌥⌘1 … ⌃⌥⌘7 (jetzt auslösen) and ⌥⌘0
/// (work wherever the sidebar is scrolled).
struct EffectsMenuItems: View {
    @ObservedObject var effects = LiveEffectsController.shared

    var body: some View {
        ForEach(LiveEffectKind.allCases.filter { $0.shortcutKey != nil }) { kind in
            Toggle(kind.label, isOn: effects.binding(kind).enabled)
                .keyboardShortcut(KeyEquivalent(kind.shortcutKey ?? " "), modifiers: [.command, .option])
        }
        Divider()
        Section("Schlechte Verbindung – jetzt auslösen") {
            ForEach(LiveEffectKind.connectionBursts) { kind in
                Button("\(kind.label) auslösen") { effects.trigger(kind) }
                    .keyboardShortcut(KeyEquivalent(kind.triggerKey ?? " "), modifiers: [.command, .option, .control])
            }
        }
        Menu("Schlechte Verbindung – zufällig wiederkehrend") {
            ForEach(LiveEffectKind.connectionBursts) { kind in
                Toggle(kind.label, isOn: effects.binding(kind).enabled)
            }
        }
        Divider()
        Button("Alle Effekte aus") { effects.allOff() }
            .keyboardShortcut("0", modifiers: [.command, .option])
    }
}

/// Unmistakable notice on the preview while an effect is switched on (or a burst runs).
struct EffectsBanner: View {
    @ObservedObject var effects = LiveEffectsController.shared

    var body: some View {
        let active = effects.shown
        if !active.isEmpty {
            PreviewBanner(text: "EFFEKT AKTIV: " + active.map(\.label).joined(separator: ", "),
                          short: active.count == 1 ? "EFFEKT: \(active[0].label)" : "\(active.count) EFFEKTE AKTIV",
                          systemImage: "wand.and.stars", font: .headline,
                          background: Color(red: 1, green: 0.2, blue: 0.55), foreground: .white)
                .help("Diese Effekte gehen gerade mit in den Stream. Ausschalten im Bereich „Effekte“ oder mit ⌥⌘0.")
        }
    }
}
