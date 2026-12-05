import AppKit
import SwiftUI

/// Size of the tour window (fixed; the pages are laid out for it).
enum OnboardingMetrics {
    static let size = CGSize(width: 660, height: 580)
    static let illustrationHeight: CGFloat = 200
    static let cornerRadius: CGFloat = 22
    static let horizontalPadding: CGFloat = 36
}

/// The tour: one page at a time (illustration, title, text, points), footer with
/// "Nach Updates nicht mehr zeigen", page dots, Zurück / Weiter.
struct OnboardingView: View {
    @ObservedObject var state: OnboardingState
    /// Liquid Glass for the cards (macOS 26); false in offscreen renders, which cannot draw glass.
    var usesGlass = true
    var onClose: () -> Void = {}

    @AppStorage(OnboardingKeys.autoShowDisabled) private var autoShowDisabled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                OnboardingPageView(page: state.page, mode: state.mode, usesGlass: usesGlass,
                                   showSetup: { state.go(to: .setup) })
                    .id(state.page)
                    .transition(pageTransition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            .overlay(alignment: .topTrailing) {
                if !state.isLast {
                    Button("Überspringen") { onClose() }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .padding(.top, 14)
                        .padding(.trailing, 18)
                        .help("Tour schließen (Esc). Jederzeit wieder unter Hilfe › Funktionen vorstellen …")
                }
            }
            footer
        }
        .frame(width: OnboardingMetrics.size.width, height: OnboardingMetrics.size.height)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.86), value: state.page)
        .onChange(of: state.page) { _, page in
            AccessibilityNotification.Announcement("Seite \(page.rawValue + 1) von \(OnboardingPage.allCases.count): \(page.title(state.mode))").post()
        }
    }

    /// Slides in the direction of travel; with "Bewegung reduzieren" only a cross-fade.
    private var pageTransition: AnyTransition {
        if reduceMotion { return .opacity }
        let forward = state.direction >= 0
        return .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                           removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity))
    }

    private var footer: some View {
        ZStack {
            OnboardingPageDots(state: state)
            HStack {
                Toggle("Nach Updates nicht mehr zeigen", isOn: $autoShowDisabled)
                    .toggleStyle(.checkbox)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .help("Die Tour erscheint sonst einmal nach Updates mit neuen Funktionen. Jederzeit unter Hilfe › Funktionen vorstellen …")
                Spacer()
                if !state.isFirst {
                    Button("Zurück") { state.previous() }
                        .controlSize(.large)
                        .help("Vorige Seite (←)")
                }
                Button(state.isLast ? "Los geht’s" : "Weiter") {
                    if state.isLast { onClose() } else { state.next() }
                }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
                .onboardingProminentButton(glass: usesGlass)
                .help(state.isLast ? "Tour schließen (↩)" : "Nächste Seite (→ oder ↩)")
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }
}

/// Page dots: show where you are; a click jumps to the page.
struct OnboardingPageDots: View {
    @ObservedObject var state: OnboardingState

    var body: some View {
        HStack(spacing: 8) {
            ForEach(OnboardingPage.allCases) { page in
                Button { state.go(to: page) } label: {
                    Capsule()
                        .fill(page == state.page ? Color.accentColor : Color.secondary.opacity(0.35))
                        .frame(width: page == state.page ? 18 : 7, height: 7)
                        .contentShape(Rectangle().inset(by: -4))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Seite \(page.rawValue + 1) von \(OnboardingPage.allCases.count): \(page.title(state.mode))")
                .accessibilityAddTraits(page == state.page ? .isSelected : [])
                .help(page.title(state.mode))
            }
        }
    }
}

// MARK: - One page

struct OnboardingPageView: View {
    let page: OnboardingPage
    let mode: OnboardingMode
    var usesGlass = true
    var showSetup: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OnboardingIllustration(page: page, usesGlass: usesGlass, showSetup: showSetup)
                .frame(maxWidth: .infinity)
                .frame(height: OnboardingMetrics.illustrationHeight)
                .padding(.top, 44)

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(page.title(mode))
                        .font(.system(size: 26, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    if mode == .whatsNew, page.isNewInFeatureVersion {
                        Text("Neu in \(OnboardingKeys.featureVersion)")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.18), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Text(page.subtitle(mode))
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 24)

            if page == .setup {
                OnboardingSetupDetails()
                    .padding(.top, 16)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(page.points) { point in
                        OnboardingPointRow(point: point)
                    }
                }
                .padding(.top, 18)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, OnboardingMetrics.horizontalPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
    }
}

/// Symbol, text and (optional) shortcut key cap.
struct OnboardingPointRow: View {
    let point: OnboardingPoint
    var tint: Color = .accentColor

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: point.symbol)
                .font(.body.weight(.medium))
                .foregroundStyle(tint)
                .frame(width: 22)
            Text(point.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let shortcut = point.shortcut {
                OnboardingKeyCap(text: shortcut)
            }
        }
        .font(.body)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(point.accessibilityText)
    }
}

/// A shortcut drawn like a key.
struct OnboardingKeyCap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(.callout, design: .rounded).weight(.medium))
            .monospacedDigit()
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.primary.opacity(0.14)))
            .foregroundStyle(.secondary)
    }
}

// MARK: - Setup page

/// Status of the virtual camera and what to do when it is not active.
struct OnboardingSetupDetails: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var installer: ExtensionInstaller
    @Environment(\.openSettings) private var openSettings

    /// Login Items & Extensions in System Settings (camera extensions are listed there).
    static let systemSettingsURL = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.sinkConnected {
                OnboardingPointRow(point: OnboardingPoint("checkmark.circle.fill", "Virtuelle Kamera aktiv"), tint: .green)
                OnboardingPointRow(point: OnboardingPoint("video", "In Zoom, Teams, Discord & Co. die Kamera „\(LumixCamShared.deviceName) …“ wählen"))
            } else {
                Label {
                    Text(installer.needsApproval ? "Virtuelle Kamera wartet auf Freigabe" : "Virtuelle Kamera nicht aktiv")
                        .fontWeight(.semibold)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                Text("Freigeben unter Systemeinstellungen › Allgemein › Anmeldeobjekte & Erweiterungen › Kameraerweiterungen › „\(LumixCamShared.deviceName)“.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button("Systemeinstellungen …") { NSWorkspace.shared.open(Self.systemSettingsURL) }
                        .help("Öffnet Anmeldeobjekte & Erweiterungen in den Systemeinstellungen.")
                    Button("Einstellungen …") {
                        SettingsTab.virtualCamera.select()
                        openSettings()
                    }
                    .help("Einstellungen › Virtuelle Kamera: Status, Installieren, Entfernen")
                }
            }
            Text("Diese Tour gibt es jederzeit wieder unter Hilfe › Funktionen vorstellen …")
                .font(.callout)
                .foregroundStyle(.tertiary)
                .padding(.top, 4)
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Glass helpers

extension View {
    /// Card background: Liquid Glass on macOS 26 (if `glass`), else a material with a hairline.
    @ViewBuilder
    func onboardingCard(glass: Bool, cornerRadius: CGFloat = OnboardingMetrics.cornerRadius) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if glass, #available(macOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.thinMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.08)))
        }
    }

    /// Glass prominent button on macOS 26 (if `glass`), bordered prominent otherwise.
    @ViewBuilder
    func onboardingProminentButton(glass: Bool) -> some View {
        if glass, #available(macOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }
}
