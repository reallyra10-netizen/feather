import Foundation

@main
struct LauncherPolicyTests {
    static func main() {
        let installed = LauncherInstalledVersion(version: "2.0.1", build: "2882")
        let cases: [(LauncherInstalledVersion?, String?, String?, LauncherAction)] = [
            (nil, "2.0.1", "2882", .install),
            (installed, "2.0.1", "2882", .launch),
            (installed, "2.0.1", "2883", .update),
            (installed, "2.0.1", "2881", .launch),
            (installed, "2.0.2", "1", .update),
            (installed, "1.9.9", "9999", .launch),
            (installed, "2.0.10", nil, .update),
            (installed, nil, nil, .launch),
            (installed, "2.0.1", nil, .launch),
            (LauncherInstalledVersion(version: "2.0", build: "1"), "2.0.0", "1", .launch),
            (LauncherInstalledVersion(version: "2.0.1-beta.2", build: "1"), "2.0.1", "1", .update),
            (installed, "2.0.1-beta.3", "9999", .launch),
            (LauncherInstalledVersion(version: "2.0.1", build: "9"), "2.0.1", "10", .update),
            (LauncherInstalledVersion(version: "2.0.1", build: "1.610637.617289"), "2.0.1", nil, .launch)
        ]
        for (index, test) in cases.enumerated() {
            precondition(LauncherPolicy.action(installed: test.0, version: test.1, build: test.2) == test.3, "action case \(index)")
        }
        precondition(!LauncherPolicy.confirms(installed: nil, target: installed), "cancel cannot confirm")
        precondition(!LauncherPolicy.confirms(installed: LauncherInstalledVersion(version: "2.0.1", build: "2881"), target: installed), "old build cannot confirm update")
        precondition(!LauncherPolicy.confirms(installed: LauncherInstalledVersion(version: "1.0.29", build: "2849"), target: installed), "old version cannot confirm update")
        precondition(LauncherPolicy.confirms(installed: installed, target: installed))
        precondition(LauncherPolicy.compare("1.10", "1.9") == .orderedDescending)
        precondition(LauncherPolicy.compare("2.0.1-beta.10", "2.0.1-beta.2") == .orderedDescending)
        let observed = LauncherPolicy.observedInstall(version: "2.0.1", build: "1.610637.617289",
            installed: nil, placeholder: nil, hasBundle: true, schemeAvailable: false)
        precondition(observed == LauncherInstalledVersion(version: "2.0.1", build: "1.610637.617289"), "missing iOS flag must not hide installed apps")
        precondition(LauncherPolicy.action(installed: observed, version: "2.0.1", build: nil) == .launch)
        precondition(LauncherPolicy.confirms(installed: observed, target: observed!), "recover the exact pending iPad install")
        precondition(LauncherPolicy.observedInstall(version: "2.0.1", build: "1", installed: nil,
            placeholder: true, hasBundle: true, schemeAvailable: true) == nil, "placeholder is not installed")
        precondition(LauncherPolicy.observedInstall(version: "2.0.1", build: "1", installed: nil,
            placeholder: nil, hasBundle: false, schemeAvailable: false) == nil, "removed proxy is not installed")
        let schemeOnly = LauncherPolicy.observedInstall(version: nil, build: nil, installed: nil,
            placeholder: nil, hasBundle: false, schemeAvailable: true)
        precondition(LauncherPolicy.action(installed: schemeOnly, version: "2.0.1", build: nil) == .launch, "scheme fallback must offer Launch")
        precondition(!LauncherPolicy.confirms(installed: schemeOnly, target: installed), "scheme cannot prove a version or authorize cleanup")
        precondition(LauncherPolicy.observedInstall(version: "2.0.1", build: "1", installed: false,
            placeholder: nil, hasBundle: true, schemeAvailable: false) == nil, "explicit removal wins over a stale URL")
        let url = URL(string: "https://example.com/current.ipa")!
        let previousURL = URL(string: "https://example.com/previous.ipa")!
        let recoveryCases: [(String?, URL?, Bool, Bool, Bool, Bool, LauncherRecovery)] = [
            (nil, nil, false, false, false, true, .fresh),
            ("game", url, true, true, false, true, .resumeSigned),
            ("game", url, false, true, false, true, .resumeImported),
            ("game", url, false, false, true, true, .resumeDownload),
            ("game", url, true, true, true, true, .resumeDownload),
            ("game", url, false, false, false, true, .restart),
            ("game", previousURL, true, true, false, true, .restart),
            ("other", url, true, true, false, true, .restart),
            ("game", url, true, true, false, false, .restart),
            ("other", url, false, false, true, true, .blocked),
            ("game", previousURL, false, false, true, true, .blocked),
            ("game", url, false, false, true, false, .blocked)
        ]
        for (index, test) in recoveryCases.enumerated() {
            precondition(LauncherPolicy.recovery(savedBundle: test.0, savedURL: test.1,
                requestedBundle: "game", requestedURL: url, signedReady: test.2, importedReady: test.3,
                downloadActive: test.4, releaseMatches: test.5) == test.6, "pending recovery case \(index)")
        }
        let files = FileManager.default
        let fixture = files.temporaryDirectory.appendingPathComponent("LauncherRecoveryTests_" + UUID().uuidString)
        let current = fixture.appendingPathComponent("tmp")
        let outside = fixture.appendingPathComponent("outside")
        let name = "FeatherInstall_00000000-0000-0000-0000-000000000001"
        try! files.createDirectory(at: current, withIntermediateDirectories: true)
        try! files.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: fixture) }
        let expectedArchive = current.appendingPathComponent(name).standardizedFileURL.resolvingSymlinksInPath()
        precondition(LauncherPolicy.archiveForCleanup(expectedArchive, temporaryDirectory: current) == expectedArchive)
        let oldArchive = fixture.appendingPathComponent("previous-container/tmp/" + name)
        precondition(LauncherPolicy.archiveForCleanup(oldArchive, temporaryDirectory: current) == expectedArchive,
            "old app container path must map to current tmp, never delete outside the sandbox")
        precondition(LauncherPolicy.archiveForCleanup(outside.appendingPathComponent(name), temporaryDirectory: current) == nil)
        precondition(LauncherPolicy.archiveForCleanup(current.appendingPathComponent("FeatherInstall_invalid"), temporaryDirectory: current) == nil)
        precondition(LauncherPolicy.archiveForCleanup(URL(string: "https://example.com/tmp/" + name)!, temporaryDirectory: current) == nil)
        try! files.createSymbolicLink(at: expectedArchive, withDestinationURL: outside)
        precondition(LauncherPolicy.archiveForCleanup(expectedArchive, temporaryDirectory: current) == nil,
            "archive symlink must not escape current tmp")
        let service = URL(string: "https://example.com/launcher/local-manifest.plist")!
        let package = URL(string: "http://127.0.0.1:6555/00000000-0000-0000-0000-000000000001.ipa")!
        let metadataURL = LauncherPolicy.manifestURL(service: service, package: package,
            identifier: "com.example.game", name: "A + B & 雪", version: "1.610637.617289")!
        let metadata = URLComponents(url: metadataURL, resolvingAgainstBaseURL: false)!.queryItems!
        precondition(metadata.first(where: { $0.name == "name" })?.value == "A + B & 雪")
        precondition(!metadataURL.absoluteString.contains("+"), "form-style parsers must preserve literal plus signs")
        precondition(metadata.first(where: { $0.name == "fetchurl" })?.value == package.absoluteString)
        precondition(metadata.first(where: { $0.name == "version" })?.value == "1.610637.617289")
        let installURL = LauncherPolicy.installLink(manifest: metadataURL)!
        let install = URLComponents(url: installURL, resolvingAgainstBaseURL: false)!.queryItems!
        precondition(installURL.scheme == "itms-services")
        precondition(install.first(where: { $0.name == "url" })?.value == metadataURL.absoluteString)
        precondition(LauncherPolicy.installLink(manifest: package) == nil)
        precondition(LauncherPolicy.manifestURL(service: package, package: package,
            identifier: "com.example.game", name: "Game", version: "1") == nil)
        precondition(LauncherPolicy.manifestURL(service: service, package: package,
            identifier: "", name: "Game", version: "1") == nil)
        print("55 launcher policy, recovery, path-confinement and installation-link checks passed")
    }
}
