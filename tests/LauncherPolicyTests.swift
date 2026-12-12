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
        print("28 launcher version, device observation and installation-confirmation checks passed")
    }
}
