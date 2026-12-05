import AppKit
import SwiftUI

/// The picture on top of each page: app icon, or a small scene drawn from shapes, SF Symbols and
/// the app's own components (status badge, menu bar symbol, effect symbols). Decorative only
/// (hidden from VoiceOver); loops are gentle and stop with "Bewegung reduzieren".
struct OnboardingIllustration: View {
    let page: OnboardingPage
    var usesGlass = true
    var showSetup: () -> Void = {}

    var body: some View {
        Group {
            switch page {
            case .welcome: WelcomeIllustration(usesGlass: usesGlass, showSetup: showSetup)
            case .formats: FormatsIllustration()
            case .freeze: FreezeIllustration()
            case .effects: EffectsIllustration()
            case .inCall: InCallIllustration(usesGlass: usesGlass)
            case .setup: SetupIllustration()
            }
        }
    }
}

// MARK: - Building blocks

/// A tiny camera picture: warm backdrop, a person, a lamp. Same look on every page.
struct MiniPicture: View {
    var dimmed = false

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [Color(red: 0.98, green: 0.80, blue: 0.55), Color(red: 0.86, green: 0.47, blue: 0.40)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                // Window light at the back.
                RoundedRectangle(cornerRadius: h * 0.04)
                    .fill(Color.white.opacity(0.28))
                    .frame(width: geo.size.width * 0.22, height: h * 0.42)
                    .offset(x: geo.size.width * 0.28, y: -h * 0.38)
                Image(systemName: "person.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(height: h * 0.74)
                    .foregroundStyle(Color(red: 0.30, green: 0.20, blue: 0.28).opacity(0.85))
                    .offset(y: h * 0.06)
            }
            .saturation(dimmed ? 0.3 : 1)
        }
        .clipped()
    }
}

/// Runs `phases` in a loop unless "Bewegung reduzieren" is on (then shows `still`).
struct OnboardingLoop<Phase: Equatable, Content: View>: View {
    let phases: [Phase]
    let still: Phase
    var interval: Double = 1.6
    @ViewBuilder let content: (Phase) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.onboardingStill) private var stillPictures

    var body: some View {
        if reduceMotion || stillPictures {
            content(still)
        } else {
            PhaseAnimator(phases) { phase in
                content(phase)
            } animation: { _ in
                .easeInOut(duration: 0.6).delay(interval)
            }
        }
    }
}

// MARK: - Pages

private struct WelcomeIllustration: View {
    let usesGlass: Bool
    let showSetup: () -> Void
    @EnvironmentObject var model: AppModel
    @State private var appeared = false
    /// The virtual camera connects a few seconds after launch: no hint before that.
    @State private var settled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotionSetting
    @Environment(\.onboardingStill) private var still
    private var reduceMotion: Bool { reduceMotionSetting || still }

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Color.accentColor.opacity(0.35), .clear], center: .center,
                                         startRadius: 10, endRadius: 110))
                    .frame(width: 220, height: 220)
                Image(nsImage: NSApplication.shared.applicationIconImage ?? NSImage())
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 148, height: 148)
                    .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
                    .scaleEffect(appeared || reduceMotion ? 1 : 0.86)
                    .opacity(appeared || reduceMotion ? 1 : 0)
            }
            .frame(height: 160)
            .accessibilityHidden(true)
            if !model.sinkConnected, settled || model.isPreview {
                Button(action: showSetup) {
                    Label("Virtuelle Kamera noch nicht aktiv – zur Einrichtung", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.orange)
                .help("Springt zur letzten Seite: Kamera-Erweiterung freigeben.")
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7).delay(0.1)) { appeared = true }
        }
        .task {
            try? await Task.sleep(for: .seconds(4))
            settled = true
        }
    }
}

/// A 16:9 picture whose passe-partout steps through 16:9 → 4:3 → 1:1.
private struct FormatsIllustration: View {
    private static let formats: [(label: String, ratio: CGFloat)] = [("16:9", 16 / 9), ("4:3", 4 / 3), ("1:1", 1)]

    var body: some View {
        OnboardingLoop(phases: [0, 1, 2], still: 1) { index in
            let format = Self.formats[index]
            let width: CGFloat = 320, height: CGFloat = 180
            let inner = min(width, height * format.ratio)
            ZStack {
                MiniPicture()
                HStack(spacing: 0) {
                    Rectangle().fill(Color.black.opacity(0.88)).frame(width: (width - inner) / 2)
                    Spacer(minLength: 0)
                    Rectangle().fill(Color.black.opacity(0.88)).frame(width: (width - inner) / 2)
                }
                VStack {
                    HStack {
                        Spacer()
                        Text(format.label)
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.55), in: Capsule())
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                    }
                    Spacer()
                }
                .padding(10)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
        }
        .accessibilityHidden(true)
    }
}

/// Picture with the real status badge switching LIVE ↔ FREEZE, gallery thumbnails below.
private struct FreezeIllustration: View {
    var body: some View {
        OnboardingLoop(phases: [false, true], still: true, interval: 1.4) { frozen in
            VStack(spacing: 10) {
                ZStack(alignment: .topLeading) {
                    MiniPicture(dimmed: false)
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(frozen ? LiveTint.freeze : LiveTint.live, lineWidth: 3)
                        }
                    SendStatusBadge(status: SendStatus(sourceName: PreviewScenario.cameraName, isFreeze: frozen), size: .compact)
                        .padding(8)
                }
                .frame(width: 260, height: 146)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                HStack(spacing: 6) {
                    ForEach(1 ... 6, id: \.self) { n in
                        ZStack(alignment: .bottomLeading) {
                            MiniPicture(dimmed: n % 2 == 0)
                            Text("\(n)")
                                .font(.system(size: 9, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(3)
                        }
                        .frame(width: 44, height: 25)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(frozen && n == 1 ? LiveTint.freeze : Color.primary.opacity(0.12), lineWidth: frozen && n == 1 ? 2 : 1)
                        }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Picture with a glitch (colour fringes, scan lines), the effect symbols in a row below.
private struct EffectsIllustration: View {
    private static let kinds: [LiveEffectKind] = [.connPermanent, .glitch, .vhs, .freezeFake, .lowResolution]

    var body: some View {
        OnboardingLoop(phases: [0, 1, 2], still: 1, interval: 0.9) { phase in
            VStack(spacing: 12) {
                ZStack {
                    MiniPicture()
                    if phase > 0 {
                        MiniPicture()
                            .colorMultiply(Color(red: 1, green: 0.2, blue: 0.5))
                            .opacity(0.45)
                            .offset(x: phase == 1 ? 6 : -4)
                            .blendMode(.screen)
                        ScanLines().opacity(0.22)
                        Rectangle()
                            .fill(Color.white.opacity(0.35))
                            .frame(height: 8)
                            .offset(y: phase == 1 ? -30 : 40)
                    }
                }
                .frame(width: 260, height: 136)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(LiveTint.effect, lineWidth: phase > 0 ? 3 : 0)
                }
                HStack(spacing: 8) {
                    ForEach(Array(Self.kinds.enumerated()), id: \.offset) { index, kind in
                        let on = phase > 0 && (index == 1 || (phase == 2 && index == 2))
                        Image(systemName: kind.systemImage)
                            .font(.system(size: 14, weight: .medium))
                            .frame(width: 34, height: 26)
                            .background(on ? LiveTint.effect : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .foregroundStyle(on ? Color.white : Color.secondary)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct ScanLines: View {
    var body: some View {
        Canvas { context, size in
            var y: CGFloat = 0
            while y < size.height {
                context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.black))
                y += 3
            }
        }
    }
}

/// A slice of the menu bar with the real WebcamWizard symbol and, below it, the floating controls.
private struct InCallIllustration: View {
    let usesGlass: Bool
    private static let states: [MenuBarSymbolState] = [.live, .freeze, .effect]

    var body: some View {
        OnboardingLoop(phases: [0, 1, 2], still: 1, interval: 1.3) { index in
            let state = Self.states[index]
            VStack(spacing: 14) {
                // Menu bar slice.
                HStack(spacing: 14) {
                    Spacer()
                    Image(systemName: "wifi")
                    Image(systemName: "battery.75percent")
                    Image(nsImage: MenuBarSymbol.image(for: state))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    Text("Do. 14:02")
                        .font(.system(size: 12, weight: .medium))
                }
                .font(.system(size: 13))
                .foregroundStyle(.primary.opacity(0.8))
                .padding(.horizontal, 14)
                .frame(width: 360, height: 26)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                // Floating controls.
                HStack(spacing: 10) {
                    SendStatusBadge(status: SendStatus(sourceName: PreviewScenario.cameraName, isFreeze: state == .freeze,
                                                       activeEffects: state == .effect ? [.glitch] : []),
                                    size: .compact)
                    Spacer(minLength: 4)
                    HStack(spacing: 4) {
                        ForEach(1 ... 3, id: \.self) { n in
                            MiniPicture(dimmed: n == 2)
                                .frame(width: 34, height: 20)
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                        }
                    }
                    Image(systemName: state == .freeze ? "play.fill" : "pause.fill")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 30, height: 24)
                        .background(state == .freeze ? LiveTint.freeze : Color.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .foregroundStyle(state == .freeze ? Color.white : Color.primary)
                }
                .padding(12)
                .frame(width: 330)
                .onboardingCard(glass: usesGlass, cornerRadius: 16)
                .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Camera symbol with the state of the virtual camera.
private struct SetupIllustration: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            Circle()
                .fill((model.sinkConnected ? Color.green : Color.orange).opacity(0.14))
                .frame(width: 170, height: 170)
            Image(systemName: "video.fill")
                .font(.system(size: 72, weight: .regular))
                .foregroundStyle(Color.primary.opacity(0.75))
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: model.sinkConnected ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 34, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, model.sinkConnected ? Color.green : Color.orange)
                        .offset(x: 14, y: 12)
                }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.sinkConnected ? "Virtuelle Kamera aktiv" : "Virtuelle Kamera nicht aktiv")
    }
}
