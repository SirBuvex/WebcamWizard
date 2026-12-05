import SwiftUI

/// Render jobs of the settings window (`scripts/render-ui.sh <folder> settings`): every tab of
/// `AppSettingsView` on its own (the tab is chosen through its `@AppStorage` key, so the real
/// TabView is drawn).
extension UIRenderJob {
    static var settingsJobs: [UIRenderJob] {
        [
            settings(.source, "lumix", scenario: .lumixLive, height: 400, appearances: [.light, .dark]),
            settings(.source, "lumix-problem", scenario: .lumixLive, height: 420) { model in
                model.connectionProblem = "Kamera antwortet nicht – USB-Modus „PC(Tether)“ prüfen."
            },
            settings(.source, "lumix-nicht-verbunden", scenario: .nothingConnected, height: 340),
            settings(.source, "webcam", scenario: .webcamLive, height: 380),
            settings(.output, "standard", scenario: .lumixLive, height: 640, appearances: [.light, .dark]),
            // Custom camera B chosen with invalid input.
            settings(.output, "ungueltig", scenario: .lumixFreeze, height: 680) { model in
                model.customBRatioWidth = 0
                model.outputAspect = LumixCamShared.CustomSlot.b.key
            },
            settings(.virtualCamera, "aktiv", scenario: .lumixLive, height: 220),
            settings(.virtualCamera, "nicht-aktiv", scenario: .nothingConnected, height: 240, appearances: [.light, .dark]),
            settings(.appearance, "standard", scenario: .lumixLive, height: 580, appearances: [.light, .dark]),
        ]
    }

    private static func settings(_ tab: SettingsTab, _ variant: String, scenario: PreviewScenario, height: CGFloat,
                                 appearances: [Appearance] = [.light],
                                 prepare: @escaping @MainActor (AppModel) -> Void = { _ in }) -> UIRenderJob {
        UIRenderJob("settings-\(tab.rawValue)-\(variant)", size: CGSize(width: AppSettingsView.width, height: height),
                    scenario: scenario, appearances: appearances) { model in
            prepare(model)
            tab.select()
            return AnyView(AppSettingsView())
        }
    }
}
