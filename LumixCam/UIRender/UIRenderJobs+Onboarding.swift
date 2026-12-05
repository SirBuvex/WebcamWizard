import SwiftUI

/// Render jobs of the tour "Funktionen vorstellen" (`scripts/render-ui.sh <folder> splash`):
/// every page, light and dark; the welcome page also as "Neu in" and without virtual camera.
extension UIRenderJob {
    static var onboardingJobs: [UIRenderJob] {
        OnboardingPage.allCases.map { page in
            splash("\(page.rawValue + 1)-\(page.slug)", page: page, mode: .firstStart, scenario: .lumixLive)
        } + [
            splash("1-willkommen-neu", page: .welcome, mode: .whatsNew, scenario: .lumixLive, appearances: [.light]),
            splash("1-willkommen-nicht-aktiv", page: .welcome, mode: .firstStart, scenario: .nothingConnected, appearances: [.light]),
            splash("6-einrichtung-nicht-aktiv", page: .setup, mode: .tour, scenario: .nothingConnected),
        ]
    }

    private static func splash(_ name: String, page: OnboardingPage, mode: OnboardingMode, scenario: PreviewScenario,
                               appearances: [Appearance] = [.light, .dark]) -> UIRenderJob {
        UIRenderJob("splash-\(name)", size: OnboardingMetrics.size, scenario: scenario, appearances: appearances,
                    settle: 1.2) { _ in
            AnyView(OnboardingView(state: OnboardingState(mode: mode, page: page), usesGlass: false)
                .environment(\.onboardingStill, true))
        }
    }
}

private extension OnboardingPage {
    var slug: String {
        switch self {
        case .welcome: "willkommen"
        case .formats: "formate"
        case .freeze: "freeze"
        case .effects: "effekte"
        case .inCall: "steuerung"
        case .setup: "einrichtung"
        }
    }
}
