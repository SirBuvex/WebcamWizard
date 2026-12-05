import SwiftUI

/// Sidebar tab "Effekte", generic over `LiveEffectKind.allCases`: every permanent effect as a row
/// (on/off with shortcut; when on: strength, frequency, "Schwankend"), the bursts of
/// `connectionBursts` in the group "Schlechte Verbindung" with "jetzt auslösen", and "Alle aus".
struct EffectsTab: View {
    @ObservedObject var effects = LiveEffectsController.shared
    /// Same key as the old effects section, so the folded state carries over.
    @AppStorage("liveEffect.connectionGroupExpanded") private var connectionExpanded = false

    private var continuous: [LiveEffectKind] {
        LiveEffectKind.allCases.filter { !LiveEffectKind.connectionBursts.contains($0) }
    }

    var body: some View {
        Form {
            Section {
                ForEach(continuous) { kind in
                    EffectSettingRow(kind: kind)
                }
            } header: {
                HStack {
                    Text("Dauereffekte")
                    Spacer()
                    EffectsAllOffButton()
                }
            } footer: {
                Text("Beim Start der App sind alle Effekte aus.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("Effekte wirken auf das gesendete Bild (vor dem Passe-partout), für jede Quelle und auch während eines Freeze.")
            }

            if !LiveEffectKind.connectionBursts.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $connectionExpanded) {
                        ForEach(LiveEffectKind.connectionBursts) { kind in
                            BurstSettingRow(kind: kind)
                        }
                    } label: {
                        let on = LiveEffectKind.connectionBursts.filter { effects.shown.contains($0) }.count
                        HStack {
                            Label("Schlechte Verbindung", systemImage: "antenna.radiowaves.left.and.right.slash")
                            Spacer()
                            if on > 0 {
                                Text("\(on) aktiv").font(.caption.weight(.semibold)).foregroundStyle(LiveTint.effect)
                            }
                        }
                    }
                    .help("Ausbrüche: Hänger auf dem aktuellen Bild, dann Artefakte, dann sauber zurück. Eingeschaltet zufällig wiederkehrend – oder einmal mit dem Blitz „jetzt auslösen“.")
                } header: {
                    Text("Ausbrüche")
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// "Alle aus" (⌥⌘0), disabled with a reason when nothing is on.
struct EffectsAllOffButton: View {
    @ObservedObject var effects = LiveEffectsController.shared

    var body: some View {
        Button("Alle aus") { effects.allOff() }
            .buttonStyle(.borderless)
            .font(.caption)
            .disabled(effects.shown.isEmpty)
            .help(effects.shown.isEmpty ? "Kein Effekt aktiv"
                                        : "Alle Effekte aus, laufende Ausbrüche brechen ab – \(AppShortcut.effectsAllOff.label)")
    }
}

/// A permanent effect: on/off with shortcut; when on: description, strength, frequency (for
/// "Schlechte Auflösung" only with "Schwankend").
private struct EffectSettingRow: View {
    let kind: LiveEffectKind
    @ObservedObject var effects = LiveEffectsController.shared

    var body: some View {
        let setting = effects.binding(kind)
        Toggle(isOn: setting.enabled) {
            HStack {
                Label(kind.displayLabel, systemImage: kind.systemImage)
                Spacer()
                Text(kind.shortcutLabel).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
        }
        .help(kind.summary + (kind.shortcutLabel.isEmpty ? "" : " Umschalten mit \(kind.shortcutLabel)."))
        if setting.wrappedValue.enabled {
            EffectPercentSlider(title: "Stärke", value: setting.strength)
                .help(kind == .lowResolution ? "Wie weit die Auflösung heruntergeregelt ist: von etwa 720p (0 %) bis etwa 144p (100 %)."
                                             : "Wie stark der Effekt ist.")
            if kind == .lowResolution {
                Toggle("Schwankend", isOn: setting.fluctuating)
                    .help("Die Auflösung wechselt in Stufen, wie bei einer adaptiven Bitrate: plötzlich schlechter, langsam wieder besser.")
                if setting.wrappedValue.fluctuating {
                    EffectPercentSlider(title: "Häufigkeit", value: setting.frequency)
                        .help(kind.frequencyHelp)
                }
            } else {
                EffectPercentSlider(title: "Häufigkeit", value: setting.frequency)
                    .help(kind.frequencyHelp)
            }
        }
    }
}

/// A burst effect: on/off (random bursts), "jetzt auslösen" with shortcut; folded: strength and
/// frequency.
private struct BurstSettingRow: View {
    let kind: LiveEffectKind
    @ObservedObject var effects = LiveEffectsController.shared
    @State private var expanded = false

    var body: some View {
        let setting = effects.binding(kind)
        let permanent = kind == .connBreakdown && setting.wrappedValue.permanent
        DisclosureGroup(isExpanded: $expanded) {
            if kind == .connBreakdown {
                Toggle("Dauerhaft", isOn: setting.permanent)
                    .help("Nach dem Einbruch bleibt die Verbindung instabil schlecht (Qualität pumpt, Drops, Hänger, mal eine Stufe tiefer, mal eine höher), bis du sie mit \(kind.triggerLabel) oder dem Schalter beendest – anders als „Schlechte Auflösung“ (\(LiveEffectKind.lowResolution.shortcutLabel)), die ruhig heruntergeregelt bleibt.")
            }
            EffectPercentSlider(title: "Stärke", value: setting.strength)
                .help(kind == .connBreakdown
                    ? "Wie tief die Auflösung fällt (etwa 360p bei 0 % bis 144p bei 100 %), wie lang die Hänger sind und wie lange es schlecht bleibt."
                    : "Wie heftig und wie lang ein Ausbruch ist (0,6 s bei 0 % bis 2,5 s bei 100 %).")
            EffectPercentSlider(title: "Häufigkeit", value: setting.frequency)
                .help(kind.frequencyHelp + " Nur wenn der Effekt eingeschaltet ist.")
        } label: {
            HStack(spacing: 6) {
                Toggle(isOn: setting.enabled) {
                    Label(kind.displayLabel, systemImage: kind.systemImage).lineLimit(1)
                }
                .help(permanent ? "\(kind.summary) Eingeschaltet: bricht ein und bleibt instabil, bis du ausschaltest; dann erholt sie sich in Stufen."
                                : "\(kind.summary) Eingeschaltet: Ausbrüche in zufälligen Abständen.")
                Spacer(minLength: 4)
                Button {
                    effects.trigger(kind)
                } label: {
                    Image(systemName: effects.firing.contains(kind) || (permanent && setting.wrappedValue.enabled) ? "bolt.fill" : "bolt")
                }
                .buttonStyle(.borderless)
                .help((permanent ? "Dauerhaften Einbruch starten bzw. beenden" : "Jetzt einmal auslösen")
                      + (kind.triggerLabel.isEmpty ? "" : " – \(kind.triggerLabel)"))
                .accessibilityLabel("\(kind.displayLabel) jetzt auslösen")
                Text(kind.triggerLabel).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
        }
    }
}

private struct EffectPercentSlider: View {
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
