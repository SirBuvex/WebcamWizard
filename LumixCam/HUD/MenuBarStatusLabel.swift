import AppKit
import SwiftUI

/// What the menu bar symbol shows.
enum MenuBarSymbolState: Equatable {
    case live
    case freeze
    case effect
    case freezeAndEffect

    init(status: SendStatus) {
        switch (status.isFreeze, status.hasEffects) {
        case (false, false): self = .live
        case (true, false): self = .freeze
        case (false, true): self = .effect
        case (true, true): self = .freezeAndEffect
        }
    }

    var accessibilityText: String {
        switch self {
        case .live: "WebcamWizard: sendet live"
        case .freeze: "WebcamWizard: sendet einen Freeze"
        case .effect: "WebcamWizard: sendet live mit Effekten"
        case .freezeAndEffect: "WebcamWizard: sendet einen Freeze mit Effekten"
        }
    }
}

/// Label of the `MenuBarExtra`. Live: template symbol (black/white like every menu bar item);
/// freeze: orange; effect: pink; both: orange with a pink dot (colors from `LiveTint`). Menu bar labels are drawn as template,
/// so the coloured states use a non-template `NSImage`.
struct MenuBarStatusLabel: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var effects = LiveEffectsController.shared

    var body: some View {
        let state = MenuBarSymbolState(status: SendStatus(model: model, effects: effects))
        Image(nsImage: MenuBarSymbol.image(for: state))
            .accessibilityLabel(state.accessibilityText)
    }
}

/// Builds the menu bar symbols (cached per state).
@MainActor
enum MenuBarSymbol {
    static let symbolName = "camera.aperture"
    /// Point size of the symbol in the menu bar.
    nonisolated static let pointSize: CGFloat = 15

    private static var cache: [MenuBarSymbolState: NSImage] = [:]

    static func image(for state: MenuBarSymbolState, pointSize: CGFloat = pointSize) -> NSImage {
        if pointSize == Self.pointSize, let cached = cache[state] { return cached }
        let image = make(state, pointSize: pointSize)
        if pointSize == Self.pointSize { cache[state] = image }
        return image
    }

    private static func make(_ state: MenuBarSymbolState, pointSize: CGFloat) -> NSImage {
        let base = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        guard let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: state.accessibilityText) else {
            return NSImage()
        }
        switch state {
        case .live:
            let image = symbol.withSymbolConfiguration(base) ?? symbol
            image.isTemplate = true
            return image
        case .freeze, .effect:
            let color = state == .freeze ? NSColor(LiveTint.freeze) : NSColor(LiveTint.effect)
            let image = symbol.withSymbolConfiguration(base.applying(.init(paletteColors: [color]))) ?? symbol
            image.isTemplate = false
            return image
        case .freezeAndEffect:
            let tinted = symbol.withSymbolConfiguration(base.applying(.init(paletteColors: [NSColor(LiveTint.freeze)]))) ?? symbol
            let size = tinted.size
            let dot = max(5, (size.height * 0.42).rounded())
            let image = NSImage(size: size, flipped: false) { rect in
                tinted.draw(in: rect)
                let dotRect = NSRect(x: rect.maxX - dot, y: rect.maxY - dot, width: dot, height: dot)
                // Small gap around the dot, so it reads on the symbol.
                NSGraphicsContext.current?.compositingOperation = .clear
                NSBezierPath(ovalIn: dotRect.insetBy(dx: -1, dy: -1)).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                NSColor(LiveTint.effect).setFill()
                NSBezierPath(ovalIn: dotRect).fill()
                return true
            }
            image.isTemplate = false
            image.accessibilityDescription = state.accessibilityText
            return image
        }
    }
}
