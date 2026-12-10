import SwiftUI
import AltSourceKit
import NimbleViews
import NukeUI

struct LauncherHomeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var catalog = LauncherCatalog.shared
    @StateObject private var flow = LauncherInstallFlow.shared
    @StateObject private var downloads = DownloadManager.shared
    @State private var search = ""
    @State private var showSettings = false
    private let refreshTimer = Timer.publish(every: LauncherConfig.refreshInterval, on: .main, in: .common).autoconnect()

    private var apps: [ASRepository.App] {
        (catalog.repository?.apps ?? []).filter {
            search.isEmpty || $0.currentName.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NBNavigationView("Home") {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(spacing: 14) {
                        Image("LauncherLogo").resizable().scaledToFit().frame(width: 58, height: 58)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("RYO GAMES").font(.title2.bold())
                            Text("Your games. Ready to play.").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    if let error = catalog.error {
                        HStack {
                            Label(error, systemImage: "wifi.exclamationmark").font(.footnote)
                            Spacer()
                            Button("Retry") { Task { await catalog.refresh() } }
                        }.foregroundStyle(.secondary)
                    }
                    if catalog.repository == nil && catalog.isLoading {
                        ProgressView("Loading games…").frame(maxWidth: .infinity, minHeight: 180)
                    } else if apps.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "square.grid.2x2").font(.largeTitle)
                            Text(search.isEmpty ? "No games available" : "No matching games").font(.headline)
                            Button("Refresh") { Task { await catalog.refresh() } }
                        }.frame(maxWidth: .infinity, minHeight: 180)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 20)], spacing: 20) {
                            ForEach(apps, id: \.id) { app in card(app) }
                        }
                    }
                }.padding(24).frame(maxWidth: 1200, alignment: .leading).frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .searchable(text: $search)
            .refreshable { await catalog.refresh() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await catalog.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(catalog.isLoading).accessibilityLabel("Refresh games")
                }
            }
        }
        .task { await catalog.refresh(); flow.reconcile() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { flow.reconcile(); Task { await catalog.refresh() } }
        }
        .onReceive(refreshTimer) { _ in
            if scenePhase == .active { flow.reconcile(); Task { await catalog.refresh() } }
        }
        .alert("Certificate required", isPresented: $flow.needsCertificate) {
            Button("Open Settings") { showSettings = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Add a valid P12, its password, and a matching provisioning profile in Settings → Certificates, then tap Install again.")
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .alert("Installation", isPresented: Binding(get: { flow.error != nil }, set: { if !$0 { flow.error = nil } })) {
            if flow.pending != nil && flow.busyBundle == nil {
                Button("Clear Download", role: .destructive) { flow.discardDownload() }
            }
            Button("OK", role: .cancel) { flow.error = nil }
        } message: { Text(flow.error ?? "") }
    }

    private func card(_ app: ASRepository.App) -> some View {
        let identifier = app.id ?? ""
        let action = flow.action(for: app)
        return VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                LazyImage(url: app.iconURL) { state in
                    if let image = state.image { image.resizable().scaledToFill() }
                    else { Image(systemName: "app.fill").resizable().padding(16).foregroundStyle(.secondary) }
                }.frame(width: 76, height: 76).clipShape(RoundedRectangle(cornerRadius: 18))
                VStack(alignment: .leading, spacing: 5) {
                    Text(app.currentName).font(.title3.bold()).lineLimit(2)
                    Text(app.currentVersion.map { "Version \($0)" } ?? "")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            Text(app.currentDescription ?? "Ready to install and play.")
                .font(.subheadline).foregroundStyle(.secondary).lineLimit(3).frame(minHeight: 40, alignment: .top)
            if let download = downloads.getDownload(by: identifier), flow.busyBundle == identifier {
                LauncherDownloadProgress(download: download)
            }
            Button {
                if action == .launch { UIApplication.openApp(with: identifier) }
                else if let repository = catalog.repository { flow.begin(app: app, repository: repository) }
            } label: {
                HStack(spacing: 8) {
                    if flow.busyBundle == identifier { ProgressView().tint(.white) }
                    else { Image(systemName: action == .launch ? "play.fill" : "arrow.down.to.line") }
                    Text(flow.busyBundle == identifier ? flow.phase : action.rawValue).font(.headline)
                }.frame(maxWidth: .infinity).padding(.vertical, 13)
            }
            .buttonStyle(.borderedProminent)
            .disabled(flow.busyBundle != nil || !flow.deviceLookupAvailable || identifier.isEmpty)
            if !flow.deviceLookupAvailable {
                Text("App status is unavailable on this device.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(22).background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }
}

private struct LauncherDownloadProgress: View {
    @ObservedObject var download: Download
    var body: some View {
        VStack(spacing: 5) {
            ProgressView(value: download.overallProgress)
            Text(download.progress < 1 ? "Downloading…" : "Preparing…").font(.caption).foregroundStyle(.secondary)
        }
    }
}
