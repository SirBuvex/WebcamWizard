import SwiftUI

/// Content of the menu "Effekte", generic over `LiveEffectKind`: every effect with a
/// `shortcutKey` as toggle (⌥⌘1 …), every connection burst "jetzt auslösen" (⌃⌥⌘1 …), the bursts
/// as "zufällig wiederkehrend", and "Alle Effekte aus" (⌥⌘0). The shortcuts work wherever the
/// sidebar is scrolled and while the main window is in the background of the app.
struct EffectsCommandItems: View {
    @ObservedObject var effects = LiveEffectsController.shared

    var body: some View {
        ForEach(LiveEffectKind.allCases.filter { $0.shortcutKey != nil }) { kind in
            Toggle(kind.displayLabel, isOn: effects.binding(kind).enabled)
                .appShortcut(AppShortcut.effectToggle(kind))
        }
        if !LiveEffectKind.connectionBursts.isEmpty {
            Divider()
            Section("Schlechte Verbindung – jetzt auslösen") {
                ForEach(LiveEffectKind.connectionBursts) { kind in
                    Button(kind.displayLabel) { effects.trigger(kind) }
                        .appShortcut(AppShortcut.effectTrigger(kind))
                }
            }
            Menu("Schlechte Verbindung – zufällig wiederkehrend") {
                ForEach(LiveEffectKind.connectionBursts) { kind in
                    Toggle(kind.displayLabel, isOn: effects.binding(kind).enabled)
                }
            }
        }
        Divider()
        Button("Alle Effekte aus") { effects.allOff() }
            .appShortcut(.effectsAllOff)
            .disabled(effects.shown.isEmpty)
    }
}
