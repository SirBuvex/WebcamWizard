import SwiftUI

/// Sidebar tab "Effekte", generic over `LiveEffectKind.allCases`: every permanent effect as a row
/// (on/off with shortcut; when on: strength, frequency, "Schwankend"), the bursts of
/// `connectionBursts` in the group "Schlechte Verbindung" with "jetzt auslösen", and "Alle aus".
struct EffectsTab: View {
    @ObservedObject var effects = LiveEffectsController.shared
    /// Same key as the old effects section, so the folded state carries over.
    @AppStorage("liveEffect.connectionGroupExpanded") private var connectionExpanded = false
    /// Bursts whose options start unfolded (for renders; the app starts with all folded).
    var expandedBursts: Set<LiveEffectKind> = []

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
                            BurstSettingRow(kind: kind, initiallyExpanded: expandedBursts.contains(kind))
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
            if kind == .lowBitrate {
                // Left: little bitrate (the setting stores it as strength, 1 = 50 kbit/s).
                BitrateSlider(title: "Bitrate", position: Binding(get: { 1 - setting.wrappedValue.strength },
                                                                  set: { setting.wrappedValue.strength = 1 - $0 }))
                    .help(kind.strengthHelp)
            } else {
                EffectPercentSlider(title: "Stärke", value: setting.strength)
                    .help(kind.strengthHelp)
            }
            if kind == .lowResolution || kind == .lowBitrate {
                Toggle("Schwankend", isOn: setting.fluctuating)
                    .help(kind == .lowBitrate
                          ? "Die Bitrate wandert zufällig um den eingestellten Wert (etwa halb bis anderthalb so viel) und bricht ab und zu kurz ein."
                          : "Die Auflösung wechselt in Stufen, wie bei einer adaptiven Bitrate: plötzlich schlechter, langsam wieder besser.")
                if setting.wrappedValue.fluctuating {
                    EffectPercentSlider(title: "Häufigkeit", value: setting.frequency)
                        .help(kind.frequencyHelp)
                }
            } else if kind.hasFrequency {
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
    @State private var expanded: Bool

    init(kind: LiveEffectKind, initiallyExpanded: Bool = false) {
        self.kind = kind
        _expanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        let setting = effects.binding(kind)
        DisclosureGroup(isExpanded: $expanded) {
            EffectPercentSlider(title: "Stärke", value: setting.strength)
                .help(kind.strengthHelp)
            EffectPercentSlider(title: "Häufigkeit", value: setting.frequency)
                .help(kind.frequencyHelp + " Nur wenn der Effekt eingeschaltet ist.")
            if kind == .connDatamosh {
                DatamoshOptionsRows()
            }
            if kind == .connMissingKeyframe {
                let n = setting.wrappedValue.skippedKeyframes
                let seconds = KeyframeLossRun.keyframeInterval(strength: setting.wrappedValue.strength) * Double(n)
                Stepper(value: setting.skippedKeyframes, in: KeyframeLossRun.skippedRange) {
                    LabeledContent("Übersprungene Keyframes") {
                        Text("\(n) · ≈ \(seconds.formatted(.number.precision(.fractionLength(1)))) s")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                .help("So viele Keyframes fehlen nacheinander: das Bild bleibt so viele Keyframe-Abstände (aus der Stärke, etwa 0,8–3,5 s je Abstand) auf falscher Referenz und wird erst mit dem nächsten ankommenden Keyframe schlagartig sauber.")
            }
        } label: {
            HStack(spacing: 6) {
                Toggle(isOn: setting.enabled) {
                    Label(kind.displayLabel, systemImage: kind.systemImage).lineLimit(1)
                }
                .help("\(kind.summary) Eingeschaltet: Ausbrüche in zufälligen Abständen.")
                Spacer(minLength: 4)
                Button {
                    effects.trigger(kind)
                } label: {
                    Image(systemName: effects.firing.contains(kind) ? "bolt.fill" : "bolt")
                }
                .buttonStyle(.borderless)
                .help("Jetzt einmal auslösen" + (kind.triggerLabel.isEmpty ? "" : " – \(kind.triggerLabel)"))
                .accessibilityLabel("\(kind.displayLabel) jetzt auslösen")
                Text(kind.triggerLabel).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
        }
    }
}

/// Bitrate on a log scale, shown in kbit/s: position 0 … 1 = 50 kbit/s … 3 Mbit/s.
struct BitrateSlider: View {
    let title: String
    @Binding var position: Double

    var body: some View {
        LabeledContent {
            HStack {
                Slider(value: $position, in: 0 ... 1)
                Text(LowBitrateCodec.label(kbps: LowBitrateCodec.kbps(strength: 1 - position)))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(width: 72, alignment: .trailing)
            }
        } label: {
            Text(title)
        }
    }
}

struct EffectPercentSlider: View {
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

/// Options of the datamosh (style; for the codec styles Mosh-Dauer and Bitrate, plus delta
/// repeats or packet loss), one setting for the burst ⌃⌥⌘5 and the freeze transition "Datamosh".
struct DatamoshOptionsRows: View {
    @AppStorage(DatamoshOptions.styleKey) private var style = DatamoshStyle.classic
    @AppStorage(DatamoshOptions.smearDurationKey) private var smearDuration = DatamoshOptions.smearDurationDefault
    @AppStorage(DatamoshOptions.duplicatesKey) private var duplicates = DatamoshOptions.current.duplicates
    @AppStorage(DatamoshOptions.bitrateKey) private var bitrate = 0.5
    @AppStorage(DatamoshOptions.corruptKey) private var corrupt = 0.4
    @AppStorage(DatamoshOptions.lossBurstKey) private var lossBurst = 0.5
    @AppStorage(DatamoshOptions.lossSlicesKey) private var lossSlices = false
    @AppStorage(DatamoshOptions.lossVectorsKey) private var lossVectors = 0.5
    @AppStorage(DatamoshOptions.lossColorKey) private var lossColor = 0.3
    @AppStorage(DatamoshOptions.lossKeyframesKey) private var lossKeyframes = true
    /// In the freeze transition the mosh ends with the transition at the latest.
    var inTransition = false

    var body: some View {
        // The bitrate first: it alone already changes the look a lot.
        BitrateSlider(title: "Bitrate", position: $bitrate)
            .disabled(!style.usesCodec)
            .help(style.usesCodec
                  ? "Wenig Bitrate: kleine Korrekturen gehen verloren, das alte Bild bleibt länger stehen und die Blöcke werden gröber. Viel Bitrate: die Änderungen malen das Bild schneller nach."
                  : "Gilt nicht für „Farbschlieren“ (ohne Codec-Emulation).")
        Picker("Datamosh-Stil", selection: $style) {
            ForEach(DatamoshStyle.allCases) { Text($0.label).tag($0) }
        }
        .help("Gilt für den Ausbruch „Datamosh“ und den Freeze-Übergang „Datamosh“.")
        TransitionSummary(text: style.summary)
        if style == .smear {
            Stepper(value: $duplicates, in: DatamoshOptions.duplicatesRange) {
                LabeledContent("Wiederholungen") {
                    Text("\(duplicates)×").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .help("Wie oft jeder Delta-Frame zusätzlich dekodiert wird (Duplicate Delta Frames / Overdelta): mehr heißt die Bewegung wird öfter angewendet, die Pixel fließen weiter und blühen stärker auf.")
        }
        if style == .blocks {
            EffectPercentSlider(title: "Paketverlust", value: $corrupt)
                .help("Wie viel verloren geht: wie oft die Leitung schlecht wird, wie viele Pakete dann je Bild fehlen, wie weit falsche Vektoren springen und wie oft das Bild stockt. Bei 100 % fehlt fast ständig ein großer Teil des Bilds.")
            EffectPercentSlider(title: "Verlust-Bursts", value: $lossBurst)
                .help("Wie gehäuft die Verluste kommen: wenig – einzelne Pakete verteilt; viel – lange schlechte Phasen mit vielen Paketen am Stück.")
            EffectPercentSlider(title: "Falsche Vektoren", value: $lossVectors)
                .help("Wie der Decoder verlorene Blöcke verdeckt: 0 % – sie frieren ein (alte Blockreihen bleiben stehen), 100 % – sie landen mit völlig falschen Bewegungsvektoren an falscher Stelle.")
            EffectPercentSlider(title: "Farbfehler", value: $lossColor)
                .help("Wie oft verlorene Pakete kräftige Farbfehler hinterlassen (bunte Blöcke, die bis zum nächsten Keyframe bleiben). 0 %: nur leichte Farbdrift.")
            Toggle("Ganze Bildstreifen (Slices)", isOn: $lossSlices)
                .help("Statt Läufen von Makroblöcken gehen ganze Bildstreifen (1–5 Makroblockzeilen über die volle Breite) verloren.")
            Toggle("Kaputte Keyframes", isOn: $lossKeyframes)
                .help("Die nächsten zwei Keyframes (je nach Mosh-Dauer) kommen beschädigt an: nur ein Teil der Streifen wird sauber, der Rest behält die Fehler. Erst der dritte Keyframe macht das Bild sauber – der Ausbruch dauert dann dreimal die Mosh-Dauer.")
        }
        if style.usesCodec {
            LabeledContent {
                HStack {
                    Slider(value: $smearDuration, in: DatamoshOptions.smearDurationRange)
                    Text(smearDuration.formatted(.number.precision(.fractionLength(1))) + " s")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
            } label: {
                Text("Mosh-Dauer")
                    .onTapGesture(count: 2) { smearDuration = DatamoshOptions.smearDurationDefault }
            }
            .help((style == .blocks && lossKeyframes ? "Abstand der Keyframes (die ersten zwei kommen beschädigt an). " : "")
                  + "Wie lange es bis zum nächsten Keyframe dauert, der das Bild sauber macht"
                  + (inTransition ? " – im Übergang höchstens bis kurz vor seinem Ende." : ". Der Ausbruch wird so lang wie nötig.")
                  + " Doppelklick: \(DatamoshOptions.smearDurationDefault.formatted(.number.precision(.fractionLength(1)))) s")
        }
    }
}
