import AppKit
import LumixPTP
import SwiftUI

// MARK: - Scale model

/// Raw camera values plus the values the camera currently accepts (empty = locked by the mode dial).
struct WheelData: Equatable {
    var current: UInt32
    var allowed: [UInt32]
}

/// Which way a wheel has to be turned to make its value larger. Positions on a drum grow to
/// the right; dragging the drum to the right brings lower positions (values further left)
/// under the marker.
///
/// This single definition drives the arrow keys, VoiceOver increment/decrement and the roll
/// direction of the number in the loupe: a move in the "increase" direction rolls the new
/// value in from below, a move in the "decrease" direction rolls it in from above. Positions
/// without a number (ISO "AUTO", "AWB") follow the same rule by where they sit on the drum.
enum WheelIncrease {
    /// Larger values sit LEFT of the marker: dragging the drum to the right / ← key increases.
    case towardsLeft
    /// Larger values sit RIGHT of the marker: dragging the drum to the left / → key increases.
    case towardsRight

    /// Position change (in ticks) that makes the value larger.
    var positionStep: Int { self == .towardsLeft ? -1 : 1 }

    /// Rank that grows with the value: compare ranks to know whether a move increased it.
    func rank(ofPosition position: Int) -> Int { position * positionStep }
}

/// Maps raw Panasonic values to positions in thirds of a stop on a shared grid, so one
/// third has the same width on every wheel.
///
/// Orientation (screen x grows with position):
/// - shutter: longer exposure to the LEFT
/// - aperture: wider opening (smaller f-number) to the RIGHT
/// - ISO: higher to the LEFT
/// Neighbouring wheels are labelled in opposite directions (left = brighter on shutter and ISO,
/// right = brighter on aperture), so a grip between two neighbours turns both the same way and
/// exposure stays equal. The bottom grip links ISO with the shutter wheel at the top, which run
/// the same way, so it turns them in opposite directions.
enum ExposureScale {
    struct Tick: Equatable {
        let raw: UInt32
        let position: Int
        let label: String
        let isFullStop: Bool
    }

    static func seconds(shutterRaw raw: UInt32) -> Double? {
        if raw == 0 || raw == 0xFFFF_FFFF { return nil }
        if raw & 0x8000_0000 != 0 { return Double(raw & 0x7FFF_FFFF) / 1000 }
        return 1000 / Double(raw)
    }

    static func fNumber(apertureRaw raw: UInt32) -> Double? { raw == 0 ? nil : Double(raw) / 10 }

    /// ISO values with flag 0x10000000 are extended ISO (e.g. "L.50"); values ≥ 0xF0000000 are Auto modes.
    static func iso(raw: UInt32) -> Double? {
        if raw >= 0xF000_0000 { return nil }
        let v = raw & 0x0FFF_FFFF
        return v == 0 ? nil : Double(v)
    }

    static func position(_ setting: LumixSetting, raw: UInt32) -> Int? {
        switch setting {
        case .shutter: return seconds(shutterRaw: raw).map { Int((-3 * log2($0)).rounded()) }
        case .aperture: return fNumber(apertureRaw: raw).map { Int((-6 * log2($0)).rounded()) }
        case .iso: return iso(raw: raw).map { Int((-3 * log2($0 / 100)).rounded()) }
        default: return nil
        }
    }

    /// Shutter as angle at `fps`: t × fps × 360°.
    static func angleLabel(shutterRaw raw: UInt32, fps: Double) -> String {
        guard let t = seconds(shutterRaw: raw) else { return "B" }
        let angle = t * fps * 360
        return angle >= 10 ? "\(Int(angle.rounded()))°" : String(format: "%.1f°", angle)
    }

    static func label(_ setting: LumixSetting, raw: UInt32, angleFPS: Double?) -> String {
        if setting == .shutter, let fps = angleFPS { return angleLabel(shutterRaw: raw, fps: fps) }
        return label(setting, raw: raw)
    }

    static func label(_ setting: LumixSetting, raw: UInt32) -> String {
        switch setting {
        case .shutter:
            guard let t = seconds(shutterRaw: raw) else { return "B" }
            if t >= 1 { return t == t.rounded() ? "\(Int(t))\"" : String(format: "%.1f\"", t) }
            if raw & 0x8000_0000 != 0 { return String(format: "%.1f\"", t) }
            return "\(Int((1 / t).rounded()))"
        case .aperture:
            guard let n = fNumber(apertureRaw: raw) else { return "–" }
            return n >= 10 || n == n.rounded() ? "\(Int(n.rounded()))" : String(format: "%.1f", n)
        case .iso:
            guard let v = iso(raw: raw) else { return "AUTO" }
            return raw & 0x1000_0000 != 0 ? "L.\(Int(v))" : "\(Int(v))"
        default:
            return setting.format(raw)
        }
    }

    /// Splits a label into the number (animated) and a unit suffix (kept still), e.g. `1.6"` → ("1.6", "\"").
    static func split(_ label: String) -> (number: String, suffix: String) {
        for unit in ["\"", "K", "°"] where label.hasSuffix(unit) && label.count > 1 {
            return (String(label.dropLast()), unit)
        }
        return (label, "")
    }

    /// Side of each exposure wheel that holds the larger values (see `WheelIncrease`).
    /// Derived from `position(_:raw:)`: positions grow to the right and are −3·log2(t),
    /// −6·log2(N) and −3·log2(ISO/100), so the larger value always sits further LEFT.
    /// - shutter (time and angle): longer exposure / larger angle to the left. In time mode
    ///   that means 1/500 → 1/250 counts as "increase" (longer time) although the shown
    ///   denominator gets smaller; 1/250 → 1/500 counts as "decrease".
    /// - aperture: larger f-number to the left.
    /// - ISO: higher ISO to the left; AUTO sits right of the lowest ISO, so moving onto AUTO
    ///   is a "decrease" (like 800 → 320) and leaving it towards 320 an "increase".
    static func increase(_ setting: LumixSetting) -> WheelIncrease {
        switch setting {
        case .shutter, .shutterAngle, .aperture, .iso: return .towardsLeft
        default: return .towardsRight
        }
    }

    static let isoAuto: UInt32 = 0xFFFF_FFFF

    static func isAutoISO(_ raw: UInt32) -> Bool { raw >= 0xF000_0000 }

    static func ticks(_ setting: LumixSetting, allowed: [UInt32], angleFPS: Double? = nil) -> [Tick] {
        var seen = Set<Int>()
        var result = allowed.compactMap { raw -> Tick? in
            guard let p = position(setting, raw: raw), seen.insert(p).inserted else { return nil }
            return Tick(raw: raw, position: p, label: label(setting, raw: raw, angleFPS: angleFPS), isFullStop: p % 3 == 0)
        }
        .sorted { $0.position < $1.position }
        // ISO Auto sits at the low-ISO end of the scale, after a gap (like AWB on the white balance wheel).
        if setting == .iso, let auto = allowed.first(where: isAutoISO), let end = result.last?.position {
            result.append(Tick(raw: auto, position: end + 3, label: "AUTO", isFullStop: true))
        }
        return result
    }

    /// Exposure time of a shutter angle (raw in 1/100 degree) at `fps`.
    static func seconds(angleRaw raw: UInt32, fps: Double) -> Double? {
        raw == 0 || fps <= 0 ? nil : Double(raw) / 100 / 360 / fps
    }

    /// Ticks for the camera's shutter angles, placed on the shared thirds grid via the
    /// exposure time they give at `fps`. Angles are sparse, so every one gets a label.
    static func angleTicks(allowed: [UInt32], fps: Double) -> [Tick] {
        var seen = Set<Int>()
        let raw = allowed.compactMap { raw -> (UInt32, Int)? in
            guard let t = seconds(angleRaw: raw, fps: fps) else { return nil }
            let p = Int((-3 * log2(t)).rounded())
            guard seen.insert(p).inserted else { return nil }
            return (raw, p)
        }
        .sorted { $0.1 < $1.1 }
        // Angles are unevenly spaced. Labels are fixed up front (at most one per stop, preferring
        // the 180° family) so the drum does not re-decide per frame which label fits – that made
        // the numbers jump back and forth while turning.
        let preferred: Set<UInt32> = [36000, 35700, 35500, 18000, 9000, 4500, 2300, 1100]
        var labelled = Set<Int>()
        var lastLabel: Int?
        for (value, p) in raw where preferred.contains(value) && lastLabel.map({ p - $0 >= 3 }) ?? true {
            labelled.insert(p); lastLabel = p
        }
        for (_, p) in raw where !labelled.contains(where: { abs($0 - p) < 3 }) {
            labelled.insert(p)
        }
        return raw.map { value, p in
            Tick(raw: value, position: p, label: LumixSetting.shutterAngle.format(value), isFullStop: labelled.contains(p))
        }
    }

    /// Position of `raw` on a scale, also for values without a numeric position (ISO Auto).
    static func position(of raw: UInt32, in ticks: [Tick], setting: LumixSetting) -> Int? {
        if let t = ticks.first(where: { $0.raw == raw }) { return t.position }
        if setting == .iso, isAutoISO(raw) { return ticks.first { isAutoISO($0.raw) }?.position }
        return position(setting, raw: raw)
    }

    /// EV at ISO 100 for the given settings: log2(N²/t) − log2(ISO/100).
    static func ev(shutter: UInt32, aperture: UInt32, iso isoRaw: UInt32) -> Double? {
        guard let t = seconds(shutterRaw: shutter), let n = fNumber(apertureRaw: aperture),
              let isoValue = iso(raw: isoRaw) else { return nil } // unknown with ISO Auto
        return log2(n * n / t) - log2(isoValue / 100)
    }

    /// Exposure value in thirds, e.g. "8⅔", "−⅓", "12".
    static func formatEV(_ ev: Double) -> String {
        let thirds = Int((ev * 3).rounded())
        let whole = abs(thirds) / 3, rest = abs(thirds) % 3
        let frac = ["", "⅓", "⅔"][rest]
        let number = whole == 0 && rest != 0 ? frac : "\(whole)\(frac)"
        return (thirds < 0 ? "−" : "") + number
    }
}

// MARK: - Colors

struct WheelPalette {
    let drum: Color
    let drumEdge: Color
    let tick: Color
    let label: Color
    let marker: Color
    let lockedText: Color
    let frame: Color
    let shine: Double
    let metalLight: Color
    let metalDark: Color

    static func forScheme(_ scheme: ColorScheme) -> WheelPalette {
        scheme == .dark
            ? WheelPalette(drum: Color(white: 0.16), drumEdge: Color(white: 0.04), tick: Color(white: 0.85),
                           label: Color(white: 0.95), marker: Color(red: 0.78, green: 0.84, blue: 0.12),
                           lockedText: Color(white: 0.7), frame: Color(white: 0.3), shine: 0.10,
                           metalLight: Color(white: 0.34), metalDark: Color(white: 0.82))
            : WheelPalette(drum: Color(white: 1.0), drumEdge: Color(white: 0.88), tick: Color(white: 0.3),
                           label: Color(white: 0.15), marker: Color(red: 0.36, green: 0.42, blue: 0.0),
                           lockedText: Color(white: 0.35), frame: Color(white: 0.8), shine: 0.6,
                           metalLight: Color(white: 0.8), metalDark: Color(white: 0.3))
    }
}

// MARK: - Wheel drawing

/// Pixels per third of a stop when measured flat at the center of the drum.
private let thirdSpacing: CGFloat = 15

/// Smooth 0→1 ramp between `a` and `b`.
private func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = Swift.min(1, Swift.max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

/// Draws one drum. Animatable so that a spring on `position` rolls the drum smoothly.
/// The value under the marker is not drawn here: it sits in a fixed label on the marker
/// (see `ExposureWheel`), and scale labels fade out smoothly as they approach it.
private struct WheelDrum: View, Animatable {
    var ticks: [ExposureScale.Tick]
    var position: Double
    var locked: Bool
    var palette: WheelPalette
    /// Half-width of the fixed center label; scale labels fade out before reaching it.
    var centerClearance: Double
    var showLabels = true

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        Canvas { ctx, size in
            let midX = size.width / 2
            // Radius chosen so the visible half of the drum spans the full width.
            let radius = size.width / 2
            let arcPerThird = thirdSpacing / radius

            // Drum body: shaded towards top and bottom to suggest roundness.
            let body = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 6)
            ctx.fill(body, with: .linearGradient(
                Gradient(stops: [
                    .init(color: palette.drumEdge, location: 0),
                    .init(color: palette.drum, location: 0.38),
                    .init(color: palette.drum, location: 0.62),
                    .init(color: palette.drumEdge, location: 1),
                ]),
                startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: size.height)))

            // Ticks first, front-most labels last so they win any overlap check.
            var labels: [(x: Double, depth: Double, tick: ExposureScale.Tick)] = []
            for tick in ticks {
                let theta = (Double(tick.position) - position) * arcPerThird
                guard abs(theta) < .pi / 2 * 0.98 else { continue }
                let depth = cos(theta) // 1 at the front, 0 at the rim
                let x = midX + radius * sin(theta)

                // Ticks at top and bottom edge; full stops longer so they show around the loupe text.
                let tickHeight = (tick.isFullStop ? 9.0 : 4.5)
                var mark = Path()
                mark.move(to: CGPoint(x: x, y: 2))
                mark.addLine(to: CGPoint(x: x, y: 2 + tickHeight))
                mark.move(to: CGPoint(x: x, y: size.height - 2))
                mark.addLine(to: CGPoint(x: x, y: size.height - 2 - tickHeight))
                ctx.stroke(mark, with: .color(palette.tick.opacity(0.2 + 0.8 * depth)), lineWidth: max(0.5, 1.4 * depth))

                if tick.isFullStop && showLabels { labels.append((x, depth, tick)) }
            }

            // Scale labels: fade near the rim and near the fixed center label, skip any
            // that would collide with a label closer to the front.
            var taken: [ClosedRange<Double>] = []
            for item in labels.sorted(by: { $0.depth > $1.depth }) {
                let dx = abs(item.x - midX)
                let centerFade = smoothstep(centerClearance, centerClearance + 26, dx)
                let rimFade = smoothstep(0.25, 0.75, item.depth)
                let alpha = centerFade * rimFade
                guard alpha > 0.02 else { continue }

                let fontSize = Swift.max(9, 12.5 * (0.6 + 0.4 * item.depth))
                let resolved = ctx.resolve(Text(item.tick.label)
                    .font(.system(size: fontSize).monospacedDigit())
                    .foregroundStyle(palette.label.opacity(alpha)))
                let width = resolved.measure(in: size).width * Swift.max(0.55, item.depth)
                let span = (item.x - width / 2 - 3) ... (item.x + width / 2 + 3)
                guard !taken.contains(where: { $0.overlaps(span) }) else { continue }
                taken.append(span)

                // Squash horizontally with the drum's curvature.
                var labelCtx = ctx
                labelCtx.translateBy(x: item.x, y: size.height / 2)
                labelCtx.scaleBy(x: Swift.max(0.55, item.depth), y: 1)
                labelCtx.draw(resolved, at: .zero, anchor: .center)
            }

            // Specular highlight along the top of the drum.
            let shine = Path(CGRect(x: 0, y: 1, width: size.width, height: size.height * 0.3))
            ctx.fill(shine, with: .linearGradient(
                Gradient(colors: [.white.opacity(palette.shine), .white.opacity(0)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.3)))
        }
        // The drum fades into the panel at both ends instead of being painted grey.
        .mask(LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .black, location: 0.2),
            .init(color: .black, location: 0.8),
            .init(color: .clear, location: 1),
        ], startPoint: .leading, endPoint: .trailing))
        .saturation(locked ? 0 : 1)
        .opacity(locked ? 0.45 : 1)
    }
}

// MARK: - Snapping helpers

private extension Array where Element == ExposureScale.Tick {
    func nearest(to position: Double) -> ExposureScale.Tick? {
        self.min { abs(Double($0.position) - position) < abs(Double($1.position) - position) }
    }

    func contains(position: Int) -> Bool { contains { $0.position == position } }

    var positionRange: ClosedRange<Double>? {
        guard let lo = first?.position, let hi = last?.position else { return nil }
        return Double(lo) ... Double(hi)
    }
}

private func rubberBand(_ value: Double, in range: ClosedRange<Double>?) -> Double {
    guard let range else { return value }
    if value < range.lowerBound { return range.lowerBound - (range.lowerBound - value) * 0.25 }
    if value > range.upperBound { return range.upperBound + (value - range.upperBound) * 0.25 }
    return value
}

private let snapSpring = Animation.spring(response: 0.35, dampingFraction: 0.82)

// MARK: - Single wheel

private struct ExposureWheel: View {
    let title: String
    let ticks: [ExposureScale.Tick]
    @Binding var position: Double
    let locked: Bool
    let lockedHint: String?
    /// Current value shown in the hint while the wheel is locked (e.g. set by the camera in mode A).
    var lockedValue: String? = nil
    /// Turning direction that makes the value larger (see `WheelIncrease`); drives VoiceOver
    /// increment/decrement and the roll direction in the loupe.
    let increase: WheelIncrease
    let palette: WheelPalette
    let onCommit: (UInt32) -> Void

    @State private var dragStart: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Value under the marker, updated continuously while the drum turns.
    private var liveTick: ExposureScale.Tick? { ticks.nearest(to: position) }

    var body: some View {
        let tick = liveTick
        let label = tick?.label ?? "–"
        let tuning = GlassTuning.shared.values
        let loupeWidth = tuning.loupeWidth(for: label)
        WheelDrum(ticks: ticks, position: position, locked: locked, palette: palette,
                  centerClearance: loupeWidth / 2 + tuning.clearanceMargin)
            .frame(height: tuning.drumHeight)
            .overlay {
                // Marker line for this row, interrupted where the loupe sits so it never crosses the value.
                VStack(spacing: 0) {
                    Rectangle().fill(palette.marker).frame(width: markerWidth)
                    Spacer(minLength: locked ? 0 : tuning.markerGap)
                    Rectangle().fill(palette.marker).frame(width: markerWidth)
                }
                .allowsHitTesting(false)
            }
            .overlay {
                if !locked {
                    Loupe(ticks: ticks, position: position, label: label,
                          rank: tick.map { increase.rank(ofPosition: $0.position) } ?? 0,
                          width: loupeWidth, palette: palette)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if let lockedHint, locked {
                    Text([lockedValue, lockedHint].compactMap { $0 }.joined(separator: "  ·  "))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.lockedText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.regularMaterial, in: Capsule())
                }
            }
            .contentShape(Rectangle())
            .gesture(locked ? nil : drag)
            .help(locked ? "Gesperrt: \(lockedHint ?? "im aktuellen Modus nicht einstellbar")" : "Ziehen oder ← → zum Verstellen")
            .onChange(of: locked) { _, _ in dragStart = nil }
            .focusable(!locked)
            .focusEffectDisabled() // keyboard focus without the distracting blue ring
            .onKeyPress(.leftArrow) { step(-1); return .handled }
            .onKeyPress(.rightArrow) { step(1); return .handled }
            .accessibilityElement()
            .accessibilityLabel(title)
            .accessibilityValue(locked ? (lockedValue ?? "gesperrt") : (ticks.nearest(to: position)?.label ?? ""))
            .accessibilityAdjustableAction { direction in
                guard !locked else { return }
                step(direction == .increment ? increase.positionStep : -increase.positionStep)
            }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                if dragStart == nil { dragStart = position }
                // Dragging the content to the right brings lower positions under the marker.
                let raw = dragStart! - Double(value.translation.width / thirdSpacing)
                position = rubberBand(raw, in: ticks.positionRange)
            }
            .onEnded { value in
                let start = dragStart ?? position
                dragStart = nil
                let travel = reduceMotion ? value.translation.width : value.predictedEndTranslation.width
                let flung = start - Double(travel / thirdSpacing)
                guard let target = ticks.nearest(to: flung) else { return }
                withAnimation(reduceMotion ? nil : snapSpring) { position = Double(target.position) }
                onCommit(target.raw)
            }
    }

    private func step(_ delta: Int) {
        guard let current = ticks.nearest(to: position),
              let i = ticks.firstIndex(of: current) else { return }
        let j = Swift.max(0, Swift.min(ticks.count - 1, i + delta))
        guard j != i else { return }
        withAnimation(reduceMotion ? nil : snapSpring) { position = Double(ticks[j].position) }
        onCommit(ticks[j].raw)
    }
}

private let markerWidth: CGFloat = 2

// MARK: - Loupe

/// Glass lens over the marker: shows the drum magnified underneath and the current value on top.
private struct Loupe: View {
    let ticks: [ExposureScale.Tick]
    let position: Double
    let label: String
    /// Grows with the value along the wheel's increase direction (`WheelIncrease.rank`).
    let rank: Int
    let width: Double
    let palette: WheelPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let parts = ExposureScale.split(label)
        let tuning = GlassTuning.shared.values
        let height = tuning.loupeHeight
        let shape = RoundedRectangle(cornerRadius: tuning.cornerRadius, style: .continuous)
        let animation: Animation? = reduceMotion ? nil : .snappy(duration: tuning.animationDuration)
        ZStack {
            // Magnified drum under the lens (ticks only, the value is drawn on top).
            GlassLensDrum(tuning: tuning, width: width, shape: shape) {
                WheelDrum(ticks: ticks, position: position, locked: false, palette: palette,
                          centerClearance: 0, showLabels: false)
            }
            .mask(shape.frame(width: width, height: height))
            if tuning.effectsEnabled {
                GlassLensSurfaceEffects(shape: shape, tuning: tuning)
            }
            // Marker only above and below the value, never through the digits.
            VStack(spacing: 0) {
                Rectangle().fill(palette.marker).frame(width: markerWidth, height: tuning.markerStubHeight)
                Spacer()
                Rectangle().fill(palette.marker).frame(width: markerWidth, height: tuning.markerStubHeight)
            }
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                RollingDigits(text: parts.number, rank: rank, animated: !reduceMotion)
                Text(parts.suffix)
                    .transition(.opacity)
            }
            .font(.system(size: tuning.fontSize, weight: tuning.fontWeightValue).monospacedDigit())
            .foregroundStyle(palette.label)
            .padding(.horizontal, tuning.labelPadding)
            .background(palette.drum.opacity(tuning.labelBackgroundOpacity),
                        in: RoundedRectangle(cornerRadius: tuning.labelCornerRadius))
            .animation(animation, value: label)
        }
        .frame(width: width, height: height)
        .modifier(GlassLens(shape: shape, palette: palette, tuning: tuning))
        .background {
            if tuning.effectsEnabled && tuning.shadowOpacity > 0 {
                GlassLensDropShadow(shape: shape, tuning: tuning)
            }
        }
        .animation(animation, value: width)
    }
}

/// Shows a number with each character keyed by its position from the right, so digits roll
/// in place and a new leading digit appears at the front (800 → 1000 adds the "1").
///
/// The roll direction comes from the move on the wheel, never from the text: `rank` grows in
/// the wheel's "increase" direction (`WheelIncrease`). A higher rank rolls the new value in
/// from below, a lower rank from above. So "AUTO", "AWB" or 1/250 ↔ 1/500 roll the same way
/// as any other step in that turning direction, whatever the label reads.
private struct RollingDigits: View {
    let text: String
    /// Tick rank along the wheel's increase direction (see `WheelIncrease.rank`).
    let rank: Int
    var animated = true

    /// Text and rank change together; observing both gives the previous rank in `onChange`.
    private struct Step: Equatable {
        let text: String
        let rank: Int
    }

    private struct Glyph: Identifiable {
        let id: Int // position from the right
        let char: Character
    }

    /// Integer digits are keyed by their place value (ones = 0, tens = 1, …), the decimal point
    /// and fraction digits get their own keys. So 0.8 → 1 rolls the "0" to "1" and the ".8"
    /// drops away, and 800 → 1000 adds the "1" at the front.
    private func glyphs(of text: String) -> [Glyph] {
        let parts = text.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        let integer = Array(parts.first ?? "")
        var result = integer.enumerated().map { Glyph(id: integer.count - 1 - $0.offset, char: $0.element) }
        if parts.count > 1 {
            result.append(Glyph(id: -1, char: "."))
            result += parts[1].enumerated().map { Glyph(id: -2 - $0.offset, char: $0.element) }
        }
        return result
    }

    /// Number currently drawn and the roll direction its digits use. `displayed` lags `text` by
    /// one update so the direction is already set on the old digits before they are removed:
    /// SwiftUI animates a removed view with the transition of its last render, so flipping the
    /// direction and swapping the digits in the same update would send the old digit the wrong way.
    @State private var displayed: String?
    @State private var countsDown = false
    /// Latest requested text, read by the deferred swap after a direction flip.
    @State private var target = ""

    private static let roll = Animation.snappy(duration: 0.22)

    var body: some View {
        // `.push(from:)` inserts from that edge and removes towards the opposite one.
        // Increase direction: new digit comes in from below, old one leaves upwards; decrease: reversed.
        let transition: AnyTransition = animated ? .push(from: countsDown ? .top : .bottom) : .identity
        HStack(spacing: 0) {
            ForEach(glyphs(of: displayed ?? text)) { glyph in
                // Each place keeps its slot; a changed digit swaps identity inside it so the
                // old and new digit overlap while one rolls out and the other rolls in.
                ZStack {
                    Text(String(glyph.char))
                        .id(glyph.char)
                        .transition(transition)
                }
                .transition(transition)
            }
        }
        .onChange(of: Step(text: text, rank: rank), initial: true) { old, step in
            let new = step.text
            target = new
            guard animated, let shown = displayed, shown != new else {
                displayed = new
                return
            }
            // Direction of this move on the wheel; an unchanged rank keeps the last direction.
            let down = step.rank == old.rank ? countsDown : step.rank < old.rank
            if down == countsDown {
                withAnimation(Self.roll) { displayed = new }
            } else {
                // First re-render the old digits with the new direction, then swap them.
                countsDown = down
                DispatchQueue.main.async {
                    withAnimation(Self.roll) { displayed = target }
                }
            }
        }
    }
}

private struct GlassLens<S: Shape>: ViewModifier {
    let shape: S
    let palette: WheelPalette
    let tuning: GlassTuningValues

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            switch tuning.glassTransition {
            case .system:
                content.glassEffect(glass, in: shape)
            case .matchedGeometry:
                GlassEffectContainer { content.glassEffect(glass, in: shape).glassEffectTransition(.matchedGeometry) }
            case .materialize:
                GlassEffectContainer { content.glassEffect(glass, in: shape).glassEffectTransition(.materialize) }
            case .identity:
                GlassEffectContainer { content.glassEffect(glass, in: shape).glassEffectTransition(.identity) }
            }
        } else {
            content
                .background(tuning.fallbackMaterial.material, in: shape)
                .overlay(shape.stroke(palette.marker.opacity(tuning.fallbackStrokeOpacity),
                                      lineWidth: tuning.fallbackStrokeWidth))
        }
    }

    @available(macOS 26.0, *)
    private var glass: Glass {
        let base: Glass
        switch tuning.glassVariant {
        case .regular: base = .regular
        case .clear: base = .clear
        case .identity: return .identity
        }
        let tint = tuning.useCustomTint ? tuning.customTint : palette.drum
        return base.tint(tint.opacity(tuning.tintOpacity)).interactive(tuning.interactive)
    }
}

// MARK: - Custom glass effects (optional, "Glas-Effekte" in the tuning panel)

/// Magnified drum under the lens. With the custom effects on it also gets refraction towards the
/// rim, chromatic dispersion, frost and grain. The system glass has no public parameters for
/// these, and a Metal shader needs the separately installed Metal Toolchain, so they are built
/// from plain SwiftUI layers:
/// - refraction: a less magnified copy of the drum in a feathered band along the rim, so the
///   content is compressed towards the edge like at the rim of a convex lens;
/// - dispersion: red, green and blue drawn at slightly different magnifications and added
///   back together, so the colour fringe is zero in the centre and grows towards the rim
///   (lateral chromatic aberration);
/// - frost: blur; grain: a static noise texture on top.
/// With the effects off this is exactly the previous `drum.scaleEffect(magnification)`.
private struct GlassLensDrum<Drum: View>: View {
    let tuning: GlassTuningValues
    let width: Double
    let shape: RoundedRectangle
    @ViewBuilder let drum: () -> Drum

    var body: some View {
        if tuning.effectsEnabled {
            let half = Swift.max(width / 2, 1)
            ZStack {
                layer(scale: tuning.magnification, half: half)
                if tuning.refractionStrength > 0 && tuning.refractionEdgeWidth > 0 {
                    layer(scale: tuning.magnification * Swift.max(0.3, 1 - tuning.refractionStrength / half), half: half)
                        .mask(shape.strokeBorder(lineWidth: tuning.refractionEdgeWidth)
                            .blur(radius: tuning.refractionEdgeWidth / 3))
                }
            }
            .blur(radius: tuning.frostRadius)
            .overlay {
                if tuning.grain > 0 {
                    GrainTexture.image
                        .resizable(resizingMode: .tile)
                        .opacity(tuning.grain)
                        .allowsHitTesting(false)
                }
            }
        } else {
            drum().scaleEffect(tuning.magnification)
        }
    }

    @ViewBuilder
    private func layer(scale: Double, half: Double) -> some View {
        if tuning.dispersion > 0 {
            // Channel offset in points at the rim.
            let k = tuning.dispersion / half
            ZStack {
                drum().scaleEffect(scale).colorMultiply(Color(.sRGB, red: 0, green: 1, blue: 0))
                drum().scaleEffect(scale * (1 + k)).colorMultiply(Color(.sRGB, red: 1, green: 0, blue: 0))
                    .blendMode(.plusLighter)
                drum().scaleEffect(scale * (1 - k)).colorMultiply(Color(.sRGB, red: 0, green: 0, blue: 1))
                    .blendMode(.plusLighter)
            }
            .compositingGroup()
        } else {
            drum().scaleEffect(scale)
        }
    }
}

/// Small static black/white noise tile with random alpha; reads as grain on light and dark drums.
private enum GrainTexture {
    static let image: Image = {
        let size = 64
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        var rng = SystemRandomNumberGenerator()
        for i in 0 ..< size * size {
            let alpha = UInt8.random(in: 0 ... 90, using: &rng)
            let value: UInt8 = Bool.random(using: &rng) ? alpha : 0 // premultiplied white or black
            pixels[i * 4] = value
            pixels[i * 4 + 1] = value
            pixels[i * 4 + 2] = value
            pixels[i * 4 + 3] = alpha
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        let cgImage = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                              bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                              provider: provider, decode: nil, shouldInterpolate: false,
                              intent: .defaultIntent)!
        return Image(decorative: cgImage, scale: 2)
    }()
}

/// Specular highlight, rim light and inner shadow, drawn inside the lens above the drum.
private struct GlassLensSurfaceEffects: View {
    let shape: RoundedRectangle
    let tuning: GlassTuningValues

    var body: some View {
        // 0° = light from the top, clockwise.
        let angle = tuning.highlightAngle * .pi / 180
        let from = UnitPoint(x: 0.5 + 0.5 * sin(angle), y: 0.5 - 0.5 * cos(angle))
        let to = UnitPoint(x: 1 - from.x, y: 1 - from.y)
        ZStack {
            if tuning.innerShadowOpacity > 0 {
                shape
                    .stroke(Color.black.opacity(tuning.innerShadowOpacity),
                            lineWidth: Swift.max(1, tuning.innerShadowRadius * 2))
                    .blur(radius: tuning.innerShadowRadius)
                    .clipShape(shape)
            }
            if tuning.highlightStrength > 0 {
                shape.fill(LinearGradient(stops: [
                    .init(color: .white.opacity(tuning.highlightStrength), location: 0),
                    .init(color: .white.opacity(0), location: tuning.highlightSize),
                ], startPoint: from, endPoint: to))
                .blendMode(.plusLighter)
            }
            if tuning.rimLightOpacity > 0 && tuning.rimLightWidth > 0 {
                shape.strokeBorder(LinearGradient(colors: [
                    .white.opacity(tuning.rimLightOpacity),
                    .white.opacity(tuning.rimLightOpacity * 0.15),
                    .white.opacity(tuning.rimLightOpacity * 0.6),
                ], startPoint: from, endPoint: to), lineWidth: tuning.rimLightWidth)
            }
        }
        .compositingGroup()
        .allowsHitTesting(false)
    }
}

/// Drop shadow around the lens only: the inside is cut out so it never darkens the glass.
private struct GlassLensDropShadow: View {
    let shape: RoundedRectangle
    let tuning: GlassTuningValues

    var body: some View {
        let reach = tuning.shadowRadius * 2 + abs(tuning.shadowOffsetY) + 2
        shape
            .fill(Color.black)
            .shadow(color: .black.opacity(tuning.shadowOpacity), radius: tuning.shadowRadius,
                    y: tuning.shadowOffsetY)
            .mask {
                Rectangle()
                    .padding(-reach)
                    .overlay(shape.blendMode(.destinationOut))
                    .compositingGroup()
            }
            .allowsHitTesting(false)
    }
}

// MARK: - Thumb grip

/// Ribbed band between wheels. Dragging it turns wheel A and wheel B together so that
/// exposure stays equal: B moves `ratio` × the thirds A moves (+1 same direction, −1 opposite).
/// Thin metal strip between wheels with a fine knurl that turns with the grip.
/// `travel` is the grip's own rotation in thirds; `emphasized` raises the contrast.
private struct GripRidges: View, Animatable {
    var travel: Double
    let locked: Bool
    let emphasized: Bool
    let palette: WheelPalette

    var animatableData: Double {
        get { travel }
        set { travel = newValue }
    }

    var body: some View {
        Canvas { ctx, size in
            let h = size.height
            let radius = size.width / 2
            let arcPerThird = thirdSpacing / radius
            let phase = travel.truncatingRemainder(dividingBy: 1)

            // Light band with hairlines top and bottom, like a ruler edge.
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(palette.metalLight))
            var edges = Path()
            edges.move(to: CGPoint(x: 0, y: 0.25)); edges.addLine(to: CGPoint(x: size.width, y: 0.25))
            edges.move(to: CGPoint(x: 0, y: h - 0.25)); edges.addLine(to: CGPoint(x: size.width, y: h - 0.25))
            ctx.stroke(edges, with: .color(palette.frame), lineWidth: 0.5)

            // Evenly spaced short ticks (one per third) that turn with the grip.
            let tickHeight = h * 0.5
            let contrast = emphasized ? 1.0 : 0.7
            for k in -60 ... 60 {
                let theta = (Double(k) - phase) * arcPerThird
                guard abs(theta) < .pi / 2 * 0.97 else { continue }
                let depth = cos(theta)
                let x = size.width / 2 + radius * sin(theta)
                var tick = Path()
                tick.move(to: CGPoint(x: x, y: (h - tickHeight) / 2))
                tick.addLine(to: CGPoint(x: x, y: (h + tickHeight) / 2))
                ctx.stroke(tick, with: .color(palette.metalDark.opacity(contrast * (0.3 + 0.7 * depth))),
                           lineWidth: Swift.max(0.5, 1.1 * depth))
            }
        }
        .mask(LinearGradient(stops: [
            .init(color: .clear, location: 0), .init(color: .black, location: 0.12),
            .init(color: .black, location: 0.88), .init(color: .clear, location: 1),
        ], startPoint: .leading, endPoint: .trailing))
        .opacity(locked ? 0.35 : 1)
    }
}

private struct LinkedGrip: View {
    @Binding var a: Double
    @Binding var b: Double
    let aTicks: [ExposureScale.Tick]
    let bTicks: [ExposureScale.Tick]
    let ratio: Int
    let locked: Bool
    /// Shown as tooltip while locked, so it is clear why the band does nothing.
    var lockedReason: String? = nil
    let palette: WheelPalette
    let name: String
    let onCommit: (_ a: UInt32, _ b: UInt32) -> Void

    @State private var dragStart: (a: Double, b: Double)?
    /// How far this grip itself has been turned (thirds). Only changes when this grip is
    /// dragged, so a grip never appears to turn when another control moves the wheels.
    @State private var travel = 0.0
    @State private var travelStart = 0.0
    @State private var hovering = false
    /// Whether this grip pushed the resize cursor; pop exactly that once (on exit or when the
    /// grip disappears), never someone else's cursor.
    @State private var cursorPushed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Thin at rest, grows under the pointer and while dragging.
    private var expanded: Bool { !locked && (hovering || dragStart != nil) }

    var body: some View {
        // The layout height never changes; only the drawn strip grows on hover/drag and
        // reaches into the neighbouring scales. (Changing the layout height resized the
        // window during layout and crashed AppKit.)
        GripRidges(travel: travel, locked: locked, emphasized: expanded, palette: palette)
            .frame(height: 8)
            .scaleEffect(x: 1, y: expanded ? 2 : 1)
            .shadow(color: .black.opacity(expanded ? 0.25 : 0), radius: 2, y: 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: expanded)
            .frame(height: 8)
            .contentShape(Rectangle())
            .onHover { inside in
                hovering = inside
                // Horizontal-resize pointer signals "drag sideways".
                if inside && !locked && !cursorPushed {
                    NSCursor.resizeLeftRight.push()
                    cursorPushed = true
                } else if !inside {
                    popCursor()
                }
            }
            .onDisappear { popCursor() }
            .gesture(locked ? nil : drag)
            .onChange(of: locked) { _, _ in dragStart = nil }
            .help(locked
                  ? "Gesperrt: \(lockedReason ?? "eine der beiden Einstellungen lässt sich gerade nicht ändern.")"
                  : "Ziehen: \(name) gemeinsam verschieben, Helligkeit bleibt gleich")
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityValue(locked ? "gesperrt" : "")
            .accessibilityAdjustableAction { direction in
                guard !locked else { return }
                commit(delta: direction == .increment ? 1 : -1, from: (a, b))
            }
            .zIndex(expanded ? 1 : 0)
    }

    private func popCursor() {
        guard cursorPushed else { return }
        NSCursor.pop()
        cursorPushed = false
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                if dragStart == nil { dragStart = (a, b); travelStart = travel }
                let d = -Double(value.translation.width / thirdSpacing)
                let clamped = rubberBand(d, in: allowedDeltaRange(from: dragStart!))
                travel = travelStart + clamped
                a = dragStart!.a + clamped
                b = dragStart!.b + Double(ratio) * clamped
            }
            .onEnded { value in
                guard let start = dragStart else { return }
                dragStart = nil
                let travel = reduceMotion ? value.translation.width : value.predictedEndTranslation.width
                commit(delta: Int((-Double(travel / thirdSpacing)).rounded()), from: start)
            }
    }

    /// Range of shifts of A that keeps both wheels within their scales.
    private func allowedDeltaRange(from start: (a: Double, b: Double)) -> ClosedRange<Double>? {
        guard let ra = aTicks.positionRange, let rb = bTicks.positionRange else { return nil }
        let bLo = ratio > 0 ? rb.lowerBound - start.b : start.b - rb.upperBound
        let bHi = ratio > 0 ? rb.upperBound - start.b : start.b - rb.lowerBound
        let lo = Swift.max(ra.lowerBound - start.a, bLo)
        let hi = Swift.min(ra.upperBound - start.a, bHi)
        return lo <= hi ? lo ... hi : nil
    }

    /// Finds the shift closest to `delta` where both wheels land on a value the camera accepts.
    private func commit(delta: Int, from start: (a: Double, b: Double)) {
        let a0 = Int(start.a.rounded()), b0 = Int(start.b.rounded())
        func valid(_ d: Int) -> Bool { aTicks.contains(position: a0 + d) && bTicks.contains(position: b0 + ratio * d) }
        var chosen = 0
        for distance in 0 ... 60 {
            let candidates = distance == 0 ? [delta] : [delta - distance, delta + distance]
            if let hit = candidates.first(where: valid) {
                // Never jump past the starting point in the opposite direction.
                chosen = (hit.signum() == delta.signum() || delta == 0) ? hit : 0
                break
            }
        }
        // travelStart is the grip's rotation when this drag (or step) began.
        withAnimation(reduceMotion ? nil : snapSpring) {
            a = Double(a0 + chosen)
            b = Double(b0 + ratio * chosen)
            travel = travelStart + Double(chosen)
        }
        travelStart = travel
        guard let ta = aTicks.first(where: { $0.position == a0 + chosen }),
              let tb = bTicks.first(where: { $0.position == b0 + ratio * chosen }) else { return }
        onCommit(ta.raw, tb.raw)
    }
}

// MARK: - Panel

/// Dragonframe-style exposure control: three drums with a shared center marker.
struct ExposureWheelsPanel: View {
    var shutter: WheelData
    var aperture: WheelData
    var iso: WheelData
    /// Shutter angle from the camera. Used when the camera works in angles (creative video
    /// with angle display): then `shutter` has no settable values but this has.
    var shutterAngle = WheelData(current: 0, allowed: [])
    /// Frame rate derived from the camera (angle and time), for converting angles to times.
    var cameraFPS: Double?
    /// Recording frame rate for "Automatisch" (angle mode, common rate only).
    var recordingFPS: Double?
    /// Changes whenever the camera values were re-read; the wheels then snap to the real values.
    var revision = 0
    /// Called once per snapped change, never during a drag.
    var onCommit: (LumixSetting, UInt32) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var shutterPos = 0.0
    @State private var aperturePos = 0.0
    @State private var isoPos = 0.0
    @AppStorage("isoLocked") private var isoLocked = false

    private var palette: WheelPalette { .forScheme(colorScheme) }
    @AppStorage(ShutterDisplay.angleKey) private var shutterAsAngle = false
    @AppStorage(ShutterDisplay.fpsKey) private var angleFPS = ShutterDisplay.fallbackFPS
    @AppStorage(ShutterDisplay.autoKey) private var angleFPSAuto = true
    @AppStorage(ShutterDisplay.lastDerivedKey) private var lastDerivedFPS = 0.0
    /// Frame rate from the settings ("Automatisch" or a fixed rate).
    private var displayFPS: Double {
        ShutterDisplay.resolve(auto: angleFPSAuto, manual: angleFPS, derived: recordingFPS, lastDerived: lastDerivedFPS).fps
    }
    private var shutterAngleFPS: Double? { shutterAsAngle ? displayFPS : nil }

    /// The camera is in angle mode: the top wheel sets the shutter angle.
    private var angleMode: Bool { shutter.allowed.isEmpty && !shutterAngle.allowed.isEmpty }
    private var fpsForAngles: Double { cameraFPS ?? displayFPS }
    private var shutterSetting: LumixSetting { angleMode ? .shutterAngle : .shutter }
    private var shutterData: WheelData { angleMode ? shutterAngle : shutter }

    private var shutterTicks: [ExposureScale.Tick] {
        angleMode
            ? ExposureScale.angleTicks(allowed: shutterAngle.allowed, fps: fpsForAngles)
            : ExposureScale.ticks(.shutter, allowed: shutter.allowed, angleFPS: shutterAngleFPS)
    }
    private var apertureTicks: [ExposureScale.Tick] { ExposureScale.ticks(.aperture, allowed: aperture.allowed) }
    private var isoTicks: [ExposureScale.Tick] { ExposureScale.ticks(.iso, allowed: iso.allowed) }

    /// Value currently under the marker (live while dragging). Takes the ticks built once per
    /// body evaluation: rebuilding them (log2 + label formatting per value) for every lookup
    /// cost ~10 tick builds per drag event.
    private func live(_ ticks: [ExposureScale.Tick], _ position: Double, _ data: WheelData) -> UInt32 {
        ticks.nearest(to: position)?.raw ?? data.current
    }

    private func shutterLabel(_ raw: UInt32) -> String {
        if angleMode { return LumixSetting.shutterAngle.format(raw) }
        return shutterAngleFPS.map { ExposureScale.angleLabel(shutterRaw: raw, fps: $0) } ?? LumixSetting.shutter.format(raw)
    }

    var body: some View {
        let sTicks = shutterTicks, aTicks = apertureTicks, iTicks = isoTicks
        let liveISO = live(iTicks, isoPos, iso)
        // Bands only couple numeric ISO values; with ISO Auto the camera picks ISO itself.
        let isoAuto = ExposureScale.isAutoISO(liveISO)
        let iNumeric = iTicks.filter { !ExposureScale.isAutoISO($0.raw) }
        let isoBandLocked = iNumeric.isEmpty || isoLocked || isoAuto
        let isoReason: String? = isoAuto
            ? "ISO steht auf Auto, die Kamera wählt ISO selbst. ISO-Rad auf einen festen Wert stellen, um dieses Band zu nutzen."
            : isoLocked ? "ISO ist in der App gesperrt (Schloss unten rechts)."
            : iNumeric.isEmpty ? "ISO lässt sich im aktuellen Modus nicht einstellen." : nil
        let shutterReason = sTicks.isEmpty ? "Die Verschlusszeit lässt sich im aktuellen Belichtungsmodus nicht einstellen (S oder M wählen)." : nil
        let apertureReason = aTicks.isEmpty ? "Die Blende lässt sich im aktuellen Belichtungsmodus nicht einstellen (A oder M wählen)." : nil
        VStack(alignment: .leading, spacing: 10) {
            header(shutter: live(sTicks, shutterPos, shutterData), aperture: live(aTicks, aperturePos, aperture), iso: liveISO)
            VStack(spacing: 0) {
                LinkedGrip(a: $shutterPos, b: $isoPos, aTicks: sTicks, bTicks: iNumeric, ratio: -1,
                           locked: sTicks.isEmpty || isoBandLocked, lockedReason: shutterReason ?? isoReason, palette: palette,
                           name: "Verschlusszeit und ISO") { s, i in
                    onCommit(shutterSetting, s)
                    onCommit(.iso, i)
                }
                ExposureWheel(title: angleMode ? "Verschlusswinkel" : "Verschlusszeit", ticks: sTicks, position: $shutterPos,
                              locked: sTicks.isEmpty, lockedHint: "Belichtungsmodus S oder M wählen",
                              lockedValue: shutter.current == 0 ? nil : shutterLabel(shutter.current),
                              increase: ExposureScale.increase(shutterSetting),
                              palette: palette) { onCommit(shutterSetting, $0) }
                LinkedGrip(a: $shutterPos, b: $aperturePos, aTicks: sTicks, bTicks: aTicks, ratio: 1,
                           locked: sTicks.isEmpty || aTicks.isEmpty, lockedReason: shutterReason ?? apertureReason, palette: palette,
                           name: "Verschlusszeit und Blende") { s, a in
                    onCommit(shutterSetting, s)
                    onCommit(.aperture, a)
                }
                ExposureWheel(title: "Blende", ticks: aTicks, position: $aperturePos,
                              locked: aTicks.isEmpty, lockedHint: "Belichtungsmodus A oder M wählen",
                              lockedValue: aperture.current == 0 ? nil : "f/\(ExposureScale.label(.aperture, raw: aperture.current))",
                              increase: ExposureScale.increase(.aperture),
                              palette: palette) { onCommit(.aperture, $0) }
                LinkedGrip(a: $aperturePos, b: $isoPos, aTicks: aTicks, bTicks: iNumeric, ratio: 1,
                           locked: aTicks.isEmpty || isoBandLocked, lockedReason: apertureReason ?? isoReason, palette: palette,
                           name: "Blende und ISO") { a, i in
                    onCommit(.aperture, a)
                    onCommit(.iso, i)
                }
                ExposureWheel(title: "ISO", ticks: iTicks, position: $isoPos,
                              locked: iTicks.isEmpty || isoLocked,
                              lockedHint: iTicks.isEmpty ? "ISO nicht einstellbar" : "ISO in der App gesperrt",
                              lockedValue: "ISO \(ExposureScale.label(.iso, raw: iso.current))",
                              increase: ExposureScale.increase(.iso),
                              palette: palette) { onCommit(.iso, $0) }
                LinkedGrip(a: $isoPos, b: $shutterPos, aTicks: iNumeric, bTicks: sTicks, ratio: -1,
                           locked: sTicks.isEmpty || isoBandLocked, lockedReason: isoReason ?? shutterReason, palette: palette,
                           name: "ISO und Verschlusszeit") { i, s in
                    onCommit(.iso, i)
                    onCommit(shutterSetting, s)
                }
            }
            .background { CenterMarker(color: palette.marker).allowsHitTesting(false) }
            HStack {
                Text("Bänder zwischen den Rädern ziehen: zwei Werte gemeinsam, Helligkeit bleibt gleich")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    isoLocked.toggle()
                } label: {
                    Label("ISO", systemImage: isoLocked ? "lock.fill" : "lock.open")
                        .font(.caption.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .help(isoLocked ? "ISO entsperren" : "ISO sperren: ISO-Rad und alle Bänder mit ISO bleiben fest")
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
        .onChange(of: shutter, initial: true) { _, _ in syncAll() }
        .onChange(of: shutterAngle) { _, _ in syncAll() }
        .onChange(of: aperture) { _, _ in syncAll() }
        .onChange(of: iso) { _, _ in syncAll() }
        .onChange(of: revision) { _, _ in syncAll() }
        .onChange(of: shutterAsAngle) { _, _ in syncAll() }
    }

    private func header(shutter liveShutter: UInt32, aperture liveAperture: UInt32, iso liveISO: UInt32) -> some View {
        HStack(alignment: .center) {
            Image(systemName: "camera")
                .font(.title3)
                .foregroundStyle(.secondary)
            // One line only: wrapping (e.g. "ISO AUTO" in a narrow window) would change the height.
            Text("\(shutterLabel(liveShutter))  |  f/\(ExposureScale.label(.aperture, raw: liveAperture))  |  ISO \(ExposureScale.label(.iso, raw: liveISO))")
                .font(.callout.monospacedDigit())
                .lineLimit(1)
            Spacer(minLength: 8)
            // The EV box always stays in the layout: it is the tallest item in this row, so
            // removing it (ISO Auto, EV unknown) shrank the header and made the wheels jump.
            // Without a value it is only dimmed and shows "–".
            let ev = exposureValue(shutter: liveShutter, aperture: liveAperture, iso: liveISO)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("EV").font(.caption).foregroundStyle(.secondary)
                // Width reserved for the widest usual value, so the box keeps its size.
                ZStack(alignment: .trailing) {
                    Text("18⅔").hidden()
                    Text(ev.map(ExposureScale.formatEV) ?? "–")
                }
                .font(.title3.monospacedDigit())
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(palette.frame))
            .opacity(ev == nil ? 0.35 : 1)
            .animation(.easeOut(duration: 0.15), value: ev == nil)
            .help(ev == nil
                  ? "Lichtwert unbekannt: Mit ISO Auto wählt die Kamera ISO selbst."
                  : "Lichtwert bei ISO 100 (EV₁₀₀) für diese Kombination aus Zeit, Blende und ISO. Kein Korrekturwert.")
        }
    }

    private func exposureValue(shutter raw: UInt32, aperture: UInt32, iso: UInt32) -> Double? {
        guard angleMode else { return ExposureScale.ev(shutter: raw, aperture: aperture, iso: iso) }
        guard let t = ExposureScale.seconds(angleRaw: raw, fps: fpsForAngles),
              let n = ExposureScale.fNumber(apertureRaw: aperture),
              let isoValue = ExposureScale.iso(raw: iso) else { return nil }
        return log2(n * n / t) - log2(isoValue / 100)
    }

    /// Puts every wheel on the value the camera reports (also undoes a value the camera rejected).
    private func syncAll() {
        sync(&shutterPos, shutterSetting, shutterData.current, shutterTicks)
        sync(&aperturePos, .aperture, aperture.current, apertureTicks)
        sync(&isoPos, .iso, iso.current, isoTicks)
    }

    private func sync(_ pos: inout Double, _ setting: LumixSetting, _ raw: UInt32, _ ticks: [ExposureScale.Tick]) {
        if let p = ExposureScale.position(of: raw, in: ticks, setting: setting) { pos = Double(p) }
    }
}

private struct CenterMarker: View {
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let x = geo.size.width / 2
            Path { p in
                p.move(to: CGPoint(x: x, y: 0))
                p.addLine(to: CGPoint(x: x, y: geo.size.height))
            }
            .stroke(color, lineWidth: markerWidth)
            Triangle(pointingDown: true)
                .fill(color)
                .frame(width: 14, height: 9)
                .position(x: x, y: -4)
            Triangle(pointingDown: false)
                .fill(color)
                .frame(width: 14, height: 9)
                .position(x: x, y: geo.size.height + 4)
        }
    }
}

private struct Triangle: Shape {
    let pointingDown: Bool

    func path(in r: CGRect) -> Path {
        var p = Path()
        if pointingDown {
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        } else {
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.midX, y: r.minY))
        }
        p.closeSubpath()
        return p
    }
}

// MARK: - Exposure compensation wheel

/// Exposure compensation in thirds of a stop on a drum: minus to the left, plus to the right.
/// Panasonic encodes it as 2 bytes: thirds, with bit 15 set for negative values.
struct ExposureCompensationPanel: View {
    var current: UInt32
    var allowed: [UInt32]
    var revision = 0
    var onCommit: (UInt32) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var position = 0.0

    private var palette: WheelPalette { .forScheme(colorScheme) }

    static func thirds(_ raw: UInt32) -> Int { raw & 0x8000 != 0 ? -Int(raw & 0x7FFF) : Int(raw) }

    /// "0", "+⅓", "+1", "−1⅔"
    static func label(_ raw: UInt32) -> String {
        let t = thirds(raw)
        if t == 0 { return "0" }
        return (t > 0 ? "+" : "") + ExposureScale.formatEV(Double(t) / 3)
    }

    private var ticks: [ExposureScale.Tick] {
        var seen = Set<Int>()
        return allowed.compactMap { raw -> ExposureScale.Tick? in
            let t = Self.thirds(raw)
            guard seen.insert(t).inserted else { return nil }
            return ExposureScale.Tick(raw: raw, position: t, label: Self.label(raw), isFullStop: t % 3 == 0)
        }
        .sorted { $0.position < $1.position }
    }

    var body: some View {
        let t = ticks
        let live = t.nearest(to: position)?.raw ?? current
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "plusminus.circle")
                    .foregroundStyle(.secondary)
                Text("Belichtungskorrektur: \(Self.label(live)) EV")
                    .font(.callout.monospacedDigit())
                Spacer()
                if Self.thirds(live) != 0, !t.isEmpty {
                    Button("Auf 0") {
                        if let zero = t.first(where: { $0.position == 0 }) {
                            position = 0
                            onCommit(zero.raw)
                        }
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }
            ExposureWheel(title: "Belichtungskorrektur", ticks: t, position: $position, locked: t.isEmpty,
                          lockedHint: "Nur in P, A, S oder mit ISO Auto",
                          lockedValue: "\(Self.label(current)) EV",
                          increase: .towardsRight, palette: palette) { onCommit($0) }
                .background { CenterMarker(color: palette.marker).allowsHitTesting(false) }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
        .onChange(of: current, initial: true) { _, _ in sync() }
        .onChange(of: allowed) { _, _ in sync() }
        .onChange(of: revision) { _, _ in sync() }
    }

    private func sync() { position = Double(Self.thirds(current)) }
}

// MARK: - White balance wheel

/// White balance choice: automatic, or a fixed colour temperature in Kelvin.
enum WhiteBalanceChoice: Equatable {
    case auto
    case kelvin(Int)
    /// A fixed preset chosen on the camera (Tageslicht, Bewölkt, …); not on the wheel.
    case preset(String)
}

/// A single drum for white balance: AWB is the first position, followed by colour
/// temperatures from warm (left) to cool (right) in 100 K steps.
struct WhiteBalanceWheelPanel: View {
    var current: WhiteBalanceChoice
    var kelvinRange: ClosedRange<Int> = 2500 ... 10000
    /// Changes whenever the camera values were re-read; the wheel then snaps to the real value.
    var revision = 0
    /// Called once per snapped change, never during a drag.
    var onCommit: (WhiteBalanceChoice) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var position = 0.0

    private var palette: WheelPalette { .forScheme(colorScheme) }

    /// Position 0 = AWB, then one position per 100 K. Raw value 0 = AWB, otherwise Kelvin.
    private var ticks: [ExposureScale.Tick] {
        let kelvins = stride(from: kelvinRange.lowerBound, through: kelvinRange.upperBound, by: 100)
        return [ExposureScale.Tick(raw: 0, position: 0, label: "AWB", isFullStop: true)]
            + kelvins.enumerated().map { i, k in
                ExposureScale.Tick(raw: UInt32(k), position: i + 2, label: "\(k)K", isFullStop: k % 500 == 0)
            }
    }

    /// Value under the marker; a camera preset stays shown until the wheel is turned.
    @State private var dragged = false

    private func live(_ ticks: [ExposureScale.Tick]) -> WhiteBalanceChoice {
        if case .preset = current, !dragged { return current }
        guard let raw = ticks.nearest(to: position)?.raw, raw != 0 else { return .auto }
        return .kelvin(Int(raw))
    }

    private func headerText(_ live: WhiteBalanceChoice) -> String {
        switch live {
        case .auto: return "Weißabgleich: Auto (AWB)"
        case .kelvin(let k): return "Weißabgleich: \(String(k)) K"
        case .preset(let name): return "Weißabgleich: \(name) (Voreinstellung)"
        }
    }

    var body: some View {
        let t = ticks
        let choice = live(t)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Circle()
                    .fill(swatch(for: choice))
                    .overlay(Circle().stroke(palette.frame))
                    .frame(width: 14, height: 14)
                Text(headerText(choice))
                    .font(.callout.monospacedDigit())
                Spacer()
            }
            ExposureWheel(title: "Weißabgleich", ticks: t, position: $position, locked: false, lockedHint: nil,
                          increase: .towardsRight, palette: palette) { raw in
                dragged = true
                onCommit(raw == 0 ? .auto : .kelvin(Int(raw)))
            }
            .background { CenterMarker(color: palette.marker).allowsHitTesting(false) }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
        .onChange(of: current, initial: true) { _, _ in sync(t) }
        .onChange(of: revision) { _, _ in sync(t) }
    }

    private func sync(_ t: [ExposureScale.Tick]) {
        dragged = false
        switch current {
        case .auto, .preset: position = 0
        case .kelvin(let k): position = Double(t.first { $0.raw == UInt32(k) }?.position ?? 0)
        }
    }

    /// Rough colour of a light source at the given temperature, for the swatch.
    private func swatch(for c: WhiteBalanceChoice) -> Color {
        guard case .kelvin(let k) = c else { return .gray.opacity(c == .auto ? 0.4 : 0.7) }
        let t = Double(k - 2500) / 7500 // 0 warm … 1 cool
        return Color(red: 1 - 0.35 * t, green: 0.72 + 0.2 * (1 - abs(t - 0.4)), blue: 0.45 + 0.55 * t)
    }
}

// MARK: - Sample data and design preview

enum ExposureSamples {
    static let shutterValues: [UInt32] = {
        let seconds: [Double] = [8, 6, 5, 4, 3.2, 2.5, 2, 1.6, 1.3, 1, 0.8, 0.6, 0.5, 0.4, 0.3]
        let fractions: [Double] = [4, 5, 6, 8, 10, 13, 15, 20, 25, 30, 40, 50, 60, 80, 100, 125, 160, 200, 250, 320,
                                   400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000]
        return seconds.map { 0x8000_0000 | UInt32($0 * 1000) } + fractions.map { UInt32($0 * 1000) }
    }()

    static let apertureValues: [UInt32] = [1.4, 1.6, 1.8, 2, 2.2, 2.5, 2.8, 3.2, 3.5, 4, 4.5, 5, 5.6, 6.3, 7.1, 8, 9, 10,
                                           11, 13, 14, 16, 18, 20, 22].map { UInt32(($0 * 10).rounded()) }

    static let isoValues: [UInt32] = [100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500,
                                      3200, 4000, 5000, 6400, 8000, 10000, 12800, 16000, 20000, 25600]
}

/// Window content for `-designPreview`: interactive panel plus a locked-aperture variant.
struct ExposureDesignPreview: View {
    @State private var shutter = WheelData(current: 50_000, allowed: ExposureSamples.shutterValues)
    @State private var aperture = WheelData(current: 56, allowed: ExposureSamples.apertureValues)
    @State private var iso = WheelData(current: 400, allowed: ExposureSamples.isoValues)
    @State private var lastCommit = "–"
    @State private var whiteBalance = WhiteBalanceChoice.auto

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Belichtung").font(.headline)
            ExposureWheelsPanel(shutter: shutter, aperture: aperture, iso: iso) { setting, raw in
                switch setting {
                case .shutter: shutter.current = raw
                case .aperture: aperture.current = raw
                case .iso: iso.current = raw
                default: break
                }
                lastCommit = "\(setting.label) → \(setting.format(raw))"
            }
            Text("Zuletzt an Kamera gesendet: \(lastCommit)")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text("Modus S (Blende gesperrt)").font(.headline)
            ExposureWheelsPanel(shutter: shutter, aperture: WheelData(current: 56, allowed: []), iso: iso) { _, _ in }

            Text("Weißabgleich").font(.headline)
                .padding(.top, 12)
            WhiteBalanceWheelPanel(current: whiteBalance) { choice in
                whiteBalance = choice
                lastCommit = choice == .auto ? "Weißabgleich → Auto" : "Weißabgleich → \(choice)"
            }

            AppearancePicker()
                .pickerStyle(.segmented)
                .frame(width: 340)
        }
        .padding(20)
        .frame(width: 520)
    }
}

#Preview("Belichtungsräder") {
    ExposureDesignPreview()
}
