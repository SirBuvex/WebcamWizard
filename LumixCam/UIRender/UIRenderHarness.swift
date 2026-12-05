import AppKit
import SwiftUI

/// One view to render offscreen: a preview model for `scenario`, the view built from it (the
/// harness injects the environment objects), rendered at `size` points, 2x, per appearance.
struct UIRenderJob {
    enum Appearance: String, CaseIterable {
        case light, dark
        var nsAppearance: NSAppearance? { NSAppearance(named: self == .light ? .aqua : .darkAqua) }
    }

    /// How the picture is taken: `.window` draws the view in an offscreen window (AppKit
    /// controls such as Picker, Toggle, Slider, Form are drawn for real, but views with Liquid
    /// Glass stay empty); `.imageRenderer` uses SwiftUI's ImageRenderer (glass, Canvas and masks
    /// are drawn, AppKit controls only as placeholders).
    enum Capture { case window, imageRenderer }

    let name: String
    let size: CGSize
    var capture: Capture = .window
    var scenario: PreviewScenario
    var appearances: [Appearance] = [.light]
    /// Extra time before the capture (animations, async updates), seconds.
    var settle: Double = 0.6
    let view: @MainActor (AppModel) -> AnyView

    init(_ name: String, size: CGSize, scenario: PreviewScenario, appearances: [Appearance] = [.light],
         settle: Double = 0.6, capture: Capture = .window, view: @escaping @MainActor (AppModel) -> AnyView) {
        self.name = name
        self.capture = capture
        self.size = size
        self.scenario = scenario
        self.appearances = appearances
        self.settle = settle
        self.view = view
    }
}

extension UIRenderJob {
    /// All registered jobs; each area keeps its own list in its own file.
    static var allJobs: [UIRenderJob] { mainJobs + settingsJobs + hudJobs + onboardingJobs }
}

/// Offscreen render harness, started with `-renderUI <folder> [-renderFilter <substring>]`
/// (only through scripts/render-ui.sh). No SwiftUI scenes, no window on screen, no Dock icon, no
/// real model: every job gets an `AppModel(preview:)`. Writes one PNG per job and appearance
/// (`<name>-light.png`, `<name>-dark.png`) and exits.
enum UIRenderHarness {
    static var requested: Bool { CommandLine.arguments.contains("-renderUI") }

    private static func argument(after flag: String) -> String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    private static func fail(_ message: String, code: Int32) -> Never {
        FileHandle.standardError.write(Data("render-ui: \(message)\n".utf8))
        exit(code)
    }

    @MainActor
    static func run() -> Never {
        // Safety belt: the user's real settings and gallery must never be touched. The script
        // runs a copy of the app with its own bundle ID (own defaults domain) and a throwaway home.
        guard let home = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"], !home.isEmpty else {
            fail("CFFIXED_USER_HOME ist nicht gesetzt – nur über scripts/render-ui.sh starten.", code: 2)
        }
        guard let bundleID = Bundle.main.bundleIdentifier, !["com.webcamwizard.WebcamWizard", "com.lumixcam.LumixCam"].contains(bundleID) else {
            fail("Bundle-ID der echten App – nur über scripts/render-ui.sh starten (eigene Bundle-ID für die Einstellungen).", code: 3)
        }
        guard let folder = argument(after: "-renderUI") else { fail("Ausgabeordner fehlt.", code: 4) }
        let output = URL(fileURLWithPath: folder, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        } catch {
            fail("Ausgabeordner nicht anlegbar: \(error.localizedDescription)", code: 4)
        }
        let filter = argument(after: "-renderFilter")
        let jobs = UIRenderJob.allJobs.filter { job in filter.map { job.name.localizedCaseInsensitiveContains($0) } ?? true }
        print("render-ui: \(jobs.count) Job(s), Home \(home), Bundle \(bundleID)")

        ShutterDisplay.prepareDefaults()
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let delegate = RenderDelegate(jobs: jobs, output: output)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
        exit(0)
    }

    /// Renders all jobs once the application has finished launching, then exits.
    @MainActor
    private final class RenderDelegate: NSObject, NSApplicationDelegate {
        let jobs: [UIRenderJob]
        let output: URL

        init(jobs: [UIRenderJob], output: URL) {
            self.jobs = jobs
            self.output = output
        }

        func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

        func applicationDidFinishLaunching(_ notification: Notification) {
            Task { @MainActor in
                var failures = 0
                for job in jobs {
                    for appearance in job.appearances {
                        let url = output.appendingPathComponent("\(job.name)-\(appearance.rawValue).png")
                        if await render(job, appearance: appearance, to: url) {
                            print("render-ui: \(url.path)")
                        } else {
                            failures += 1
                            FileHandle.standardError.write(Data("render-ui: FEHLER \(job.name)-\(appearance.rawValue)\n".utf8))
                        }
                    }
                }
                exit(failures == 0 ? 0 : 1)
            }
        }

        private func render(_ job: UIRenderJob, appearance: UIRenderJob.Appearance, to url: URL) async -> Bool {
            let model = AppModel(preview: job.scenario)
            let size = job.size
            let root = job.view(model)
                .appEnvironment(model)
                .frame(width: size.width, height: size.height)
                .background(Color(nsColor: .windowBackgroundColor))
            let hosting = NSHostingView(rootView: root)
            hosting.frame = NSRect(origin: .zero, size: size)
            let window = RenderWindow(contentRect: NSRect(origin: CGPoint(x: -30_000, y: -30_000), size: size),
                                      styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = appearance.nsAppearance
            hosting.appearance = appearance.nsAppearance
            window.contentView = hosting
            // Never ordered front: layout and drawing happen offscreen.
            for _ in 0 ..< 4 {
                hosting.layoutSubtreeIfNeeded()
                try? await Task.sleep(for: .seconds(job.settle / 4))
            }
            hosting.layoutSubtreeIfNeeded()
            hosting.display()
            let scale = 2
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return false }
            rep.size = size
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            if job.capture == .imageRenderer {
                let renderer = ImageRenderer(content: job.view(model).appEnvironment(model)
                    .frame(width: size.width, height: size.height)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .environment(\.colorScheme, appearance == .dark ? .dark : .light))
                renderer.scale = CGFloat(scale)
                // The first pass runs onAppear and the like; their updates show in the second.
                _ = renderer.cgImage
                try? await Task.sleep(for: .seconds(job.settle))
                guard let image = renderer.cgImage else { return false }
                window.close()
                guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return false }
                do { try png.write(to: url, options: .atomic); return true } catch { return false }
            }
            window.close()
            guard let png = rep.representation(using: .png, properties: [:]) else { return false }
            do {
                try png.write(to: url, options: .atomic)
                return true
            } catch {
                return false
            }
        }
    }

    /// Offscreen window that always draws at 2x, whatever the screens are.
    private final class RenderWindow: NSWindow {
        override var backingScaleFactor: CGFloat { 2 }
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }
}
