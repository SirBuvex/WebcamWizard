import SwiftUI

/// Render jobs of the main window (`scripts/render-ui.sh <folder> main`).
extension UIRenderJob {
    static var mainJobs: [UIRenderJob] {
        [
            UIRenderJob("main-lumix-live", size: CGSize(width: 1300, height: 800), scenario: .lumixLive,
                        appearances: [.light, .dark]) { _ in AnyView(ContentView()) },
            UIRenderJob("main-lumix-freeze-effects", size: CGSize(width: 1300, height: 800), scenario: .lumixFreeze) { _ in
                AnyView(ContentView())
            },
            UIRenderJob("main-webcam-live", size: CGSize(width: 1000, height: 700), scenario: .webcamLive) { _ in
                AnyView(ContentView())
            },
            // The whole settings column at once (the wheels sit far down in the window).
            UIRenderJob("main-settings-column-lumix", size: CGSize(width: 460, height: 3400), scenario: .lumixLive) { _ in
                AnyView(SettingsPanel())
            },
            // The wheels have Liquid Glass, which only the ImageRenderer draws (see `UIRenderJob.Capture`).
            UIRenderJob("main-exposure-wheels-lumix", size: CGSize(width: 460, height: 640), scenario: .lumixLive,
                        appearances: [.light, .dark], capture: .imageRenderer) { model in
                AnyView(ExposureWheelsDemo(model: model))
            },
        ]
    }
}

/// The Lumix exposure controls of the settings column, without the Form around them.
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
