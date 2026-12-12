import UIKit
import ObjectiveC

enum LauncherDeviceApps {
    private static func schemeURL(_ identifier: String) -> URL? {
        LauncherConfig.appSchemes[identifier].flatMap { URL(string: "\($0)://") }
    }

    static func launch(_ identifier: String) -> Bool {
        if let url = schemeURL(identifier), UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
            return true
        }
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
        guard !identifier.isEmpty else { return nil }
        let schemeAvailable = schemeURL(identifier).map { UIApplication.shared.canOpenURL($0) } ?? false
        let selector = NSSelectorFromString("applicationProxyForIdentifier:")
        let type = NSClassFromString("LSApplicationProxy") as? NSObject.Type
        let proxy = type.flatMap { type -> NSObject? in
            guard class_getClassMethod(type, selector) != nil else { return nil }
            return type.perform(selector, with: identifier)?.takeUnretainedValue() as? NSObject
        }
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
        let state = proxy.flatMap { object($0, "appState") as? NSObject }
        return LauncherPolicy.observedInstall(
            version: proxy.flatMap { object($0, "shortVersionString") as? String },
            build: proxy.flatMap { object($0, "bundleVersion") as? String },
            installed: state.flatMap { flag($0, "isInstalled") } ?? proxy.flatMap { flag($0, "isInstalled") },
            placeholder: proxy.flatMap { flag($0, "isPlaceholder") },
            hasBundle: proxy.flatMap { object($0, "bundleURL") as? URL }?.isFileURL == true,
            schemeAvailable: schemeAvailable)
    }
}
