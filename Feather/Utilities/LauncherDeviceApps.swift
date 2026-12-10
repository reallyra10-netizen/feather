import UIKit
import ObjectiveC

enum LauncherDeviceApps {
    static var available: Bool {
        guard let type = NSClassFromString("LSApplicationProxy") as? NSObject.Type else { return false }
        return type.responds(to: NSSelectorFromString("applicationProxyForIdentifier:"))
    }

    static func installed(_ identifier: String) -> LauncherInstalledVersion? {
        guard !identifier.isEmpty,
              let type = NSClassFromString("LSApplicationProxy") as? NSObject.Type,
              let proxy = type.perform(NSSelectorFromString("applicationProxyForIdentifier:"), with: identifier)?.takeUnretainedValue() as? NSObject
        else { return nil }
        func object(_ target: NSObject, _ key: String) -> AnyObject? {
            let selector = NSSelectorFromString(key)
            guard target.responds(to: selector) else { return nil }
            return target.perform(selector)?.takeUnretainedValue()
        }
        func flag(_ target: NSObject, _ key: String) -> Bool? {
            let selector = NSSelectorFromString(key)
            guard target.responds(to: selector) else { return nil }
            typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
            return unsafeBitCast(target.method(for: selector), to: Getter.self)(target, selector)
        }
        let state = object(proxy, "appState") as? NSObject
        let isInstalled = state.flatMap { flag($0, "isInstalled") } ?? flag(proxy, "isInstalled") ?? false
        guard isInstalled, flag(proxy, "isPlaceholder") != true,
              let version = object(proxy, "shortVersionString") as? String, !version.isEmpty
        else { return nil }
        return LauncherInstalledVersion(version: version, build: object(proxy, "bundleVersion") as? String ?? "")
    }
}
