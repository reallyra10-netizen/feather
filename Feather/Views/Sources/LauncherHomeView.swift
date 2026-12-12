import SwiftUI
import AltSourceKit
import NimbleViews
import NukeUI

struct LauncherHomeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var catalog = LauncherCatalog.shared
    @StateObject private var flow = LauncherInstallFlow.shared
    @StateObject private var downloads = DownloadManager.shared
    @State private var panel: Panel?
    private let refreshTimer = Timer.publish(every: LauncherConfig.refreshInterval, on: .main, in: .common).autoconnect()

    private enum Panel: String, Identifiable {
        case certificates, settings
        var id: String { rawValue }
    }

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < 600
            let padding: CGFloat = compact ? 20 : 30
            let contentWidth = max(geometry.size.width - padding * 2, 0)
            ZStack {
                Image("LauncherBackdrop").resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped().ignoresSafeArea()
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.42), location: 0),
                    .init(color: .black.opacity(0.06), location: 0.35),
                    .init(color: .black.opacity(0.12), location: 0.6),
                    .init(color: .black.opacity(0.72), location: 1)
                ], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                VStack(spacing: 18) {
                    header(compact: compact)
                    Spacer(minLength: 25)
                    if let error = catalog.error {
                        HStack(spacing: 10) {
                            Image(systemName: "wifi.exclamationmark")
                            Text(error).font(.caption)
                            Spacer(minLength: 8)
                            Button("Retry", action: refresh).font(.caption.bold())
                        }.padding(14).background(LauncherGlass(radius: 14))
                    }
                    HStack {
                        Text("ALL GAMES").font(.caption2.weight(.semibold)).tracking(2)
                        Spacer()
                        if !compact { Text("Your games. Ready to play.").font(.caption) }
                    }.foregroundStyle(.white.opacity(0.88))
                    library(width: contentWidth, compact: compact)
                }.padding(padding)
            }.frame(width: geometry.size.width, height: geometry.size.height)
        }
        .foregroundStyle(.white).tint(.white).environment(\.colorScheme, .dark)
        .task { await catalog.refresh(); flow.reconcile() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { flow.reconcile(); refresh() }
        }
        .onReceive(refreshTimer) { _ in
            if scenePhase == .active { flow.reconcile(); refresh() }
        }
        .sheet(item: $panel) { selection in
            Group {
                switch selection {
                case .certificates:
                    NBNavigationView("Certificates") {
                        CertificatesView().toolbar {
                            ToolbarItem(placement: .topBarLeading) { Button("Done") { panel = nil } }
                        }
                    }
                case .settings:
                    SettingsView().toolbar {
                        ToolbarItem(placement: .topBarLeading) { Button("Done") { panel = nil } }
                    }
                }
            }.tint(.white)
        }
        .alert("Certificate required", isPresented: $flow.needsCertificate) {
            Button("Open Certificates") { panel = .certificates }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Add a valid P12, its password, and a matching provisioning profile in Certificates, then tap Install again.")
        }
        .alert("Installation", isPresented: Binding(get: { flow.error != nil }, set: { if !$0 { flow.error = nil } })) {
            if flow.pending != nil && flow.busyBundle == nil {
                Button("Clear Download", role: .destructive) { flow.discardDownload() }
            }
            Button("OK", role: .cancel) { flow.error = nil }
        } message: { Text(flow.error ?? "") }
    }

    private func refresh() { Task { await catalog.refresh() } }

    private func header(compact: Bool) -> some View {
        HStack(spacing: 16) {
            HStack(spacing: 10) {
                Image("LauncherLogo").resizable().scaledToFit().frame(width: 40, height: 40)
                if !compact { Text("RYO GAMES").font(.subheadline.weight(.bold)).tracking(1) }
            }
            Spacer(minLength: 0)
            HStack(spacing: 3) {
                navigation("Home", icon: "house", selection: nil, compact: compact)
                navigation("Certificates", icon: "checkmark.seal", selection: .certificates, compact: compact)
                navigation("Settings", icon: "slider.horizontal.3", selection: .settings, compact: compact)
            }.padding(4).background(LauncherGlass(radius: 17))
        }
    }

    private func navigation(_ title: String, icon: String, selection: Panel?, compact: Bool) -> some View {
        Button {
            panel = selection
            if selection == nil { flow.reconcile(); refresh() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 16))
                if !compact { Text(title).font(.subheadline) }
            }
            .frame(minWidth: compact ? 22 : nil, minHeight: 22)
            .padding(.horizontal, compact ? 11 : 14).padding(.vertical, 11)
            .background {
                if panel == selection { RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.17)) }
            }
        }.buttonStyle(.plain).accessibilityLabel(title)
    }

    @ViewBuilder
    private func library(width: CGFloat, compact: Bool) -> some View {
        if let apps = catalog.repository?.apps, !apps.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(apps, id: \.id) { app in
                        dock(app, compact: compact).frame(width: min(width, apps.count == 1 ? 620 : 540))
                    }
                }
                .frame(minWidth: width, alignment: apps.count == 1 ? .center : .leading)
                .padding(.vertical, 2)
            }.fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(spacing: 14) {
                if catalog.isLoading { ProgressView("Loading games…").tint(.white) }
                else {
                    Text("No games available").font(.headline)
                    Button("Refresh", action: refresh)
                }
            }.frame(maxWidth: .infinity).padding(26).background(LauncherGlass(radius: 22))
        }
    }

    private func dock(_ app: ASRepository.App, compact: Bool) -> some View {
        let identifier = app.id ?? ""
        let action = flow.action(for: app)
        let busy = flow.busyBundle == identifier
        return VStack(spacing: 14) {
            if compact {
                gameIdentity(app, action: action, busy: busy)
                gameAction(app, action: action, busy: busy)
            } else {
                HStack(spacing: 20) {
                    gameIdentity(app, action: action, busy: busy)
                    Spacer(minLength: 4)
                    gameAction(app, action: action, busy: busy).frame(width: 180)
                }
            }
            if let download = downloads.getDownload(by: identifier), busy {
                LauncherDownloadProgress(download: download)
            }
        }.padding(18).background(LauncherGlass(radius: 23))
    }

    private func gameIdentity(_ app: ASRepository.App, action: LauncherAction, busy: Bool) -> some View {
        HStack(spacing: 13) {
            LazyImage(url: app.iconURL) { state in
                if let image = state.image { image.resizable().scaledToFill() }
                else { Image(systemName: "app.fill").resizable().padding(13) }
            }.frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 7) {
                Text(app.currentName).font(.headline).lineLimit(2)
                HStack(spacing: 5) {
                    if action == .launch && !busy { Image(systemName: "checkmark.circle.fill").font(.system(size: 9)) }
                    Text(busy ? flow.phase : status(app, action: action)).font(.caption).lineLimit(2)
                }.foregroundStyle(.white.opacity(0.82))
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func status(_ app: ASRepository.App, action: LauncherAction) -> String {
        let version = app.currentVersion.map { "v\($0)" } ?? ""
        switch action {
        case .launch: return version.isEmpty ? "Installed" : "Installed · \(version)"
        case .update: return version.isEmpty ? "Update available" : "Update available · \(version)"
        case .install: return version.isEmpty ? "Ready to install" : "Ready to install · \(version)"
        }
    }

    private func gameAction(_ app: ASRepository.App, action: LauncherAction, busy: Bool) -> some View {
        Button {
            if action == .launch { flow.launch(app.id ?? "") }
            else if let repository = catalog.repository { flow.begin(app: app, repository: repository) }
        } label: {
            HStack(spacing: 9) {
                if busy { ProgressView().tint(.black) }
                else { Image(systemName: action == .launch ? "play.fill" : "arrow.down.to.line") }
                Text(busy ? "Please wait…" : (action == .launch ? "Launch game" : action.rawValue))
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 24).padding(.vertical, 16).padding(.horizontal, 14)
            .foregroundStyle(.black)
            .background {
                RoundedRectangle(cornerRadius: 15).fill(.ultraThinMaterial)
                    .overlay(RoundedRectangle(cornerRadius: 15).fill(.white.opacity(0.84)))
                    .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(0.8), lineWidth: 1))
            }
        }
        .buttonStyle(.plain)
        .disabled(flow.busyBundle != nil || (app.id ?? "").isEmpty)
        .opacity(flow.busyBundle != nil && !busy ? 0.5 : 1)
    }
}

private struct LauncherGlass: View {
    var radius: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: radius).fill(.ultraThinMaterial)
            .overlay(RoundedRectangle(cornerRadius: radius).fill(.white.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(.white.opacity(0.28), lineWidth: 1))
    }
}

private struct LauncherDownloadProgress: View {
    @ObservedObject var download: Download
    var body: some View {
        VStack(spacing: 5) {
            ProgressView(value: download.overallProgress).tint(.white)
            Text(download.progress < 1 ? "Downloading…" : "Preparing…").font(.caption).foregroundStyle(.white.opacity(0.8))
        }
    }
}
