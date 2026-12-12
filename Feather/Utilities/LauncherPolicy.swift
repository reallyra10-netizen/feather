import Foundation

enum LauncherAction: String { case install = "Install", launch = "Launch", update = "Update" }

struct LauncherInstalledVersion: Codable, Equatable {
    let version: String
    let build: String
}

enum LauncherPolicy {
    static func observedInstall(version: String?, build: String?, installed: Bool?,
                                placeholder: Bool?, hasBundle: Bool, schemeAvailable: Bool) -> LauncherInstalledVersion? {
        guard placeholder != true else { return nil }
        // Отсутствующий селектор не означает, что приложения нет на устройстве.
        let present = installed ?? hasBundle
        guard present || schemeAvailable else { return nil }
        guard present else { return LauncherInstalledVersion(version: "", build: "") }
        return LauncherInstalledVersion(version: version ?? "", build: build ?? "")
    }

    static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        func parts(_ value: String) -> (String, String?) {
            let clean = value.split(separator: "+", maxSplits: 1).first.map(String.init) ?? value
            let pieces = clean.split(separator: "-", maxSplits: 1).map(String.init)
            var numbers = (pieces.first ?? "").split(separator: ".").map(String.init)
            while numbers.count > 1 && numbers.last == "0" { numbers.removeLast() }
            return (numbers.joined(separator: "."), pieces.count > 1 ? pieces[1] : nil)
        }
        let a = parts(lhs), b = parts(rhs)
        let main = a.0.compare(b.0, options: .numeric)
        if main != .orderedSame { return main }
        switch (a.1, b.1) {
        case (nil, nil): return .orderedSame
        case (nil, _): return .orderedDescending
        case (_, nil): return .orderedAscending
        case (let x?, let y?): return x.compare(y, options: .numeric)
        }
    }

    static func action(installed: LauncherInstalledVersion?, version: String?, build: String?) -> LauncherAction {
        guard let installed else { return .install }
        guard !installed.version.isEmpty else { return .launch }
        guard let version, !version.isEmpty else { return .launch }
        let result = compare(version, installed.version)
        if result == .orderedDescending { return .update }
        if result == .orderedSame, let build, !build.isEmpty,
           compare(build, installed.build) == .orderedDescending { return .update }
        return .launch
    }

    static func confirms(installed: LauncherInstalledVersion?, target: LauncherInstalledVersion) -> Bool {
        guard let installed, !installed.version.isEmpty else { return false }
        return compare(installed.version, target.version) == .orderedSame
            && (target.build.isEmpty || compare(installed.build, target.build) == .orderedSame)
    }
}
