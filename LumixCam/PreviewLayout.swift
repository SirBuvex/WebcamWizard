import SwiftUI

/// Layout of the preview column, free of app state so it can be rendered standalone.
///
/// The picture area holds only things that belong on the picture (frame, banner, live inset).
/// Status line and Freeze button live in their own footer below it, so they can never cover
/// the picture, each other or the log underneath – whatever the window size.
struct PreviewLayout<Picture: View, Banner: View, Inset: View, Action: View>: View {
    /// Orange frame around the picture area while a freeze is being sent.
    var frozen = false
    /// Color of that frame (cyan while the alignment aid shows live instead of the freeze).
    var frameColor: Color = LiveTint.freeze
    /// Status line (source, size, fps, output). `nil` while there is no picture.
    var status: String?
    @ViewBuilder var picture: Picture
    /// Top-leading notice (freeze, transition demo). Shrinks first when space runs out.
    @ViewBuilder var banner: Banner
    /// Top-trailing box (live picture while frozen). Keeps its size.
    @ViewBuilder var inset: Inset
    /// Footer button, trailing, fixed size.
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color.black
                picture
            }
            .overlay {
                if frozen {
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(frameColor, lineWidth: 5)
                        .allowsHitTesting(false)
                }
            }
            // One row instead of separate overlays: banner and inset share the width
            // and cannot stack on top of each other in narrow windows.
            .overlay(alignment: .top) {
                HStack(alignment: .top, spacing: 8) {
                    banner
                    Spacer(minLength: 0)
                    inset.fixedSize()
                }
                .padding(12)
            }
            .clipped()

            Divider()

            HStack(spacing: 12) {
                Text(status ?? " ")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(status ?? "")
                    .accessibilityHidden(status == nil)
                action
                    .fixedSize()
                    .layoutPriority(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .background(.bar)
        }
    }
}

/// Notice on the picture (freeze, transition demo): falls back to the short text when narrow.
struct PreviewBanner: View {
    let text: String
    let short: String
    let systemImage: String
    var font: Font = .headline
    var background: Color = LiveTint.freeze
    var foreground: Color = .black

    var body: some View {
        ViewThatFits(in: .horizontal) {
            badge(text)
            badge(short)
        }
    }

    private func badge(_ string: String) -> some View {
        Label(string, systemImage: systemImage)
            .font(font)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(background, in: Capsule())
            .foregroundStyle(foreground)
    }
}

/// Small live picture while frozen.
struct PreviewLiveInset: View {
    let image: CGImage
    let mirror: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Live (nicht gesendet)").font(.caption2.weight(.semibold)).foregroundStyle(.white)
            Image(decorative: image, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .scaleEffect(x: mirror ? -1 : 1, y: 1)
                .frame(width: 200)
                .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .padding(6)
        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
    }
}
