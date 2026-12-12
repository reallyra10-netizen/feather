//
//  InstallPreview.swift
//  Feather
//
//  Created by samara on 22.04.2025.
//

import SwiftUI
import NimbleViews
import IDeviceSwift
import OSLog

// MARK: - View
struct InstallPreviewView: View {
	@Environment(\.dismiss) var dismiss

	@AppStorage("Feather.useShareSheetForArchiving") private var _useShareSheet: Bool = false
	@AppStorage("Feather.installationMethod") private var _installationMethod: Int = 0
	@AppStorage("Feather.serverMethod") private var _serverMethod: Int = 0
	@State private var _isWebviewPresenting = false
	@State private var progressTask: Task<Void, Never>?
	@State private var installTask: Task<Void, Never>?
	@State private var handoffTask: Task<Void, Never>?
	
	var app: AppInfoPresentable
	@StateObject var viewModel: InstallerStatusViewModel
	@State private var installer: ServerInstaller?
	@State private var archiveHandler: ArchiveHandler?
	@State private var started = false
	var onInstalled: (() -> Void)?
	var onFailure: ((String) -> Void)?
	
	@State var isSharing: Bool
	
	init(app: AppInfoPresentable, isSharing: Bool = false, onInstalled: (() -> Void)? = nil, onFailure: ((String) -> Void)? = nil) {
		self.app = app
		self.isSharing = isSharing
		self.onInstalled = onInstalled
		self.onFailure = onFailure
		let viewModel = InstallerStatusViewModel(isIdevice: UserDefaults.standard.integer(forKey: "Feather.installationMethod") == 1)
		self._viewModel = StateObject(wrappedValue: viewModel)
	}
	
	// MARK: Body
	var body: some View {
		let cornerRadius = {
			if #available(iOS 26.0, *) {
				28.0
			} else {
				10.5
			}
		}()
		
		ZStack {
			InstallProgressView(app: app, viewModel: viewModel)
			_status()
			_button()
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
		.background(Color(UIColor.secondarySystemBackground))
		.tint(.white)
		.cornerRadius(cornerRadius)
		.padding()
		.sheet(isPresented: $_isWebviewPresenting) {
			if let installer { SafariRepresentableView(url: installer.pageEndpoint).ignoresSafeArea() }
		}
		.onReceive(viewModel.$status) { newStatus in
			if case .completed(.failure(let error)) = newStatus { onFailure?(error.localizedDescription) }
			if !isSharing, case .completed(.success) = newStatus {
				if let identifier = app.identifier, let version = app.version,
				   let directory = Storage.shared.getAppDirectory(for: app), let bundle = Bundle(url: directory),
				   LauncherPolicy.confirms(installed: LauncherDeviceApps.installed(identifier),
				       target: LauncherInstalledVersion(version: version, build: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")) {
					try? archiveHandler?.clean()
					onInstalled?()
				}
			}
			if case .broken(let error) = newStatus { onFailure?(error.localizedDescription) }
			if _installationMethod == 0 {
				if case .ready = newStatus, let installer {
					_requestInstall(using: installer)
				}
				
				if case .sendingPayload = newStatus, _serverMethod == 1 {
					_isWebviewPresenting = false
				}
				
				if case .installing = newStatus {
					if progressTask == nil {
						progressTask = startInstallProgressPolling(
							bundleID: app.identifier ?? "",
							viewModel: viewModel
						)
					}
				}
				
				switch newStatus {
				case .completed, .broken(_):
					progressTask?.cancel()
					progressTask = nil
					#if !targetEnvironment(macCatalyst)
					BackgroundAudioManager.shared.stop()
					#endif
				default:
					break
				}
			}
		}
		.onAppear(perform: _install)
		
		#if !targetEnvironment(macCatalyst)
		.onAppear {
			BackgroundAudioManager.shared.start()
		}
		#endif
		
		.onDisappear {
			handoffTask?.cancel()
			handoffTask = nil
			installTask?.cancel()
			installTask = nil
			progressTask?.cancel()
			progressTask = nil
			
			#if !targetEnvironment(macCatalyst)
			BackgroundAudioManager.shared.stop()
			#endif
		}
	}
	
	@ViewBuilder
	private func _status() -> some View {
		Label(viewModel.statusLabel, systemImage: viewModel.statusImage)
			.padding()
			.labelStyle(.titleAndIcon)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
			.animation(.smooth, value: viewModel.statusImage)
	}
	
	@ViewBuilder
	private func _button() -> some View {
		ZStack {
			if !isSharing, case .ready = viewModel.status, let installer {
				Button {
					_requestInstall(using: installer)
				} label: {
					NBButton(handoffTask == nil ? "Install" : "Preparing…", systemImage: "arrow.down.app", style: .text)
				}.padding().disabled(handoffTask != nil)
			}
			if viewModel.isCompleted {
				Button {
					UIApplication.openApp(with: app.identifier ?? "")
				} label: {
					NBButton("Open", systemImage: "", style: .text)
				}
				.padding()
				.compatTransition()
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
		.animation(.easeInOut(duration: 0.3), value: viewModel.isCompleted)
	}

	private func _requestInstall(using installer: ServerInstaller) {
		guard handoffTask == nil else { return }
		let address = _serverMethod == 1 ? installer.iTunesLinkExternal : installer.iTunesLink
		let manifestAddress = _serverMethod == 1 ? installer.externalServerLink : installer.plistEndpoint.absoluteString
		guard let url = URL(string: address), url.scheme == "itms-services", let manifestURL = URL(string: manifestAddress) else {
			viewModel.status = .broken(NSError(domain: "LauncherInstall", code: 2,
				userInfo: [NSLocalizedDescriptionKey: "The installation link could not be prepared. Your signed game is kept for retry."]))
			return
		}
		handoffTask = Task { @MainActor in
			defer { handoffTask = nil }
			do {
				let request = URLRequest(url: manifestURL, cachePolicy: .reloadIgnoringLocalCacheData,
					timeoutInterval: LauncherConfig.handoffTimeout)
				let (data, response) = try await URLSession.shared.data(for: request)
				guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
				      let manifest = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
				      let items = manifest["items"] as? [[String: Any]],
				      let assets = items.first?["assets"] as? [[String: Any]],
				      let payload = assets.first(where: { $0["kind"] as? String == "software-package" })?["url"] as? String,
				      URL(string: payload) == installer.payloadEndpoint else { throw URLError(.badServerResponse) }
				guard !Task.isCancelled else { return }
				if _serverMethod == 1 { _isWebviewPresenting = true; return }
				UIApplication.shared.open(url, options: [:]) { accepted in
					if !accepted {
						viewModel.status = .broken(NSError(domain: "LauncherInstall", code: 3,
							userInfo: [NSLocalizedDescriptionKey: "iOS could not open the installation request. Choose Semi Local in Installation settings and retry."]))
					}
				}
			} catch {
				guard !Task.isCancelled else { return }
				viewModel.status = .broken(NSError(domain: "LauncherInstall", code: 4,
					userInfo: [NSLocalizedDescriptionKey: "The installation service could not be verified. Your signed game is kept for retry. Use Semi Local in Installation settings and check your connection."]))
			}
		}
	}
	
	private func _install() {
		guard !started else { return }
		started = true
		guard isSharing || app.identifier != Bundle.main.bundleIdentifier! || _installationMethod == 1 else {
			UIAlertController.showAlertWithOk(
				title: .localized("Install"),
				message: .localized("You cannot update ‘%@‘ with itself, please use an alternative tool to update it.", arguments: Bundle.main.name)
			)
			return
		}
		do {
			if !isSharing && _installationMethod == 0 { installer = try ServerInstaller(app: app, viewModel: viewModel) }
		} catch {
			viewModel.status = .broken(error)
			return
		}
				
		installTask = Task.detached {
			do {
				let handler = await ArchiveHandler(app: app, viewModel: viewModel)
				await MainActor.run { archiveHandler = handler }
				try await handler.move()
				
				let packageUrl = try await handler.archive()
				try await MainActor.run { try LauncherInstallFlow.shared.trackArchive(handler.workDirectory, signedUUID: app.uuid) }
				guard !Task.isCancelled else { return }
				
				if await !isSharing {
					if await _installationMethod == 0 {
						await MainActor.run {
							installer?.packageUrl = packageUrl
							viewModel.status = .ready
						}
						
						if case .installing = await viewModel.status {
							let task = await startInstallProgressPolling(
								bundleID: app.identifier ?? "",
								viewModel: viewModel
							)

							await MainActor.run {
								progressTask = task
							}
						}
					} else if await _installationMethod == 1 {
						let handler = await InstallationProxy(viewModel: viewModel)
						try await handler.install(at: packageUrl, suspend: app.identifier == Bundle.main.bundleIdentifier!)
					}
				} else {
					let package = try await handler.moveToArchive(packageUrl, shouldOpen: !_useShareSheet)
					
					if await !_useShareSheet {
						await MainActor.run {
							dismiss()
						}
					} else {
						if let package {
							await MainActor.run {
								dismiss()
								UIActivityViewController.show(activityItems: [package])
							}
						}
					}
				}
			} catch {
				await progressTask?.cancel()
				
				await MainActor.run {
					viewModel.status = .broken(error)
					if onFailure != nil { return }
					UIAlertController.showAlertWithOk(
						title: .localized("Install"),
						message: String(describing: error),
						action: {
							HeartbeatManager.shared.start(true)
							dismiss()
						}
					)
				}
			}
		}
	}
	
	private func startInstallProgressPolling(
		bundleID: String,
		viewModel: InstallerStatusViewModel
	) -> Task<Void, Never> {

		let target = LauncherInstalledVersion(version: app.version ?? "", build:
			Storage.shared.getAppDirectory(for: app).flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "CFBundleVersion") as? String } ?? "")
		return Task { @MainActor in
			let deadline = Date().addingTimeInterval(LauncherConfig.installTimeout)

			while !Task.isCancelled {
				let rawProgress = LauncherDeviceApps.progress(bundleID) ?? 0.0
				viewModel.installProgress = _normalizeInstallProgress(rawProgress)
				if LauncherPolicy.confirms(installed: LauncherDeviceApps.installed(bundleID), target: target) {
					viewModel.installProgress = 1.0
					viewModel.status = .completed(.success(()))
					break
				}
				if Date() > deadline {
					viewModel.status = .broken(NSError(domain: "LauncherInstall", code: 1,
						userInfo: [NSLocalizedDescriptionKey: "Installation was not confirmed. Your files are kept for retry."]))
					break
				}
				do { try await Task.sleep(nanoseconds: LauncherConfig.pollingNanoseconds) } catch { break }
			}
		}
	}

	private func _normalizeInstallProgress(_ rawProgress: Double) -> Double {
		min(1.0, max(0.0, (rawProgress - 0.6) / 0.3))
	}
}
