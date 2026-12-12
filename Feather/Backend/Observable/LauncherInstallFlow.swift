import Foundation
import SwiftUI
import AltSourceKit
import CoreData

struct LauncherPendingInstall: Codable {
    let bundleID: String
    let downloadURL: URL
    var expectedVersion: String?
    var expectedBuild: String?
    var importedUUID: String?
    var signedUUID: String?
    var target: LauncherInstalledVersion?
    var archiveDirectory: URL?
}

@MainActor
final class LauncherInstallFlow: ObservableObject {
    static let shared = LauncherInstallFlow()
    @Published var busyBundle: String?
    @Published var phase = ""
    @Published var needsCertificate = false
    @Published var error: String?
    @Published var installation: AnyApp?
    @Published private(set) var deviceRevision = 0
    private(set) var pending: LauncherPendingInstall?
    var deviceLookupAvailable: Bool { LauncherDeviceApps.available }

    init() {
        if let data = UserDefaults.standard.data(forKey: LauncherConfig.pendingKey) {
            pending = try? JSONDecoder().decode(LauncherPendingInstall.self, from: data)
        }
    }

    func action(for app: ASRepository.App) -> LauncherAction {
        LauncherPolicy.action(installed: LauncherDeviceApps.installed(app.id ?? ""),
                              version: app.currentVersion, build: app.currentAppVersion?.build)
    }

    func launch(_ identifier: String) {
        guard LauncherDeviceApps.launch(identifier) else {
            error = "The app couldn't be opened. Check that it is installed and trusted in iOS Settings."
            return
        }
    }

    func begin(app: ASRepository.App, repository: ASRepository) {
        guard busyBundle == nil else { return }
        guard let id = app.id, !id.isEmpty,
              let url = app.currentDownloadUrl, url.scheme == "https",
              id != Bundle.main.bundleIdentifier else {
            error = "This game cannot be installed from the current listing."
            return
        }
        reconcile()
        guard let cert = Storage.shared.getCertificate(for: UserDefaults.standard.integer(forKey: "feather.selectedCert")),
              !cert.revoked, let expiration = cert.expiration, expiration > Date(),
              let p12 = Storage.shared.getFile(.certificate, from: cert),
              let profile = Storage.shared.getFile(.provision, from: cert),
              FileManager.default.fileExists(atPath: p12.path), FileManager.default.fileExists(atPath: profile.path)
        else { needsCertificate = true; return }
        let password = cert.password ?? ""
        busyBundle = id
        phase = "Checking certificate…"
        Task {
            let valid = await Task.detached(priority: .userInitiated) {
                FR.checkPasswordForCertificate(for: p12, with: password, using: profile)
            }.value
            guard valid else { busyBundle = nil; needsCertificate = true; return }
            let saved = pending
            let signed = saved.flatMap { job in job.signedUUID.flatMap { Storage.shared.getSigned(uuid: $0) } }
            let downloadedApp = saved.flatMap { job in job.importedUUID.flatMap { Storage.shared.getImported(uuid: $0) } }
            let signedDirectory = signed.flatMap { Storage.shared.getAppDirectory(for: $0) }
            let importedDirectory = downloadedApp.flatMap { Storage.shared.getAppDirectory(for: $0) }
            let importedReady = importedDirectory.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            let hasProfile = signedDirectory.map {
                FileManager.default.fileExists(atPath: $0.appendingPathComponent("embedded.mobileprovision").path)
            } ?? false
            let signedReady = signedDirectory != nil && saved?.target != nil &&
                ((hasProfile && signed?.certificate?.uuid == cert.uuid) || importedReady)
            let active = saved.flatMap { job in
                DownloadManager.shared.downloads.first {
                    $0.launcherInstall && $0.id == job.bundleID && $0.url == job.downloadURL
                }
            }
            let recovery = LauncherPolicy.recovery(savedBundle: saved?.bundleID, savedURL: saved?.downloadURL,
                requestedBundle: id, requestedURL: url, signedReady: signedReady,
                importedReady: importedReady, downloadActive: active != nil,
                releaseMatches: saved?.expectedVersion == app.currentVersion && saved?.expectedBuild == app.currentAppVersion?.build)
            switch recovery {
            case .resumeSigned:
                if let saved, let uuid = saved.signedUUID, let signed {
                    if signed.certificate?.uuid != cert.uuid || !hasProfile {
                        guard let importedUUID = saved.importedUUID else {
                            fail("Clear this download to sign it with the new certificate."); return
                        }
                        do {
                            try removeApp(uuid: uuid, signed: true)
                            pending?.signedUUID = nil
                            pending?.target = nil
                            persist()
                            imported(uuid: importedUUID)
                        } catch { fail("Couldn't prepare the download for the new certificate.") }
                        return
                    }
                    phase = "Installing…"
                    installation = AnyApp(base: signed)
                    return
                }
            case .resumeImported:
                if let uuid = saved?.importedUUID {
                    imported(uuid: uuid)
                    return
                }
            case .resumeDownload:
                phase = (active?.progress ?? 0) >= 1 ? "Preparing…" : "Downloading…"
                active?.task?.resume()
                return
            case .blocked:
                busyBundle = saved?.bundleID
                phase = "Downloading…"
                error = "A download is still running. Wait for it to finish before starting this installation."
                return
            case .restart:
                // Устаревшая запись не блокирует повторную загрузку. Старые файлы сохраняются.
                if let saved, let data = try? JSONEncoder().encode(saved) {
                    UserDefaults.standard.set(data, forKey: LauncherConfig.recoveredKey)
                }
                pending = nil
                persist()
            case .fresh:
                break
            }
            pending = LauncherPendingInstall(bundleID: id, downloadURL: url,
                expectedVersion: app.currentVersion, expectedBuild: app.currentAppVersion?.build)
            persist()
            phase = "Downloading…"
            _ = DownloadManager.shared.startDownload(from: url, id: id,
                sourceProvenance: SourceAppProvenance(sourceURL: LauncherConfig.repositoryURL, repository: repository, app: app),
                launcherInstall: true)
        }
    }

    func imported(uuid: String) {
        guard var job = pending, let imported = Storage.shared.getImported(uuid: uuid) else {
            fail("The downloaded app could not be imported."); return
        }
        job.importedUUID = uuid
        pending = job
        persist()
        guard imported.identifier == job.bundleID, imported.identifier != Bundle.main.bundleIdentifier else {
            fail("The downloaded app's identifier does not match the listing."); return
        }
        if let expected = job.expectedVersion, LauncherPolicy.compare(imported.version ?? "", expected) != .orderedSame {
            fail("The downloaded app's version does not match the listing. Clear this download and refresh Home."); return
        }
        guard let certificate = Storage.shared.getCertificate(for: UserDefaults.standard.integer(forKey: "feather.selectedCert")),
              !certificate.revoked, (certificate.expiration ?? .distantPast) > Date() else {
            busyBundle = nil; needsCertificate = true; return
        }
        phase = "Preparing signing files…"
        busyBundle = job.bundleID
        // Подпись сохраняет исходные идентификатор, версию и содержимое приложения.
        var options = Options.defaultOptions
        options.post_installAppAfterSigned = true
        options.post_deleteAppAfterSigned = false
        let handler = SigningHandler(app: imported, options: options)
        handler.appCertificate = certificate
        handler.onStage = { [weak self] stage in self?.phase = stage }
        Task {
            do {
                try await handler.copy()
                try await handler.modify()
                try await handler.clean()
                guard let signed = Storage.shared.getSigned(uuid: handler.signedUUID),
                      let directory = Storage.shared.getAppDirectory(for: signed),
                      let bundle = Bundle(url: directory),
                      let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                      let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                pending?.signedUUID = handler.signedUUID
                persist()
                if let expected = job.expectedBuild, LauncherPolicy.compare(build, expected) != .orderedSame {
                    fail("The downloaded app's build does not match the listing. Clear this download and refresh Home."); return
                }
                if LauncherPolicy.action(installed: LauncherDeviceApps.installed(job.bundleID), version: version, build: build) == .launch {
                    fail("This download is already installed or older than your installed app. Refresh Home for the latest version."); return
                }
                pending?.target = LauncherInstalledVersion(version: version, build: build)
                persist()
                phase = "Installing…"
                if OptionsManager.shared.options.post_installAppAfterSigned {
                    installation = AnyApp(base: signed)
                } else {
                    busyBundle = nil
                    error = "Signing finished. Tap Install again to continue installation."
                }
            } catch {
                try? await handler.clean()
                fail(error.localizedDescription)
            }
        }
    }

    func trackArchive(_ directory: URL, signedUUID: String?) throws {
        guard let job = pending, job.signedUUID != nil, signedUUID == job.signedUUID else { return }
        if let old = job.archiveDirectory, old != directory { try removeArchive(old) }
        pending?.archiveDirectory = directory
        persist()
    }

    func reconcile() {
        deviceRevision += 1
        guard let job = pending, let target = job.target else { return }
        let installed = LauncherDeviceApps.installed(job.bundleID)
        guard LauncherPolicy.confirms(installed: installed, target: target) else {
            // Схема подтверждает наличие, но не точную версию. Сохранить файлы.
            if installed?.version.isEmpty == true, phase == "Installing…" {
                closeInstallation()
            }
            return
        }
        do {
            if UserDefaults.standard.bool(forKey: LauncherConfig.cleanupKey) {
                if let uuid = job.importedUUID { try removeApp(uuid: uuid, signed: false) }
                if let uuid = job.signedUUID { try removeApp(uuid: uuid, signed: true) }
            }
            if let archive = job.archiveDirectory { try removeArchive(archive) }
            pending = nil
            persist()
            installation = nil
            busyBundle = nil
            phase = ""
        } catch {
            fail("The game is installed, but some temporary files could not be removed. Open Home again to retry cleanup.")
        }
    }

    func completed() { reconcile() }

    func closeInstallation() {
        busyBundle = nil
        installation = nil
        phase = ""
    }

    func dismissed() {
        if pending != nil && busyBundle != nil { fail("Installation was not confirmed. Tap Install to retry.") }
    }

    func discardDownload() {
        guard busyBundle == nil, let job = pending else { return }
        do {
            if let uuid = job.importedUUID { try removeApp(uuid: uuid, signed: false) }
            if let uuid = job.signedUUID { try removeApp(uuid: uuid, signed: true) }
            if let archive = job.archiveDirectory { try removeArchive(archive) }
            pending = nil
            persist()
            error = nil
        } catch { self.error = "Couldn't remove this download. Please try again." }
    }

    func fail(_ message: String) {
        // Не считать исчезнувший индикатор успешной установкой.
        busyBundle = nil
        installation = nil
        phase = ""
        error = message
        if pending?.importedUUID == nil && pending?.signedUUID == nil {
            pending = nil
            persist()
        }
    }

    private func persist() {
        if let pending, let data = try? JSONEncoder().encode(pending) {
            UserDefaults.standard.set(data, forKey: LauncherConfig.pendingKey)
        } else { UserDefaults.standard.removeObject(forKey: LauncherConfig.pendingKey) }
    }

    private func removeApp(uuid: String, signed: Bool) throws {
        guard UUID(uuidString: uuid) != nil else { throw CocoaError(.fileWriteInvalidFileName) }
        let app: AppInfoPresentable? = signed ? Storage.shared.getSigned(uuid: uuid) : Storage.shared.getImported(uuid: uuid)
        let directory = signed ? FileManager.default.signed(uuid) : FileManager.default.unsigned(uuid)
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
        if let app { Storage.shared.deleteApp(for: app) }
    }

    private func removeArchive(_ directory: URL) throws {
        guard let resolved = LauncherPolicy.archiveForCleanup(directory,
            temporaryDirectory: FileManager.default.temporaryDirectory)
        else { throw CocoaError(.fileWriteInvalidFileName) }
        if FileManager.default.fileExists(atPath: resolved.path) { try FileManager.default.removeItem(at: resolved) }
    }
}
