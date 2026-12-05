import SwiftUI

/// Render jobs of the HUD and the menu bar extra (`scripts/render-ui.sh <folder> hud`).
/// Each HUD state twice: `…-glass` through the ImageRenderer (Liquid Glass drawn, AppKit
/// controls only as placeholders) and `…-controls` in the offscreen window with the material
/// background (AppKit controls drawn, no glass).
extension UIRenderJob {
    static var hudJobs: [UIRenderJob] {
        let size = CGSize(width: 440, height: 360)
        var jobs: [UIRenderJob] = []
        let states: [(String, PreviewScenario)] = [
            ("hud-lumix-live", .lumixLive),
            ("hud-lumix-freeze-effects", .lumixFreeze),
            ("hud-webcam-live", .webcamLive),
            ("hud-empty-gallery", PreviewScenario(galleryCount: 0)),
        ]
        for (name, scenario) in states {
            jobs.append(UIRenderJob(name + "-controls", size: size, scenario: scenario, appearances: [.light, .dark]) { _ in
                AnyView(HUDBackdrop { HUDView(background: .material, onClose: {}) })
            })
            jobs.append(UIRenderJob(name + "-glass", size: size, scenario: scenario, appearances: [.light, .dark],
                                    capture: .imageRenderer) { _ in
                AnyView(HUDBackdrop { HUDView(background: .glass, onClose: {}) })
            })
        }
        jobs.append(UIRenderJob("hud-menubar-freeze-effects", size: CGSize(width: 420, height: 470), scenario: .lumixFreeze,
                                appearances: [.light, .dark]) { _ in
            AnyView(MenuBarContentView()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top))
        })
        jobs.append(UIRenderJob("hud-menubar-symbols", size: CGSize(width: 520, height: 170), scenario: .lumixLive,
                                appearances: [.light, .dark]) { _ in
            AnyView(MenuBarSymbolSheet())
        })
        return jobs
    }
}

/// Picture from the camera behind the HUD, so the glass has something to show.
private struct HUDBackdrop<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image(decorative: PreviewScenario.picture(variant: 2, width: 880, height: 720), scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fill)
            content.padding(30)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
    }
}

/// The four menu bar symbol states, large, and at real size below.
private struct MenuBarSymbolSheet: View {
    var body: some View {
        HStack(spacing: 24) {
            item(.live, "Live")
            item(.freeze, "Freeze")
            item(.effect, "Effekt")
            item(.freezeAndEffect, "Freeze + Effekt")
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func item(_ state: MenuBarSymbolState, _ title: String) -> some View {
        VStack(spacing: 8) {
            Image(nsImage: MenuBarSymbol.image(for: state, pointSize: 48))
                .padding(10)
                .background(.bar, in: RoundedRectangle(cornerRadius: 8))
            // Real size, as in the menu bar.
            Image(nsImage: MenuBarSymbol.image(for: state))
            Text(title).font(.caption)
        }
    }
}
