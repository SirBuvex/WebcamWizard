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
    var id: String { rawValue }

    var label: String {
        switch self {
        case .badSignal: "Schlechter Empfang"
        case .glitch: "Glitch"
        case .vhs: "VHS / Rauschen"
        case .freezeFake: "Einfrieren-Fake"
        }
    }

    var systemImage: String {
        switch self {
        case .badSignal: "wifi.exclamationmark"
        case .glitch: "bolt.horizontal"
        case .vhs: "tv"
        case .freezeFake: "pause.rectangle"
        }
    }

    var summary: String {
        switch self {
        case .badSignal: "Ab und zu stockt das Bild, springt und zerfällt kurz in grobe Blöcke – wie eine wackelige Verbindung."
        case .glitch: "Ab und zu kurze digitale Störungen: versetzte Zeilen, verschobene Farbkanäle, Körnung."
        case .vhs: "Dauernd wie ein altes Videoband: blasse, verschmierte Farben, Rauschen, Zeilen; ab und zu Spurlage-Störungen."
        case .freezeFake: "Das Bild bleibt ab und zu kurz hängen, als wäre die Verbindung weg, und läuft dann weiter."
        }
    }

    /// Shortcut to switch it on/off: ⌥⌘1 … ⌥⌘4 (⌥⌘0: all off).
    var shortcutKey: Character {
        switch self {
        case .badSignal: "1"
        case .glitch: "2"
        case .vhs: "3"
        case .freezeFake: "4"
        }
    }

    var shortcutLabel: String { "⌥⌘\(shortcutKey)" }

    /// What "Häufigkeit" means for this effect (VHS is always on, its frequency is for the bursts).
    var frequencyHelp: String {
        switch self {
        case .vhs: "Wie oft zusätzlich Spurlage-Störungen durchs Bild laufen (selten: etwa alle 25 s, oft: alle 1–2 s)."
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
    }
    private struct State {
        var nextAt: Double
        var event: Event?
    }

    private let lock = NSLock()
    private var _settings: LiveEffectSettings = [:]
    private var states: [LiveEffectKind: State] = [:]
    /// Picture held by the fake freeze.
    private var held: CGImage?
    /// Last sent picture (for the stutter of "bad signal").
    private var previous: (time: Double, image: CGImage)?
    private var stutterHold: (step: UInt64, image: CGImage)?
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

    /// Mean pause between two bursts for a frequency 0 … 1: 25 s … 1.5 s (geometric).
    static func meanInterval(_ frequency: Double) -> Double {
        25 * pow(1.5 / 25, min(max(frequency, 0), 1))
    }

    static func burstDuration(_ kind: LiveEffectKind, strength s: Double, random u: Double) -> Double {
        let k = 0.6 + 0.8 * u
        switch kind {
        case .badSignal: return (0.8 + 2.4 * s) * k
        case .glitch: return (0.15 + 0.7 * s) * k
        case .vhs: return (0.5 + 1.5 * s) * k
        case .freezeFake: return (0.5 + 3.5 * s) * k
        }
    }

    /// One frame. `now`: monotonic seconds.
    func apply(_ image: CGImage, now: Double = ProcessInfo.processInfo.systemUptime) -> CGImage {
        lock.lock()
        defer { lock.unlock() }
        let settings = _settings
        // Burst scheduling.
        var active: [LiveEffectKind: (Event, LiveEffectSetting)] = [:]
        for kind in LiveEffectKind.allCases {
            guard let s = settings[kind], s.enabled else {
                states[kind] = nil
                continue
            }
            // Freshly switched on: the first burst comes soon, so you see that it works.
            var state = states[kind] ?? State(nextAt: now + 0.4 + 0.6 * Double.random(in: 0 ... 1), event: nil)
            if let e = state.event, now - e.start >= e.duration {
                state.event = nil
                state.nextAt = now + Self.meanInterval(s.frequency) * Double.random(in: 0.4 ... 1.6)
            }
            if state.event == nil, now >= state.nextAt {
                state.event = Event(start: now, duration: Self.burstDuration(kind, strength: s.strength, random: Double.random(in: 0 ... 1)),
                                    seed: UInt64.random(in: .min ... .max))
            }
            states[kind] = state
            if let e = state.event { active[kind] = (e, s) }
        }

        // Fake freeze wins: the picture just hangs (nothing else moves on it).
        if active[.freezeFake] != nil {
            if held == nil { held = previous?.image ?? JPEG.copy(image) ?? image }
            if let held { return held }
        } else {
            held = nil
        }

        let vhsOn = settings[.vhs]?.enabled == true
        guard vhsOn || !active.isEmpty else {
            stutterHold = nil
            remember(image, now: now, owned: false)
            return image
        }

        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        var img = CIImage(cgImage: image)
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
        return out
    }

    /// Keeps the last sent picture (a source frame that may point into a capture pool is only
    /// copied when it is needed: at the start of a fake freeze).
    private func remember(_ image: CGImage, now: Double, owned: Bool) {
        previous = owned ? (now, image) : nil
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

// MARK: - Controller (UI state)

/// Settings of the permanent effects for the UI and the menu. Switched off at every start (only
/// strength and frequency are stored). One per app: the menu commands and the window share it.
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
            }
        }
    }

    private static func key(_ kind: LiveEffectKind, _ name: String) -> String { "liveEffect.\(kind.rawValue).\(name)" }

    private init() {
        var s: LiveEffectSettings = [:]
        for kind in LiveEffectKind.allCases {
            let d = UserDefaults.standard
            func value(_ name: String) -> Double {
                min(max(d.object(forKey: Self.key(kind, name)) as? Double ?? 0.5, 0), 1)
            }
            s[kind] = LiveEffectSetting(enabled: false, strength: value("strength"), frequency: value("frequency"))
        }
        settings = s
        processor.settings = s
    }

    var active: [LiveEffectKind] { LiveEffectKind.allCases.filter { settings[$0]?.enabled == true } }

    func binding(_ kind: LiveEffectKind) -> Binding<LiveEffectSetting> {
        Binding(get: { self.settings[kind] ?? LiveEffectSetting() }, set: { self.settings[kind] = $0 })
    }

    func toggle(_ kind: LiveEffectKind) {
        settings[kind, default: LiveEffectSetting()].enabled.toggle()
    }

    func allOff() {
        for kind in LiveEffectKind.allCases { settings[kind, default: LiveEffectSetting()].enabled = false }
    }
}

// MARK: - Views

/// Sidebar section "Effekte": per effect on/off (with shortcut), strength and frequency.
struct EffectsSection: View {
    @ObservedObject var effects = LiveEffectsController.shared

    var body: some View {
        ForEach(LiveEffectKind.allCases) { kind in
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
                EffectSlider(title: "Häufigkeit", value: setting.frequency)
                    .help(kind.frequencyHelp)
            }
        }
        HStack {
            Text("Wirkt auf das gesendete Bild (vor dem Passe-partout), für jede Quelle und auch während eines Freeze. Beim Start der App sind alle Effekte aus.")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button("Alle aus") { effects.allOff() }
                .disabled(effects.active.isEmpty)
                .help("Alle Effekte ausschalten – ⌥⌘0")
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

/// Menu "Effekte" with the shortcuts ⌥⌘1 … ⌥⌘4 and ⌥⌘0 (work wherever the sidebar is scrolled).
struct EffectsMenuItems: View {
    @ObservedObject var effects = LiveEffectsController.shared

    var body: some View {
        ForEach(LiveEffectKind.allCases) { kind in
            Toggle(kind.label, isOn: effects.binding(kind).enabled)
                .keyboardShortcut(KeyEquivalent(kind.shortcutKey), modifiers: [.command, .option])
        }
        Divider()
        Button("Alle Effekte aus") { effects.allOff() }
            .keyboardShortcut("0", modifiers: [.command, .option])
    }
}

/// Unmistakable notice on the preview while an effect is switched on.
struct EffectsBanner: View {
    @ObservedObject var effects = LiveEffectsController.shared

    var body: some View {
        let active = effects.active
        if !active.isEmpty {
            PreviewBanner(text: "EFFEKT AKTIV: " + active.map(\.label).joined(separator: ", "),
                          short: active.count == 1 ? "EFFEKT: \(active[0].label)" : "\(active.count) EFFEKTE AKTIV",
                          systemImage: "wand.and.stars", font: .headline,
                          background: Color(red: 1, green: 0.2, blue: 0.55), foreground: .white)
                .help("Diese Effekte gehen gerade mit in den Stream. Ausschalten im Bereich „Effekte“ oder mit ⌥⌘0.")
        }
    }
}
