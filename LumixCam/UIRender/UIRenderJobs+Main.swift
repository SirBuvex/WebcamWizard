import SwiftUI

/// Render jobs of the main window (`scripts/render-ui.sh <folder> main`).
///
/// The window toolbar does not exist in the offscreen window, so the window jobs draw its
/// controls as a row on top (`MainWindowContent(showsToolbarRow:)`).
extension UIRenderJob {
    static var mainJobs: [UIRenderJob] {
        let large = CGSize(width: 1400, height: 860)
        let small = CGSize(width: 1000, height: 680)
        let column = CGSize(width: 380, height: 1900)
        return [
            UIRenderJob("main-window-lumix-live-1400", size: large, scenario: .lumixLive,
                        appearances: [.light, .dark]) { _ in AnyView(MainWindowContent(showsToolbarRow: true)) },
            UIRenderJob("main-window-lumix-freeze-1400", size: large, scenario: .lumixFreeze,
                        appearances: [.light, .dark]) { _ in AnyView(MainWindowContent(showsToolbarRow: true)) },
            UIRenderJob("main-window-lumix-live-1000", size: small, scenario: .lumixLive) { _ in
                AnyView(MainWindowContent(showsToolbarRow: true))
            },
            UIRenderJob("main-window-lumix-freeze-1000", size: small, scenario: .lumixFreeze) { _ in
                AnyView(MainWindowContent(showsToolbarRow: true, sidebarTab: .freeze))
            },
            UIRenderJob("main-window-webcam-live-1400", size: large, scenario: .webcamLive) { _ in
                AnyView(MainWindowContent(showsToolbarRow: true))
            },
            UIRenderJob("main-window-webcam-freeze-1000", size: small, scenario: .webcamFreeze) { _ in
                AnyView(MainWindowContent(showsToolbarRow: true))
            },
            UIRenderJob("main-window-nothing-connected-1000", size: small, scenario: .nothingConnected) { _ in
                AnyView(MainWindowContent(showsToolbarRow: true))
            },
            UIRenderJob("main-window-log-1000", size: small, scenario: .lumixLive) { _ in
                AnyView(MainWindowContent(showsToolbarRow: true, forcesLog: true))
            },
            UIRenderJob("main-toolbar", size: CGSize(width: 1100, height: 52), scenario: .lumixFreeze,
                        appearances: [.light, .dark]) { _ in AnyView(MainToolbarRow()) },
            // The toolbar per send status (LIVE, FREEZE, each without and with one effect).
            UIRenderJob("main-toolbar-live", size: CGSize(width: 1100, height: 52), scenario: PreviewScenario(),
                        appearances: [.light, .dark]) { _ in AnyView(MainToolbarRow()) },
            UIRenderJob("main-toolbar-freeze", size: CGSize(width: 1100, height: 52), scenario: PreviewScenario(freeze: .still),
                        appearances: [.light, .dark]) { _ in AnyView(MainToolbarRow()) },
            UIRenderJob("main-toolbar-live-effekt", size: CGSize(width: 1100, height: 52), scenario: PreviewScenario(effects: [.vhs]),
                        appearances: [.light, .dark]) { _ in AnyView(MainToolbarRow()) },
            UIRenderJob("main-toolbar-freeze-effekt", size: CGSize(width: 1100, height: 52),
                        scenario: PreviewScenario(freeze: .still, effects: [.vhs]),
                        appearances: [.light, .dark]) { _ in AnyView(MainToolbarRow()) },

            // The fixed live header of the sidebar with passe-partout off and on: the switch must
            // stay at the same place although the format menu's title gets longer.
            UIRenderJob("main-sidebar-header-passepartout-aus", size: CGSize(width: 380, height: 260),
                        scenario: PreviewScenario(passepartout: false)) { _ in AnyView(SidebarLiveHeader()) },
            UIRenderJob("main-sidebar-header-passepartout-an", size: CGSize(width: 380, height: 260),
                        scenario: PreviewScenario(passepartout: true)) { _ in AnyView(SidebarLiveHeader()) },

            // The sidebar per tab as one long column (the real one scrolls below the live header).
            UIRenderJob("main-sidebar-kamera-lumix", size: column, scenario: .lumixLive) { _ in
                AnyView(Sidebar(fixedTab: .camera))
            },
            UIRenderJob("main-sidebar-kamera-webcam", size: CGSize(width: 380, height: 900), scenario: .webcamLive) { _ in
                AnyView(Sidebar(fixedTab: .camera))
            },
            UIRenderJob("main-sidebar-kamera-ohne", size: CGSize(width: 380, height: 900), scenario: .nothingConnected) { _ in
                AnyView(Sidebar(fixedTab: .camera))
            },
            UIRenderJob("main-sidebar-bild", size: CGSize(width: 380, height: 1100), scenario: .lumixLive) { _ in
                AnyView(Sidebar(fixedTab: .image))
            },
            UIRenderJob("main-sidebar-passepartout", size: CGSize(width: 380, height: 1100), scenario: .lumixLive,
                        appearances: [.light, .dark]) { _ in
                AnyView(Sidebar(fixedTab: .passepartout))
            },
            UIRenderJob("main-sidebar-freeze", size: column, scenario: .lumixLoopFreeze,
                        appearances: [.light, .dark]) { _ in
                AnyView(Sidebar(fixedTab: .freeze).onAppear {
                    UserDefaults.standard.set(true, forKey: "freezeLoopFineTuningExpanded")
                })
            },
            UIRenderJob("main-sidebar-effekte", size: column, scenario: .lumixFreeze) { _ in
                AnyView(Sidebar(fixedTab: .effects).onAppear {
                    UserDefaults.standard.set(true, forKey: "liveEffect.connectionGroupExpanded")
                })
            },
            // Tab "Effekte" with the burst "Datamosh" unfolded: style picker with the smear sliders.
            UIRenderJob("main-sidebar-effekte-datamosh", size: CGSize(width: 380, height: 1500), scenario: .lumixLive,
                        appearances: [.light, .dark]) { _ in
                UserDefaults.standard.set(true, forKey: "liveEffect.connectionGroupExpanded")
                UserDefaults.standard.set(DatamoshStyle.smear.rawValue, forKey: DatamoshOptions.styleKey)
                return AnyView(EffectsTab(expandedBursts: [.connDatamosh]))
            },

            // Toolbar popover "Belichtung": the wheels have Liquid Glass, which only the
            // ImageRenderer draws (see `UIRenderJob.Capture`); the window capture shows the pickers.
            UIRenderJob("main-popover-belichtung-glas", size: CGSize(width: 420, height: 640), scenario: .lumixLive,
                        appearances: [.light, .dark], capture: .imageRenderer) { _ in
                AnyView(ExposurePopoverContent(usesForm: false))
            },
            UIRenderJob("main-popover-belichtung", size: CGSize(width: 420, height: 640), scenario: .lumixLive) { _ in
                AnyView(ExposurePopoverContent())
            },
            UIRenderJob("main-popover-belichtung-webcam", size: CGSize(width: 380, height: 320), scenario: .webcamLive) { _ in
                AnyView(ExposurePopoverContent())
            },
            UIRenderJob("main-popover-ausrichthilfe", size: CGSize(width: 400, height: 280), scenario: .lumixFreeze) { _ in
                AnyView(Form { Section("Ausrichthilfe (nur Vorschau)") { AlignmentAidControls() } }.formStyle(.grouped))
            },
            // The wheels have Liquid Glass, which only the ImageRenderer draws (see `UIRenderJob.Capture`).
            UIRenderJob("main-exposure-wheels-lumix", size: CGSize(width: 460, height: 640), scenario: .lumixLive,
                        appearances: [.light, .dark], capture: .imageRenderer) { model in
                AnyView(ExposureWheelsDemo(model: model))
            },
        ]
    }
}

/// The Lumix exposure controls of the camera tab, without the Form around them.
private struct ExposureWheelsDemo: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ExposureWheelsPanel(shutter: model.wheelData(.shutter), aperture: model.wheelData(.aperture),
                                iso: model.wheelData(.iso), shutterAngle: model.wheelData(.shutterAngle),
                                cameraFPS: model.cameraFPS, recordingFPS: model.recordingFPS,
                                revision: model.settingsRevision) { _, _ in }
            if let ev = model.setting(.exposureCompensation) {
                ExposureCompensationPanel(current: ev.current, allowed: ev.allowed, revision: model.settingsRevision) { _ in }
            }
            WhiteBalanceWheelPanel(current: model.whiteBalanceChoice, kelvinRange: model.kelvinRange,
                                   revision: model.settingsRevision) { _ in }
        }
        .padding(16)
    }
}
