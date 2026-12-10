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
        print("20 launcher version, action and installation-confirmation checks passed")
    }
}
