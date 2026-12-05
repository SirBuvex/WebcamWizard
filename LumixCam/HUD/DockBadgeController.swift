import AppKit
import Combine

/// Badge on the Dock icon while a freeze or an effect goes out ("FREEZE", "FX 2", "FREEZE+FX");
/// none while live goes out without effects, or when "Dock-Badge" (`UIKeys.dockBadge`) is off.
@MainActor
final class DockBadgeController {
    static let shared = DockBadgeController()

    private var cancellables: Set<AnyCancellable> = []
    private weak var model: AppModel?

    private init() {}

    /// Starts following the model, the effects and the setting (once per app run).
    func start(model: AppModel) {
        guard self.model !== model else { return }
        self.model = model
        cancellables = []
        let effects = LiveEffectsController.shared
        // objectWillChange fires before the change; update on the next run loop turn.
        let changes: [AnyPublisher<Void, Never>] = [
            model.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            effects.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).map { _ in () }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(changes)
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.update() }
            .store(in: &cancellables)
        update()
    }

    /// Badge text for a state, nil for none.
    nonisolated static func badge(isFreeze: Bool, effectCount: Int) -> String? {
        switch (isFreeze, effectCount) {
        case (false, 0): nil
        case (true, 0): "FREEZE"
        case (false, let n): "FX \(n)"
        case (true, _): "FREEZE+FX"
        }
    }

    private func update() {
        guard let model else { return }
        let enabled = UserDefaults.standard.object(forKey: UIKeys.dockBadge) as? Bool ?? UIKeys.dockBadgeDefault
        let label = enabled
            ? Self.badge(isFreeze: model.freezeActive, effectCount: LiveEffectsController.shared.shown.count)
            : nil
        let tile = NSApp.dockTile
        if tile.badgeLabel != label { tile.badgeLabel = label }
    }
}
