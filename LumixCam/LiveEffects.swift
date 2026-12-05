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
    // The continuous "Verbindung bricht ein" (`connPermanent`, 1.7.4–1.7.14) is gone: "Niedrige
    // Bitrate" covers it. Its stored strength/frequency keys are simply no longer read.
    case glitch, vhs, freezeFake
    /// Continuous: the call sends at a reduced resolution (group "Schlechte Verbindung").
    case lowResolution
    /// Bursts built from the "Schlechte Verbindung" transitions (hang, artefacts, back to live).
    case connFrameDrops, connRowRebuild, connBlockRebuild, connBlurSharpen, connDatamosh, connFrozenRegions
    /// Burst "Kurzer Einbruch": drops, long hang, rungs down, a while down, recovery.
    case connBreakdown
    /// Since 1.7.8, continuous: "Extremer FPS-Drop" (few pictures a second, now and then a longer
    /// still) and "Fehlender Keyframe" (now and then the picture builds on a wrong reference).
    case fpsDrop, missingKeyframe
    /// Since 1.7.8, their bursts (⌃⌥⌘8, ⌃⌥⌘9).
    case connFpsDrop, connMissingKeyframe
    /// Since 1.7.12: continuous "Niedrige Bitrate" (⌥⌘7, encoder emulation with keyframes) and its
    /// burst "Bitrate-Einbruch" (⌃⌥⌘0).
    case lowBitrate, connBitrateDip
    var id: String { rawValue }

    enum Group { case classic, connection }

    var group: Group {
        switch self {
        case .glitch, .vhs, .freezeFake, .fpsDrop, .missingKeyframe, .lowBitrate: .classic
        default: .connection
        }
    }

    static let classic = allCases.filter { $0.group == .classic }
    /// The burst effects of the group "Schlechte Verbindung" (with "Jetzt auslösen").
    /// Order = trigger shortcut (⌃⌥⌘1 …): new bursts only at the end.
    static let connectionBursts = allCases.filter { $0.transition != nil || [.connBreakdown, .connFpsDrop, .connMissingKeyframe, .connBitrateDip].contains($0) }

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
        case .glitch: "Glitch"
        case .vhs: "VHS / Rauschen"
        case .freezeFake: "Einfrieren-Fake"
        case .lowResolution: "Schlechte Auflösung"
        case .connBreakdown: "Kurzer Einbruch"
        case .fpsDrop: "Extremer FPS-Drop"
        case .missingKeyframe: "Fehlender Keyframe"
        case .connFpsDrop: "Kurzer FPS-Drop"
        case .connMissingKeyframe: "Kurz kein Keyframe"
        case .lowBitrate: "Niedrige Bitrate"
        case .connBitrateDip: "Bitrate-Einbruch"
        default: transition?.label ?? rawValue
        }
    }

    var systemImage: String {
        switch self {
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
        case .fpsDrop: "tortoise"
        case .missingKeyframe: "key.slash"
        case .connFpsDrop: "tortoise.fill"
        case .connMissingKeyframe: "photo.badge.exclamationmark"
        case .lowBitrate: "gauge.with.dots.needle.33percent"
        case .connBitrateDip: "gauge.with.dots.needle.0percent"
        }
    }

    var summary: String {
        switch self {
        case .glitch: "Ab und zu kurze digitale Störungen: versetzte Zeilen, verschobene Farbkanäle, Körnung."
        case .vhs: "Dauernd wie ein altes Videoband: blasse, verschmierte Farben, Rauschen, Zeilen; ab und zu Spurlage-Störungen."
        case .freezeFake: "Das Bild bleibt ab und zu kurz hängen, als wäre die Verbindung weg, und läuft dann weiter."
        case .lowResolution: "Dauernd so, als hätte der Call die Auflösung heruntergeregelt: echte JPEG-Kompression auf dem verkleinerten Bild (Blöcke, Ringe an Kanten, Farbbluten, Stufen in Verläufen), ab und zu ein kurzer Hänger, bei viel Stärke stockender. Beim Einschalten bricht die Verbindung erst ein, beim Ausschalten erholt sie sich in Stufen. Schwankend: wechselt in Stufen wie eine adaptive Bitrate."
        case .connFrameDrops: "Das Bild hängt kurz, dann läuft es stockend weiter (fehlende und doppelte Bilder), bis es sich fängt."
        case .connRowRebuild: "Das Bild hängt, dann baut sich das aktuelle ruckweise von oben nach unten neu auf."
        case .connBlockRebuild: "Das Bild hängt, dann kommt das aktuelle Bild Slice für Slice zurück (Makroblock-Zeilen, einzelne verspätet), erst komprimiert, dann scharf."
        case .connBreakdown: "Ein ganzer Einbruch: einige kurze Framedrops, ein längerer Hänger, dann wird das Bild in Stufen kleiner und artefaktreicher, bleibt eine Weile schlecht und erholt sich in Stufen. Jedes Mal anders."
        case .connBlurSharpen: "Das Bild hängt, dann kommt es grob und matschig zurück und wird in wenigen Stufen wieder scharf."
        case .connDatamosh: "Das Bild hängt, dann verschmiert die Bewegung die Pixel des hängenden Bilds, bis ein sauberes Bild alles ersetzt."
        case .connFrozenRegions: "Das Bild hängt, dann läuft es weiter – nur einige Rechtecke bleiben noch stehen und lösen sich nacheinander."
        case .fpsDrop: "Dauernd nur wenige Bilder pro Sekunde, unregelmäßig (15 fps bei 0 % bis 3 fps bei 100 %), und zwischendurch zufällig längere Pausen, in denen das Bild steht. Die Auflösung bleibt voll."
        case .missingKeyframe: "Solange er an ist, wird jeder Keyframe übersprungen, sonst läuft alles weiter: Bewegung und Änderungen des Livebilds bauen fortlaufend auf einem falschen Bild (grau oder ein älteres) auf – graue und verschmierte Flächen, Geisterkanten, wo sich etwas bewegt; der Fehler wächst immer weiter. Ausschalten: der nächste Keyframe kommt, das Bild ist schlagartig sauber."
        case .connFpsDrop: "Das Bild steht kurz, dann kommen nur noch wenige Bilder pro Sekunde (manchmal noch eine Pause), bis die Bildrate sich fängt. Dauerhaft: „Extremer FPS-Drop“ (\(LiveEffectKind.fpsDrop.shortcutLabel))."
        case .connMissingKeyframe: "Ein oder mehrere Keyframes fehlen (Einstellung „Übersprungene Keyframes“), sonst läuft alles weiter: Bewegung und Änderungen des Livebilds malen auf einem grauen oder alten Bild, bis der nächste ankommende Keyframe alles schlagartig sauber macht. Dauerhaft: „Fehlender Keyframe“ (\(LiveEffectKind.missingKeyframe.shortcutLabel))."
        case .lowBitrate: "Wie ein Videocall mit zu wenig Bitrate – kein Datamosh, die Keyframes kommen: Makroblöcke, verwaschene Flächen, Schlieren hinter Bewegungen, nach jedem Keyframe (alle 2–3 s) erst gröber, dann wieder schärfer. Bei sehr wenig Bitrate schickt der Encoder auch ein kleineres Bild. Schwankend: die Bitrate wandert und bricht ab und zu kurz ein."
        case .connBitrateDip: "Die Bitrate bricht kurz stark ein (Makroblöcke, Schlieren, verwaschene Flächen), bleibt eine Weile unten und erholt sich dann – das Bild wird Block für Block wieder scharf. Dauerhaft: „Niedrige Bitrate“ (\(LiveEffectKind.lowBitrate.shortcutLabel))."
        }
    }

    /// Shortcut to switch it on/off: ⌥⌘1 … ⌥⌘7 (⌥⌘0: all off). The bursts have none (they have a trigger).
    var shortcutKey: Character? {
        switch self {
        case .glitch: "1"
        case .vhs: "2"
        case .freezeFake: "3"
        case .lowResolution: "4"
        case .fpsDrop: "5"
        case .missingKeyframe: "6"
        case .lowBitrate: "7"
        default: nil
        }
    }

    var shortcutLabel: String { shortcutKey.map { "⌥⌘\($0)" } ?? "" }

    /// Shortcut "Jetzt auslösen" of a burst: ⌃⌥⌘1 … ⌃⌥⌘9, ⌃⌥⌘0 ("Kurzer Einbruch" is the 7th,
    /// the FPS drop the 8th, the missing keyframe the 9th, the bitrate dip the 10th on 0).
    var triggerKey: Character? {
        Self.connectionBursts.firstIndex(of: self).flatMap { $0 < 10 ? Character(String(($0 + 1) % 10)) : nil }
    }

    var triggerLabel: String { triggerKey.map { "⌃⌥⌘\($0)" } ?? "" }

    /// What "Stärke" means for this effect (tooltip of its slider).
    var strengthHelp: String {
        switch self {
        case .lowResolution: "Wie weit die Auflösung heruntergeregelt ist: von etwa 720p (0 %) bis etwa 144p (100 %)."
        case .connBreakdown: "Wie tief die Auflösung fällt (etwa 360p bei 0 % bis 144p bei 100 %), wie lang der Hänger ist und wie lange es schlecht bleibt."
        case .fpsDrop: "Wie wenige Bilder pro Sekunde ankommen (etwa 15 fps bei 0 % bis 3 fps bei 100 %) und wie lang die Pausen sind (etwa 0,6 s bis 3 s)."
        case .missingKeyframe: "Wie niedrig die Bitrate ist: stärker heißt gröbere Korrekturen – das falsche Bild bleibt länger stehen und verschmiert mehr. Wirkt sofort, auch während der Effekt läuft."
        case .connFpsDrop: "Wie lang der Ausbruch ist (etwa 2 s bei 0 % bis 6 s bei 100 %), wie wenige Bilder pro Sekunde kommen und wie lang die Pause am Anfang ist."
        case .connMissingKeyframe: "Keyframe-Abstand (etwa 0,8 s bei 0 % bis 3,5 s bei 100 %; der Ausbruch dauert so viele Abstände, wie Keyframes übersprungen werden) und wie niedrig die Bitrate ist (stärker: das falsche Bild bleibt länger stehen)."
        case .lowBitrate: "Bitrate: 3 Mbit/s bis 50 kbit/s, logarithmisch. Wirkt sofort und gleitend, auch während der Effekt läuft."
        case .connBitrateDip: "Wie tief die Bitrate fällt (etwa 400 kbit/s bei 0 % bis 40 kbit/s bei 100 %) und wie lang der Einbruch ist (etwa 2,5 s bis 6 s)."
        case .connDatamosh: "Wie heftig und wie lang ein Ausbruch ist (0,6 s bei 0 % bis 2,5 s bei 100 %). Außer bei „Farbschlieren“ bestimmt die Mosh-Dauer der Datamosh-Optionen die Länge; die Stärke senkt zusätzlich die Bitrate."
        default: group == .connection ? "Wie heftig und wie lang ein Ausbruch ist (0,6 s bei 0 % bis 2,5 s bei 100 %)." : "Wie stark der Effekt ist."
        }
    }

    /// Has a "Häufigkeit" slider (the continuous missing keyframe skips every keyframe: none).
    var hasFrequency: Bool { self != .missingKeyframe }

    /// What "Häufigkeit" means for this effect (VHS is always on, its frequency is for the bursts).
    var frequencyHelp: String {
        switch self {
        case .vhs: "Wie oft zusätzlich Spurlage-Störungen durchs Bild laufen (selten: etwa alle 25 s, oft: alle 1–2 s)."
        case .lowResolution: "Wie oft die Auflösung wechselt (selten: etwa alle 25 s, oft: alle 1–2 s)."
        case .fpsDrop: "Wie oft zusätzlich eine längere Pause kommt, in der das Bild steht (selten: etwa alle 20 s, oft: etwa alle 2 s)."
        case .missingKeyframe: "Ohne Wirkung: solange der Effekt an ist, fehlen alle Keyframes."
        case .lowBitrate: "Wie oft die schwankende Bitrate kurz einbricht (selten: etwa alle 20 s, oft: etwa alle 2–3 s)."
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
    /// "Schlechte Auflösung": the resolution changes in steps over time; "Niedrige Bitrate": the
    /// bitrate wanders and now and then breaks in.
    var fluctuating = false
    /// Only the burst "Kurz kein Keyframe": keyframes skipped in a row (1 … 5).
    var skippedKeyframes = 1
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
    /// "Schlechte Auflösung": current rung of the resolution ladder, next change (fluctuating),
    /// last sent picture for the reduced frame rate.
    private var lowResRung: Int?
    private var lowResNextAt = 0.0
    private var lowResHold: (slot: Int, image: CGImage)?
    /// "Kurzer Einbruch" while a burst runs.
    private var streams: [LiveEffectKind: CallStream] = [:]
    /// "Schlechte Auflösung" switched on last frame; the breakdown after switching on (intro) or the
    /// recovery after switching off; the height sent last; single drops and quality dips.
    private var lowResWasOn = false
    private var lowResRamp: (stream: CallStream, start: Double, intro: Bool)?
    private var lowResLastHeight = CallCodec.full
    private var lowResNextDrop = 0.0, lowResDropUntil = 0.0
    private var lowResNextPump = 0.0, lowResPumpUntil = 0.0
    /// "Schlechte Auflösung" (steady, after the breakdown): the encoder emulation at the rung.
    private var lowResCodec: LowBitrateCodec?
    /// "Extremer FPS-Drop" (continuous or burst): the held picture and the delivery rhythm; the
    /// seed of the burst it runs for (a new burst starts with a pause).
    private var fpsDrop: FrameRateDrop?
    private var fpsBurstSeed: UInt64?
    /// "Fehlender Keyframe" (continuous episodes and bursts) while one runs.
    private var keyframeRuns: [LiveEffectKind: KeyframeLossRun] = [:]
    /// "Fehlender Keyframe" (Dauereffekt): every keyframe skipped while it is on.
    private var keyframePermanent: KeyframeLossRun?
    /// Owned source pictures 2–4 s old as the "wrong reference" of a missing keyframe.
    private var staleReference: CGImage?
    private var staleNewer: CGImage?
    private var staleNextAt = 0.0
    /// "Niedrige Bitrate" and "Bitrate-Einbruch": the encoder emulation while one of them runs, the
    /// wandering of "schwankend", the set bitrate gliding (ln kbit/s), the climb after switching
    /// off (start, from ln kbit/s), the rate sent last.
    private var bitrateCodec: LowBitrateCodec?
    private var bitrateDrift: BitrateDrift?
    private var bitrateGlide: (value: Double, at: Double)?
    private var bitrateOutro: (start: Double, from: Double)?
    private var bitrateWasOn = false
    private var bitrateSent: Double?
    /// Seed of the continuous missing keyframe (random; fixed in tests and renders).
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

    /// A burst of "Kurzer Einbruch" runs.
    var breakdownRunning: Bool { lock.withLock { states[.connBreakdown]?.event != nil } }

    /// "Netz erholt sich" takes over: ends a running "Kurzer Einbruch" at once (no recovery of
    /// its own) and returns the height it was at (nil: none ran).
    func handOverBreakdown(now: Double = ProcessInfo.processInfo.systemUptime) -> Double? {
        lock.withLock {
            var h: Double?
            if let e = states[.connBreakdown]?.event {
                h = streams[.connBreakdown]?.script.step(at: now - e.start).height ?? CallCodec.full
            }
            // Switched on (random bursts): the next one comes after a normal pause, not at once.
            let f = _settings[.connBreakdown]?.frequency ?? 0.5
            states[.connBreakdown] = State(nextAt: now + Self.meanInterval(f) * Double.random(in: 0.4 ... 1.6), event: nil)
            streams[.connBreakdown] = nil
            renderers[.connBreakdown] = nil
            pending[.connBreakdown] = nil
            return h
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
            if let e = states[kind]?.event { return e.duration }
            let strength = _settings[kind]?.strength ?? 0.5
            let seed = UInt64.random(in: .min ... .max)
            let e = Event(start: 0, duration: Self.eventDuration(kind, strength: strength, seed: seed,
                                                                 skippedKeyframes: _settings[kind]?.skippedKeyframes ?? 1),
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
            fpsDrop = nil
            fpsBurstSeed = nil
            keyframeRuns = [:]
            keyframePermanent = nil
            bitrateCodec = nil
            bitrateDrift = nil
            bitrateGlide = nil
            bitrateOutro = nil
            bitrateWasOn = false
            bitrateSent = nil
            staleReference = nil
            staleNewer = nil
            lowResWasOn = false
            lowResRamp = nil
            lowResLastHeight = CallCodec.full
            held = nil
            lowResRung = nil
            lowResHold = nil
            lowResCodec = nil
        }
    }

    /// Mean pause between two bursts for a frequency 0 … 1: 25 s … 1.5 s (geometric).
    static func meanInterval(_ frequency: Double) -> Double {
        25 * pow(1.5 / 25, min(max(frequency, 0), 1))
    }

    /// Length of a burst with this seed ("Kurzer Einbruch": its whole timeline).
    static func eventDuration(_ kind: LiveEffectKind, strength: Double, seed: UInt64,
                              datamosh: DatamoshOptions = .current, skippedKeyframes: Int = 1) -> Double {
        if kind == .connBreakdown { return breakdownScript(seed: seed, strength: strength).duration }
        var rng = SplitMix64(seed: seed ^ 0xD0_7A71_0000_0001)
        if kind == .connMissingKeyframe {
            return KeyframeLossRun.duration(strength: strength, skipped: skippedKeyframes, random: rng.unit())
        }
        let d = burstDuration(kind, strength: strength, random: rng.unit())
        // Datamosh on the codec emulation: hang + Mosh-Dauer decide the length, and the burst ends
        // with the clean keyframe (since 1.7.14; before, it could run on clean for over a second).
        if kind == .connDatamosh, datamosh.style.usesCodec {
            let hang = FreezeTransitionRenderer.connectionHang(seed: seed, strength: strength)
            return datamosh.moshLength / (0.95 - hang)
        }
        return d
    }


    /// Lowest rung of "Kurzer Einbruch": about 360 lines (0 %) … 144 lines (100 %).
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
        case .glitch: return (0.15 + 0.7 * s) * k
        case .vhs: return (0.5 + 1.5 * s) * k
        case .freezeFake: return (0.5 + 3.5 * s) * k
        case .lowResolution, .fpsDrop, .lowBitrate: return 0
        case .connBitrateDip: return (2.5 + 3.5 * min(max(s, 0), 1)) * (0.85 + 0.3 * u)
        case .missingKeyframe: return 0
        case .connMissingKeyframe: return KeyframeLossRun.duration(strength: s, skipped: 1, random: u)
        case .connFpsDrop: return (2 + 4 * min(max(s, 0), 1)) * (0.8 + 0.4 * u)
        default: return min(max((0.6 + 1.9 * min(max(s, 0), 1)) * (0.85 + 0.3 * u), 0.6), 2.5)
        }
    }

    /// One frame. `now`: monotonic seconds.
    func apply(_ image: CGImage, now: Double = ProcessInfo.processInfo.systemUptime) -> CGImage {
        lock.lock()
        defer { lock.unlock() }
        let settings = _settings
        // Burst scheduling.
        var active: [LiveEffectKind: (Event, LiveEffectSetting)] = [:]
        for kind in LiveEffectKind.allCases where ![.lowResolution, .fpsDrop, .missingKeyframe, .lowBitrate].contains(kind) {
            let s = settings[kind] ?? LiveEffectSetting()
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
                st.event = Event(start: now, duration: Self.eventDuration(kind, strength: s.strength, seed: seed,
                                                                          skippedKeyframes: s.skippedKeyframes),
                                 seed: seed, strength: s.strength)
            }
            states[kind] = st
            if let e = st.event { active[kind] = (e, s) }
        }

        keyframeRuns = keyframeRuns.filter { active[$0.key] != nil }

        // Fake freeze wins: the picture just hangs (nothing else moves on it).
        if active[.freezeFake] != nil {
            if held == nil { held = previous?.image ?? JPEG.copy(image) ?? image }
            if let held { return held }
        } else {
            held = nil
        }

        // "Fehlender Keyframe": keep an older source picture (2–4 s) as a possible wrong reference
        // (one copy every 2 s).
        if now >= staleNextAt || now < staleNextAt - 2.5 {
            staleReference = staleNewer
            staleNewer = JPEG.copy(image)
            staleNextAt = now + 2
        }
        // Dauereffekt: from switching on, every keyframe is skipped; off: the next one cleans at once.
        if let k = settings[.missingKeyframe], k.enabled {
            if keyframePermanent == nil {
                keyframePermanent = KeyframeLossRun(seed: seedSource(), strength: k.strength, duration: .infinity, hang: 0,
                                                    stale: staleReference.map { CIImage(cgImage: $0) })
            }
            keyframePermanent?.strength = k.strength
        } else {
            keyframePermanent = nil
        }

        // "Extremer FPS-Drop": between two deliveries the last sent picture stays (also in a pause).
        let fpsOn = settings[.fpsDrop]?.enabled == true
        let fpsBurst = active[.connFpsDrop]?.0
        var fpsDeliver = false
        if fpsOn || fpsBurst != nil {
            if fpsDrop == nil { fpsDrop = FrameRateDrop(seed: UInt64.random(in: .min ... .max)) }
            if let fb = fpsBurst, fpsBurstSeed != fb.seed {
                fpsBurstSeed = fb.seed
                fpsDrop?.nextPause = now // a burst starts with a pause
            }
            if let hold = fpsDrop?.held(now: now, width: image.width, height: image.height) { return hold }
            fpsDeliver = true
        } else {
            fpsDrop = nil
            fpsBurstSeed = nil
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
            lowResCodec = nil
        }
        let kbps = bitrate(settings[.lowBitrate] ?? LiveEffectSetting(), dip: active[.connBitrateDip]?.0, now: now)
        guard vhsOn || lowRes != nil || lowResRamp != nil || keyframePermanent != nil || kbps != nil || !active.isEmpty else {
            if fpsDeliver, let copy = JPEG.copy(image) {
                deliverFps(copy, now: now, settings: settings, burst: fpsBurst)
                remember(copy, now: now, owned: true)
                return copy
            }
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
        // "Fehlender Keyframe": motion and residue on the wrong reference until the next keyframe.
        // (The continuous run has no hang and no keyframe: any elapsed time ≥ 0 means "running".)
        if let run = keyframePermanent { img = run.frame(img, rect, elapsed: 1) }
        for kind in [LiveEffectKind.connMissingKeyframe] {
            guard let (e, _) = active[kind] else { continue }
            let run: KeyframeLossRun
            if let existing = keyframeRuns[kind], existing.seed == e.seed {
                run = existing
            } else {
                run = KeyframeLossRun(seed: e.seed, strength: e.strength, duration: e.duration,
                                      hang: 0,
                                      stale: staleReference.map { CIImage(cgImage: $0) })
                keyframeRuns[kind] = run
            }
            img = run.frame(img, rect, elapsed: max(now - e.start, 0))
        }
        if lowRes == nil || lowResRamp != nil { lowResCodec = nil }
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
            // Since 1.7.13 on the encoder emulation (was: JPEG per frame): fixed height of the rung,
            // the bitrate a call sends there; it flickers a little and dips with the pumps. The
            // reduced frame rate gets the bits of 30 fps (the codec counts per frame).
            let fps = Self.lowResFrameRate(strength: lowRes.strength)
            let kbps = LowBitrateCodec.kbps(height: h) * (1 - 0.2 * lowRes.strength) * (30 / fps)
                * Double.random(in: 0.92 ... 1.08) * (now < lowResPumpUntil ? 0.55 : 1)
            if lowResCodec?.rect != rect { lowResCodec = LowBitrateCodec(rect: rect, seed: seedSource()) }
            if let codec = lowResCodec { img = codec.frame(img, kbps: kbps, now: now, height: Int(h.rounded())) }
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
        if let (e, s) = active[.glitch] {
            let q = min(max((now - e.start) / e.duration, 0), 1)
            let step = UInt64((now - e.start) * 15)
            var rng = SplitMix64(seed: e.seed ^ (step &* 0xD6E8_FEB8_6659_FD93))
            let env = (0.35 + 0.65 * s.strength) * pow(sin(.pi * q), 0.5) * (0.7 + 0.3 * rng.unit())
            img = FreezeTransitionRenderer.glitchLayer(img, other: img, rect, env: env, rng: &rng)
        }
        // "Niedrige Bitrate" / "Bitrate-Einbruch": the call's encoder comes last.
        if let kbps {
            if bitrateCodec?.rect != rect { bitrateCodec = LowBitrateCodec(rect: rect, seed: seedSource()) }
            if let codec = bitrateCodec { img = codec.frame(img, kbps: kbps, now: now) }
        }
        guard let out = context.createCGImage(img.cropped(to: rect), from: rect, format: .BGRA8, colorSpace: colorSpace) else {
            return image
        }
        remember(out, now: now, owned: true)
        if let lowResSlot { lowResHold = (lowResSlot, out) } else { lowResHold = nil }
        if fpsDeliver { deliverFps(out, now: now, settings: settings, burst: fpsBurst) }
        return out
    }

    /// "Extremer FPS-Drop": `image` went out now; when the next one comes. A burst: a little
    /// fewer pictures than the continuous effect at the same strength, a pause at its start and
    /// maybe one more, the rate recovers in its last quarter.
    private func deliverFps(_ image: CGImage, now: Double, settings: LiveEffectSettings, burst: Event?) {
        if let b = burst {
            let q = min(max((now - b.start) / b.duration, 0), 1)
            let low = FrameRateDrop.frameRate(strength: b.strength) * 0.9
            let fps = low + (30 - low) * FreezeTransitionRenderer.smoothstep(0.75, 1, q)
            fpsDrop?.deliver(image, now: now, fps: fps, pauseEvery: q < 0.6 ? b.duration * 0.55 : nil,
                             pauseLength: 0.4 + 1.4 * b.strength, maxGap: b.start + b.duration - now)
        } else {
            let s = settings[.fpsDrop] ?? LiveEffectSetting()
            fpsDrop?.deliver(image, now: now, fps: FrameRateDrop.frameRate(strength: s.strength),
                             pauseEvery: FrameRateDrop.pauseInterval(frequency: s.frequency),
                             pauseLength: FrameRateDrop.pauseLength(strength: s.strength))
        }
    }

    /// Bitrate the encoder emulation runs at now (kbit/s), nil: it is off. Continuous: the slider
    /// glides (log scale, time constant 0.35 s), "schwankend" wanders around it; switched off: the
    /// rate climbs to 3 Mbit/s in 1.2 s, then the picture is clean. A burst pulls it down further.
    private func bitrate(_ s: LiveEffectSetting, dip: Event?, now: Double) -> Double? {
        var kbps: Double?
        if s.enabled {
            let target = log(LowBitrateCodec.kbps(strength: s.strength))
            var g = bitrateGlide ?? (target, now)
            let dt = min(max(now - g.at, 0), 0.25)
            g.value += (target - g.value) * (1 - exp(-dt / 0.35))
            g.at = now
            bitrateGlide = g
            var k = exp(g.value)
            if s.fluctuating {
                if bitrateDrift == nil { bitrateDrift = BitrateDrift(seed: seedSource()) }
                k *= bitrateDrift?.factor(frequency: s.frequency, now: now) ?? 1
            } else {
                bitrateDrift = nil
            }
            kbps = k
            bitrateOutro = nil
        } else if bitrateWasOn, let last = bitrateSent {
            bitrateOutro = (now, log(last))
        }
        bitrateWasOn = s.enabled
        if !s.enabled {
            bitrateGlide = nil
            bitrateDrift = nil
            if let o = bitrateOutro {
                let u = (now - o.start) / 1.2
                if u >= 1 { bitrateOutro = nil } else { kbps = exp(o.from + (log(LowBitrateCodec.maxKbps) - o.from) * u * u) }
            }
        }
        if let e = dip {
            let d = LowBitrateCodec.dipKbps(t: max(now - e.start, 0), duration: e.duration, strength: e.strength,
                                            from: kbps ?? LowBitrateCodec.maxKbps, seed: e.seed)
            kbps = min(kbps ?? .infinity, d)
        }
        if kbps == nil { bitrateCodec = nil }
        bitrateSent = kbps
        return kbps
    }

    /// Bitrate sent last (kbit/s, nil: off); for tests and renders.
    var currentBitrate: Double? { lock.withLock { bitrateSent } }

    /// The last frame of the bitrate emulation was a keyframe; for tests and renders.
    var debugKeyframe: Bool { lock.withLock { bitrateCodec?.lastWasKeyframe ?? false } }

    /// "Extremer FPS-Drop" is in a longer pause now; for tests and renders.
    func fpsPausing(now: Double) -> Bool { lock.withLock { fpsDrop?.pausing(now: now) ?? false } }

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
                if kind == .lowResolution || kind == .lowBitrate { UserDefaults.standard.set(s.fluctuating, forKey: Self.key(kind, "fluctuating")) }
                if kind == .connMissingKeyframe { UserDefaults.standard.set(s.skippedKeyframes, forKey: Self.key(kind, "skippedKeyframes")) }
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
                                        skippedKeyframes: min(max(d.object(forKey: Self.key(kind, "skippedKeyframes")) as? Int ?? 1,
                                                                  KeyframeLossRun.skippedRange.lowerBound), KeyframeLossRun.skippedRange.upperBound))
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
    func trigger(_ kind: LiveEffectKind) {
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

    /// Freeze → Live with "Netz erholt sich" while a "Kurzer Einbruch" runs: ends it without its
    /// own recovery – the transition recovers from its height instead and lasts `duration` (it
    /// stays in the notice that long). Returns the height (lines), nil when nothing ran.
    func handOverBreakdown(duration: Double) -> Double? {
        guard processor.breakdownRunning else { return nil }
        // The burst ends (random bursts, if switched on, stay on).
        let h = processor.handOverBreakdown() ?? CallCodec.full
        let kind = LiveEffectKind.connBreakdown
        let token = (firingToken[kind] ?? 0) + 1
        firingToken[kind] = token
        firing.insert(kind)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration + 0.1))
            guard let self, self.firingToken[kind] == token else { return }
            self.firing.remove(kind)
        }
        return h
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
                    Text("\(on) aktiv").font(.caption.weight(.semibold)).foregroundStyle(LiveTint.effect)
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
                .help(kind.strengthHelp)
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

/// Menu "Effekte" with the shortcuts ⌥⌘1 … ⌥⌘7, ⌃⌥⌘1 … ⌃⌥⌘0 (jetzt auslösen) and ⌥⌘0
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
                          background: LiveTint.effect, foreground: .white)
                .help("Diese Effekte gehen gerade mit in den Stream. Ausschalten im Bereich „Effekte“ oder mit ⌥⌘0.")
        }
    }
}
