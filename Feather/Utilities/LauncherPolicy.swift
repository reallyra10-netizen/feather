import Foundation

enum LauncherAction: String { case install = "Install", launch = "Launch", update = "Update" }
enum LauncherRecovery: Equatable { case fresh, resumeSigned, resumeImported, resumeDownload, restart, blocked }

struct LauncherInstalledVersion: Codable, Equatable {
    let version: String
    let build: String
}

enum LauncherPolicy {
    static func manifestURL(service: URL, package: URL, identifier: String, name: String, version: String) -> URL? {
        guard service.scheme == "https", ["http", "https"].contains(package.scheme ?? ""),
              !identifier.isEmpty, !name.isEmpty, !version.isEmpty,
              var components = URLComponents(url: service, resolvingAgainstBaseURL: false) else { return nil }
        components.queryItems = [URLQueryItem(name: "bundleid", value: identifier),
            URLQueryItem(name: "name", value: name), URLQueryItem(name: "version", value: version),
            URLQueryItem(name: "fetchurl", value: package.absoluteString)]
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    static func installLink(manifest: URL) -> URL? {
        guard manifest.scheme == "https" else { return nil }
        var components = URLComponents()
        components.scheme = "itms-services"
        components.host = ""
        components.queryItems = [URLQueryItem(name: "action", value: "download-manifest"),
            URLQueryItem(name: "url", value: manifest.absoluteString)]
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    static func archiveForCleanup(_ saved: URL, temporaryDirectory: URL) -> URL? {
        let prefix = "FeatherInstall_"
        let name = saved.lastPathComponent
        let parent = saved.deletingLastPathComponent().standardizedFileURL
        guard saved.isFileURL, name.hasPrefix(prefix),
              UUID(uuidString: String(name.dropFirst(prefix.count))) != nil,
              parent == temporaryDirectory.standardizedFileURL || parent.lastPathComponent == "tmp" else { return nil }
        // После обновления меняется корень контейнера. Удалять можно только из текущего tmp.
        let root = temporaryDirectory.standardizedFileURL.resolvingSymlinksInPath()
        let candidate = root.appendingPathComponent(name, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
        guard candidate.deletingLastPathComponent() == root else { return nil }
        return candidate
    }

    static func recovery(savedBundle: String?, savedURL: URL?, requestedBundle: String, requestedURL: URL,
                         signedReady: Bool, importedReady: Bool, downloadActive: Bool,
                         releaseMatches: Bool = true) -> LauncherRecovery {
        guard let savedBundle else { return .fresh }
        guard savedBundle == requestedBundle, savedURL == requestedURL, releaseMatches else {
            return downloadActive ? .blocked : .restart
        }
        if downloadActive { return .resumeDownload }
        if signedReady { return .resumeSigned }
        if importedReady { return .resumeImported }
        return .restart
    }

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
