import UIKit
import ObjectiveC

enum LauncherDeviceApps {
    static func launch(_ identifier: String) -> Bool {
        guard let type = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type,
              let workspace = type.perform(NSSelectorFromString("defaultWorkspace"))?.takeUnretainedValue() as? NSObject else { return false }
        let selector = NSSelectorFromString("openApplicationWithBundleID:")
        guard workspace.responds(to: selector) else { return false }
        typealias Open = @convention(c) (AnyObject, Selector, NSString) -> Bool
        return unsafeBitCast(workspace.method(for: selector), to: Open.self)(workspace, selector, identifier as NSString)
    }

    static func progress(_ identifier: String) -> Double? {
        guard let type = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type,
              let workspace = type.perform(NSSelectorFromString("defaultWorkspace"))?.takeUnretainedValue() as? NSObject else { return nil }
        let selector = NSSelectorFromString("installProgressForBundleID:makeSynchronous:")
        guard workspace.responds(to: selector) else { return nil }
        typealias Getter = @convention(c) (AnyObject, Selector, NSString, Bool) -> Unmanaged<AnyObject>?
        let getter = unsafeBitCast(workspace.method(for: selector), to: Getter.self)
        return (getter(workspace, selector, identifier as NSString, false)?.takeUnretainedValue() as? Progress)?.fractionCompleted
    }

    static var available: Bool {
        guard let type = NSClassFromString("LSApplicationProxy") as? NSObject.Type else { return false }
        return class_getClassMethod(type, NSSelectorFromString("applicationProxyForIdentifier:")) != nil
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
