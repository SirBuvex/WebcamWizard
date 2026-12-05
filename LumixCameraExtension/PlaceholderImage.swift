import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// Picture the virtual cameras show while the app sends no frames: the WebcamWizard icon centred
/// on a dark background with a short hint below. The icon is a PNG resource of the extension
/// (rendered from Icon/Base.lproj/WebcamWizard.icon), so nothing of the app bundle is needed at run time.
enum PlaceholderImage {
    /// Icon from the extension's own bundle; nil if missing (then only the text is drawn).
    static let icon: CGImage? = {
        guard let url = Bundle.main.url(forResource: "PlaceholderIcon", withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }()

    static let title = "WebcamWizard"
    static let hint = "Warte auf Kamerabild …"

    /// Draws the placeholder into a context of `width`×`height` pixels (origin bottom left).
    static func draw(in ctx: CGContext, width: Int, height: Int, icon: CGImage? = icon) {
        let w = CGFloat(width), h = CGFloat(height)
        ctx.setFillColor(CGColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        // Block = icon + gap + title + gap + hint, all in units of the icon size `s`.
        // `s` fits the block into 62 % of the height and the icon into 45 % of the width, so 16:9,
        // 9:16, 1:1 and extreme ratios (32:9, 1:4) all keep the icon square and fully visible.
        let titleRatio: CGFloat = 0.16, hintRatio: CGFloat = 0.085
        let blockRatio: CGFloat = 1 + 0.06 + titleRatio * 1.2 + 0.04 + hintRatio * 1.2
        let s = min(h * 0.62 / blockRatio, w * 0.45)

        var titleSize = s * titleRatio, hintSize = s * hintRatio
        // Narrow formats: shrink the text so it fits into 90 % of the width.
        titleSize = fitted(title, size: titleSize, maxWidth: w * 0.9, bold: true)
        hintSize = fitted(hint, size: hintSize, maxWidth: w * 0.9, bold: false)

        let blockHeight = s + s * 0.06 + titleSize * 1.2 + s * 0.04 + hintSize * 1.2
        let top = (h + blockHeight) / 2
        let iconRect = CGRect(x: (w - s) / 2, y: top - s, width: s, height: s)
        if let icon {
            ctx.interpolationQuality = .high
            ctx.draw(icon, in: iconRect)
        }
        let titleBaseline = iconRect.minY - s * 0.06 - titleSize
        drawCentered(ctx, title, size: titleSize, bold: true, canvasWidth: w, baseline: titleBaseline, gray: 0.92)
        let hintBaseline = titleBaseline - titleSize * 0.2 - s * 0.04 - hintSize
        drawCentered(ctx, hint, size: hintSize, bold: false, canvasWidth: w, baseline: hintBaseline, gray: 0.6)
    }

    private static func font(_ size: CGFloat, bold: Bool) -> CTFont {
        CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil)
            ?? CTFontCreateWithName("Helvetica Neue" as CFString, size, nil)
    }

    private static func line(_ text: String, size: CGFloat, bold: Bool, gray: CGFloat) -> CTLine {
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font(size, bold: bold),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: gray, alpha: 1),
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
    }

    private static func fitted(_ text: String, size: CGFloat, maxWidth: CGFloat, bold: Bool) -> CGFloat {
        let width = CGFloat(CTLineGetTypographicBounds(line(text, size: size, bold: bold, gray: 1), nil, nil, nil))
        return width > maxWidth ? size * maxWidth / width : size
    }

    private static func drawCentered(_ ctx: CGContext, _ text: String, size: CGFloat, bold: Bool,
                                     canvasWidth: CGFloat, baseline: CGFloat, gray: CGFloat) {
        let l = line(text, size: size, bold: bold, gray: gray)
        let width = CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil))
        ctx.textPosition = CGPoint(x: (canvasWidth - width) / 2, y: baseline)
        CTLineDraw(l, ctx)
    }
}
