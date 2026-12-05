import AppKit
import AVFoundation
import CoreGraphics
import LumixPTP

/// What a preview model (`AppModel(preview:)`) shows: source, live/freeze, effects, passe-partout,
/// virtual camera, gallery, camera values and log. Everything is fake; nothing touches hardware.
struct PreviewScenario {
    enum Source { case lumix, webcam }
    enum Freeze { case still, loop }

    /// Picture source. `.webcam` uses the fake device „FaceTime HD-Kamera“.
    var source: Source = .lumix
    /// A Lumix is connected (name, settings, live view sizes). Also possible with a webcam source.
    var lumixConnected = true
    /// Lumix live view runs (only with `source == .lumix`).
    var liveViewOn = true
    /// nil: live goes out; else a freeze of this kind (the first matching gallery item is active).
    var freeze: Freeze?
    /// Permanent effects switched on.
    var effects: [LiveEffectKind] = []
    var passepartout = false
    /// Preset label, `CustomSlot.key` or `AppModel.passepartoutCustomKey`.
    var passepartoutFormat = "4:3"
    /// Camera format: preset label or `CustomSlot.key`.
    var outputAspect = "16:9"
    /// The virtual camera is connected.
    var sinkConnected = true
    /// Number of fake freezes in the gallery (every third one is a loop, starting with the second).
    var galleryCount = 6
    var lumixSettings: [SettingState] = PreviewScenario.sampleLumixSettings
    var logLines: [String] = PreviewScenario.sampleLog

    // MARK: Ready-made scenarios

    /// Lumix connected, live, no effects, passe-partout off.
    static let lumixLive = PreviewScenario()
    /// Lumix, still freeze going out, two effects on, passe-partout 4:3 on.
    static let lumixFreeze = PreviewScenario(freeze: .still, effects: [.vhs, .lowResolution], passepartout: true)
    /// Lumix, loop freeze going out.
    static let lumixLoopFreeze = PreviewScenario(freeze: .loop)
    /// Webcam „FaceTime HD-Kamera“ as source, no Lumix.
    static let webcamLive = PreviewScenario(source: .webcam, lumixConnected: false, logLines: [
        "Suche Lumix-Kamera (USB-Modus „PC(Tether)“) …",
        "Mit virtueller Kamera „\(LumixCamShared.deviceName)“ (Eingang) verbunden.",
        "Quelle: Webcam „\(webcamName)“ (1920×1080)",
    ])
    /// Webcam „FaceTime HD-Kamera“ as source, still freeze going out, no Lumix.
    static let webcamFreeze = PreviewScenario(source: .webcam, lumixConnected: false, freeze: .still, logLines: [
        "Quelle: Webcam „\(webcamName)“ (1920×1080)",
        "Freeze: Standbild (1920×1080) – gespeichert als „Standbild · 5.12.2026, 14:02“",
    ])
    /// Nothing connected: no camera, virtual camera not active, empty gallery.
    static let nothingConnected = PreviewScenario(lumixConnected: false, sinkConnected: false, galleryCount: 0,
                                                  logLines: ["Suche Lumix-Kamera (USB-Modus „PC(Tether)“) …"])

    // MARK: Fake hardware

    static let cameraName = "DC-GH7"
    static let webcamID = "preview.facetime-hd"
    static let webcamName = "FaceTime HD-Kamera"

    static let webcamFormats = [
        WebcamFormatOption(width: 1920, height: 1080, maxFPS: 30),
        WebcamFormatOption(width: 1280, height: 720, maxFPS: 30),
        WebcamFormatOption(width: 640, height: 480, maxFPS: 30),
    ]

    static let webcamControls: WebcamControls = {
        var c = WebcamControls()
        c.focusModes = [.continuousAutoFocus, .locked]
        c.focusMode = .continuousAutoFocus
        c.exposureModes = [.continuousAutoExposure, .locked]
        c.exposureMode = .continuousAutoExposure
        c.exposurePointSupported = true
        c.whiteBalanceModes = [.continuousAutoWhiteBalance, .locked]
        c.whiteBalanceMode = .continuousAutoWhiteBalance
        c.centerStageSupported = true
        c.centerStageOn = false
        return c
    }()

    var videoSource: VideoSource { source == .lumix ? .lumix : .webcam(Self.webcamID) }

    /// Live view sizes of a GH7 (built through the public parser: the type has no public init).
    static let liveViewSizes: [LiveViewSize] = {
        let sizes: [(w: UInt16, h: UInt16)] = [(1920, 1080), (1280, 720), (640, 360)]
        var data = Data()
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        u32(0x0D80_0012)
        u32(UInt32(4 + sizes.count * 8))
        u16(UInt16(sizes.count))
        u16(8)
        for s in sizes { u16(s.h); u16(s.w); u16(0); u16(30) }
        return PanasonicCodec.parseLiveViewSizes(data)
    }()

    /// AF area slightly above the centre, on the face of the synthetic picture.
    static let afArea: AFArea? = {
        var data = Data()
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        u32(0x0200_01D1)
        u32(8)
        u16(520); u16(400); u16(110); u16(190)
        u32(0)
        return PanasonicCodec.parseAFArea(data)
    }()

    /// Plausible GH7 values in video mode: 1/50 s at 180°, f/2.8, ISO 400, 5600 K, AFC, 1-Feld,
    /// human detection, zebras and peaking off.
    static let sampleLumixSettings: [SettingState] = {
        let evThirds = (-15 ... 15).map { $0 < 0 ? 0x8000 | UInt32(-$0) : UInt32($0) }
        let wbModes: [UInt32] = [0x0002, 0x0004, 0x8008, 0x800F, 0x0006, 0x0005, 0x0007, 0x8009, 0x8010, 0x8011]
        let styles: [UInt32] = [0x00, 0x01, 0x02, 0x2C, 0x12, 0x04, 0x05, 0x03, 0x0F, 0x11, 0x2D, 0x32, 0x29, 0x2A,
                                0x0E, 0x28, 0x33, 0x31, 0x2B, 0x13, 0x14, 0x15, 0x16]
        return [
            SettingState(setting: .iso, current: 400, allowed: ExposureSamples.isoValues),
            SettingState(setting: .shutter, current: 50_000, allowed: ExposureSamples.shutterValues),
            SettingState(setting: .aperture, current: 28, allowed: ExposureSamples.apertureValues),
            SettingState(setting: .exposureCompensation, current: 0, allowed: evThirds),
            SettingState(setting: .whiteBalance, current: 0x8010, allowed: wbModes),
            SettingState(setting: .colorTemperature, current: 5600, allowed: []),
            SettingState(setting: .shutterAngle, current: 18000, allowed: []),
            SettingState(setting: .photoStyle, current: 0x2A, allowed: styles),
            SettingState(setting: .zebra, current: 0, allowed: [0, 1, 2, 3]),
            SettingState(setting: .focusPeaking, current: 0, allowed: [0, 1]),
            SettingState(setting: .afMode, current: 5, allowed: [4, 5, 6, 3]),
            SettingState(setting: .afArea, current: 0, allowed: [2, 21, 15, 16, 17, 14, 0, 3]),
            SettingState(setting: .afDetection, current: 1, allowed: [0, 1]),
            SettingState(setting: .afSubject, current: 4, allowed: [4, 5, 6, 7]),
            SettingState(setting: .afSubjectParts, current: 0, allowed: [0, 1, 14]),
        ]
    }()

    /// A few log lines; the busy message repeats (shown as „… ×12“).
    static let sampleLog: [String] = [
        "Suche Lumix-Kamera (USB-Modus „PC(Tether)“) …",
        "Kamera gefunden: DC-GH7",
        "Mit virtueller Kamera „\(LumixCamShared.deviceName)“ (Eingang) verbunden.",
    ] + Array(repeating: "Live View: Kamera ist beschäftigt.", count: 12) + [
        "Verschlusszeit: 1/50",
        "Blende: f/2.8",
    ]

    // MARK: Gallery

    /// Fake freezes with synthetic thumbnails, newest first, fixed dates.
    var galleryItems: [FreezeItem] {
        let base = Date(timeIntervalSince1970: 1_796_000_000) // fixed, so renders do not change
        return (0 ..< galleryCount).map { i in
            let loop = i % 3 == 1 || (freeze == .loop && i == 0)
            let created = base.addingTimeInterval(Double(-i) * 1_740)
            let when = created.formatted(.dateTime.day().month(.defaultDigits).hour().minute())
            let frames = loop ? 90 : 1
            let image = Self.picture(variant: i + 1, width: 320, height: 180)
            return FreezeItem(id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", i + 1)) ?? UUID(),
                              name: loop ? "Schleife 3 s · \(when)" : "Standbild · \(when)",
                              created: created, frameCount: frames, fps: 30, width: 1920, height: 1080,
                              thumbnail: NSImage(cgImage: image, size: NSSize(width: 320, height: 180)))
        }
    }

    // MARK: Synthetic picture

    /// A home-office scene: wall gradient, window, shelf, plant and a person. `variant` moves
    /// the person and shifts the light, so freezes, live and thumbnails differ visibly.
    static func picture(variant: Int, width: Int = 1920, height: Int = 1080) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        // Drawn in a 1920×1080 frame, origin bottom left.
        ctx.scaleBy(x: CGFloat(width) / 1920, y: CGFloat(height) / 1080)
        let warm = Double(variant % 4) * 0.04
        func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
            CGColor(srgbRed: min(r + warm, 1), green: g, blue: max(b - warm, 0), alpha: a)
        }
        // Wall.
        let wall = CGGradient(colorsSpace: space, colors: [color(0.80, 0.76, 0.70), color(0.55, 0.52, 0.50)] as CFArray,
                              locations: [0, 1])!
        ctx.drawLinearGradient(wall, start: CGPoint(x: 0, y: 1080), end: CGPoint(x: 1920, y: 200),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        // Window with sky, left.
        ctx.setFillColor(color(0.93, 0.93, 0.92))
        ctx.fill(CGRect(x: 150, y: 380, width: 470, height: 560))
        let sky = CGGradient(colorsSpace: space, colors: [color(0.55, 0.72, 0.92), color(0.86, 0.92, 0.97)] as CFArray,
                             locations: [0, 1])!
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 175, y: 405, width: 420, height: 510))
        ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: 915), end: CGPoint(x: 0, y: 405), options: [])
        ctx.setFillColor(color(0.36, 0.55, 0.36))
        ctx.fillEllipse(in: CGRect(x: 120, y: 330, width: 360, height: 220))
        ctx.fillEllipse(in: CGRect(x: 380, y: 340, width: 300, height: 170))
        ctx.restoreGState()
        ctx.setFillColor(color(0.93, 0.93, 0.92))
        ctx.fill(CGRect(x: 380, y: 405, width: 12, height: 510))
        ctx.fill(CGRect(x: 175, y: 655, width: 420, height: 12))
        // Shelf with books, right.
        ctx.setFillColor(color(0.42, 0.30, 0.22))
        ctx.fill(CGRect(x: 1380, y: 640, width: 420, height: 18))
        let books: [(Double, Double, Double, Double)] = [(0.70, 0.25, 0.22, 150), (0.22, 0.38, 0.62, 170), (0.85, 0.70, 0.30, 130),
                                                         (0.30, 0.55, 0.42, 160), (0.55, 0.30, 0.55, 140)]
        var x = 1400.0
        for (r, g, b, h) in books {
            ctx.setFillColor(color(r, g, b))
            ctx.fill(CGRect(x: x, y: 658, width: 44, height: h))
            x += 50
        }
        // Plant.
        ctx.setFillColor(color(0.62, 0.40, 0.30))
        ctx.fill(CGRect(x: 1560, y: 200, width: 150, height: 150))
        ctx.setFillColor(color(0.25, 0.50, 0.30))
        for (dx, dy, w, h) in [(-60.0, 330.0, 140.0, 220.0), (40.0, 360.0, 130.0, 260.0), (-10.0, 400.0, 110.0, 240.0)] {
            ctx.fillEllipse(in: CGRect(x: 1600 + dx, y: dy, width: w, height: h))
        }
        // Desk.
        ctx.setFillColor(color(0.30, 0.24, 0.20))
        ctx.fill(CGRect(x: 0, y: 0, width: 1920, height: 140))
        // Person: shoulders, neck, head, hair.
        let shift = Double(variant % 3 - 1) * 90
        let cx = 960 + shift
        let shirt = [color(0.20, 0.32, 0.52), color(0.55, 0.22, 0.25), color(0.22, 0.45, 0.38)][variant % 3]
        ctx.setFillColor(shirt)
        ctx.addPath(CGPath(roundedRect: CGRect(x: cx - 330, y: -120, width: 660, height: 520), cornerWidth: 220, cornerHeight: 220,
                           transform: nil))
        ctx.fillPath()
        ctx.setFillColor(color(0.86, 0.68, 0.56))
        ctx.fill(CGRect(x: cx - 55, y: 360, width: 110, height: 90))
        ctx.fillEllipse(in: CGRect(x: cx - 125, y: 410, width: 250, height: 320))
        ctx.setFillColor(color(0.24, 0.17, 0.13))
        ctx.addPath(CGPath(ellipseIn: CGRect(x: cx - 135, y: 600, width: 270, height: 160), transform: nil))
        ctx.fillPath()
        // Eyes and mouth.
        ctx.setFillColor(color(0.15, 0.12, 0.10))
        ctx.fillEllipse(in: CGRect(x: cx - 62, y: 575, width: 26, height: 18))
        ctx.fillEllipse(in: CGRect(x: cx + 36, y: 575, width: 26, height: 18))
        ctx.setStrokeColor(color(0.55, 0.30, 0.28))
        ctx.setLineWidth(8)
        ctx.addArc(center: CGPoint(x: cx, y: 530), radius: 45, startAngle: .pi * 1.2, endAngle: .pi * 1.8, clockwise: false)
        ctx.strokePath()
        return ctx.makeImage()!
    }
}
