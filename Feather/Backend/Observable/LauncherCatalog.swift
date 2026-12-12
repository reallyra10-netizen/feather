import Foundation
import AltSourceKit
import SwiftUI

enum LauncherConfig {
    static let repositoryURL = URL(string: "https://api.rosryo.com/launcher/repo.json")!
    static let manifestServiceURL = URL(string: "https://api.rosryo.com/launcher/local-manifest.plist")!
    static let transportMigrationKey = "RYOLauncher.manifestTransport.v1"
    static let refreshInterval: TimeInterval = 60
    static let requestTimeout: TimeInterval = 30
    static let handoffTimeout: TimeInterval = 15
    static let installTimeout: TimeInterval = 900
    static let pollingNanoseconds: UInt64 = 500_000_000
    static let splashNanoseconds: UInt64 = 1_200_000_000
    static let pendingKey = "RYOLauncher.pendingInstall.v1"
    static let recoveredKey = "RYOLauncher.recoveredInstall.v1"
    static let cleanupKey = "Feather.deleteAfterInstall"
    // Источник: urlScheme в проверенном каталоге установленного приложения.
    static let appSchemes = ["com.rosryo.ios": "rosmobile"]
}

@MainActor
final class LauncherCatalog: ObservableObject {
    static let shared = LauncherCatalog()
    @Published private(set) var repository: ASRepository?
    @Published private(set) var isLoading = false
    @Published private(set) var error: String?
    private let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("launcher-repository.json")

    init() {
        if let data = try? Data(contentsOf: cache) { repository = try? JSONDecoder().decode(ASRepository.self, from: data) }
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            var request = URLRequest(url: LauncherConfig.repositoryURL, cachePolicy: .reloadIgnoringLocalCacheData,
                                     timeoutInterval: LauncherConfig.requestTimeout)
            request.setValue("RYO-Launcher", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
            let decoded = try JSONDecoder().decode(ASRepository.self, from: data)
            var seen = Set<String>()
            var filtered = decoded
            filtered.apps = decoded.apps.filter { app in
                guard let id = app.id, !id.isEmpty else { return false }
                return seen.insert(id).inserted
            }
            repository = filtered
            try? data.write(to: cache, options: .atomic)
            error = nil
        } catch {
            self.error = repository == nil ? "Couldn't load games. Check your connection." : "Offline — showing your last game list."
        }
    }
}
