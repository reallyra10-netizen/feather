//
//  SourcesPin.swift
//  Feather
//
//  Launcher presentation rules for sources (pinning + display name).
//

import Foundation
import AltSourceKit

enum SourcesPin {
	/// The stored name of the source that is always pinned to the top of the launcher.
	static let pinnedSourceName = "RYO Launcher"
	/// The label shown for the pinned source (more games are added under it over time).
	static let pinnedDisplayName = "ALL GAMES"
}

extension AltSource {
	/// Name shown in the launcher UI. The pinned source is presented as "ALL GAMES".
	var launcherDisplayName: String {
		let stored = name ?? .localized("Unknown")
		return stored == SourcesPin.pinnedSourceName ? SourcesPin.pinnedDisplayName : stored
	}

	/// Whether this source is pinned to the top of the launcher.
	var isPinnedSource: Bool {
		name == SourcesPin.pinnedSourceName
	}
}
