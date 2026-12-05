import Foundation
import SystemExtensions

/// Activates/deactivates the bundled camera extension and, at app start, updates an installed
/// older version to the bundled one.
@MainActor
final class ExtensionInstaller: NSObject, ObservableObject {
    @Published var status = ""
    private var activating = true
    @Published var needsApproval = false
    /// True from the moment the app starts an automatic update (until it ends): the
    /// "older version" hint of the sink check then is not needed.
    @Published private(set) var autoUpdating = false
    /// Gets every status line, so it also shows in the app log.
    var onLog: ((String) -> Void)?

    private var propertiesRequest: OSSystemExtensionRequest?
    private var checkedForUpdate = false
    /// "1.1 → 1.3.1" while an automatic update runs.
    private var updateLabel: String?

    private func setStatus(_ text: String) {
        status = text
        onLog?(text)
    }

    func activate() {
        activating = true
        updateLabel = nil
        setStatus("Virtuelle Kamera wird installiert …")
        submitActivation()
    }

    private func submitActivation() {
        let request = OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier: LumixCamShared.extensionBundleID,
                                                                 queue: .main)
        request.delegate = self
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    func deactivate() {
        activating = false
        updateLabel = nil
        autoUpdating = false
        setStatus("Virtuelle Kamera wird entfernt …")
        let request = OSSystemExtensionRequest.deactivationRequest(forExtensionWithIdentifier: LumixCamShared.extensionBundleID,
                                                                   queue: .main)
        request.delegate = self
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    // MARK: Automatic update

    /// Version of the extension inside this app bundle.
    private static var bundledVersion: (build: String, short: String)? {
        let dir = Bundle.main.bundleURL.appendingPathComponent("Contents/Library/SystemExtensions")
        let url = dir.appendingPathComponent("\(LumixCamShared.extensionBundleID).systemextension")
        guard let bundle = Bundle(url: url),
              let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String else { return nil }
        let short = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? build
        return (build, short)
    }

    private static func isOlder(_ a: String, than b: String) -> Bool {
        a.compare(b, options: .numeric) == .orderedAscending
    }

    /// Once per app start: asks the system which versions of the extension it knows. Only an
    /// installed (not removed) older version is replaced; a first install stays manual.
    func checkForUpdate() {
        guard !checkedForUpdate else { return }
        checkedForUpdate = true
        let request = OSSystemExtensionRequest.propertiesRequest(forExtensionWithIdentifier: LumixCamShared.extensionBundleID,
                                                                 queue: .main)
        request.delegate = self
        propertiesRequest = request
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    private func evaluate(_ found: [OSSystemExtensionProperties]) {
        guard let bundled = Self.bundledVersion else { return }
        // Removed versions ("waiting to uninstall on reboot") do not count: the user removed it.
        let installed = found.filter { !$0.isUninstalling }
        guard let newest = installed.max(by: { Self.isOlder($0.bundleVersion, than: $1.bundleVersion) }) else {
            return // not installed (or removed): installing stays the user's decision
        }
        if !Self.isOlder(newest.bundleVersion, than: bundled.build) {
            // Up to date (or newer). Still waiting for approval: say so.
            if newest.isAwaitingUserApproval, !newest.isEnabled {
                needsApproval = true
                setStatus("Virtuelle Kamera \(newest.bundleShortVersion) wartet auf Freigabe: Systemeinstellungen → Allgemein → Anmeldeobjekte & Erweiterungen → Kameraerweiterungen → „\(LumixCamShared.deviceName)“ erlauben.")
            }
            return
        }
        let old = installed.first(where: \.isEnabled) ?? newest
        activating = true
        autoUpdating = true
        updateLabel = "\(old.bundleShortVersion) → \(bundled.short)"
        setStatus("Virtuelle Kamera wird aktualisiert (\(old.bundleShortVersion) → \(bundled.short)) … Laufende Videocalls verlieren die Kamera dabei kurz.")
        submitActivation()
    }
}

extension ExtensionInstaller: OSSystemExtensionRequestDelegate {
    nonisolated func request(_ request: OSSystemExtensionRequest,
                             actionForReplacingExtension existing: OSSystemExtensionProperties,
                             withExtension ext: OSSystemExtensionProperties) -> OSSystemExtensionRequest.ReplacementAction {
        .replace
    }

    nonisolated func request(_ request: OSSystemExtensionRequest, foundProperties properties: [OSSystemExtensionProperties]) {
        Task { @MainActor in self.evaluate(properties) }
    }

    nonisolated func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        Task { @MainActor in
            self.needsApproval = true
            self.setStatus("Bitte in Systemeinstellungen → Allgemein → Anmeldeobjekte & Erweiterungen → Kameraerweiterungen „\(LumixCamShared.deviceName)“ erlauben.")
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        Task { @MainActor in
            if request === self.propertiesRequest { return }
            self.needsApproval = false
            let label = self.updateLabel
            self.updateLabel = nil
            self.autoUpdating = false
            if result == .willCompleteAfterReboot {
                self.setStatus("Neustart des Macs nötig, um die Änderung abzuschließen.")
            } else if let label {
                self.setStatus("Virtuelle Kamera aktualisiert (\(label)). In Videocall-Apps die Kamera ggf. neu auswählen.")
            } else {
                self.setStatus(self.activating ? "Virtuelle Kamera installiert." : "Virtuelle Kamera entfernt.")
            }
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        let ns = error as NSError
        let hint: String
        switch OSSystemExtensionError.Code(rawValue: ns.code) {
        case .unsupportedParentBundleLocation:
            hint = "Die App muss in /Programme (Applications) liegen."
        case .missingEntitlement, .validationFailed, .codeSignatureInvalid:
            hint = "Signierung/Entitlement fehlt – meist ist ein bezahlter Apple-Developer-Account nötig (siehe README)."
        case .extensionNotFound:
            hint = "Die Erweiterung ist nicht im App-Bundle enthalten."
        default:
            hint = ns.localizedDescription
        }
        let detail = "\(ns.domain) \(ns.code): \(ns.localizedDescription)"
        NSLog("LumixCam extension request failed: %@", detail)
        Task { @MainActor in
            if request === self.propertiesRequest {
                // The version check is a convenience: failing it only means no automatic update.
                NSLog("LumixCam: extension version check failed: %@", detail)
                return
            }
            let wasUpdate = self.updateLabel != nil
            self.updateLabel = nil
            self.autoUpdating = false
            self.setStatus("Virtuelle Kamera: \(wasUpdate ? "Aktualisierung fehlgeschlagen" : "Fehler") – \(hint) [\(detail)]")
        }
    }
}
