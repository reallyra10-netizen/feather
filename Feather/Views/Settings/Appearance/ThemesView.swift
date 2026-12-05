//
//  ThemesView.swift
//  Feather
//
//  Dedicated themes screen for the RYO Launcher.
//

import SwiftUI
import NimbleViews
import UIKit

// MARK: - View
struct ThemesView: View {
	@AppStorage("Feather.userInterfaceStyle")
	private var _userInterfaceStyle: Int = UIUserInterfaceStyle.unspecified.rawValue

	@AppStorage("Feather.userTintColor")
	private var _selectedColorHex: String = "#848ef9"

	private var _tintColorBinding: Binding<Color> {
		Binding(
			get: { Color(hex: _selectedColorHex) },
			set: { _selectedColorHex = $0.toHex() }
		)
	}

	// MARK: Body
	var body: some View {
		NBList(.localized("Themes")) {
			Section {
				Picker(.localized("Appearance"), selection: $_userInterfaceStyle) {
					ForEach(UIUserInterfaceStyle.allCases.sorted(by: { $0.rawValue < $1.rawValue }), id: \.rawValue) { style in
						Text(style.label).tag(style.rawValue)
					}
				}
				.pickerStyle(.segmented)
			} header: {
				Text(.localized("Mode"))
			}

			NBSection(.localized("Accent Theme")) {
				AppearanceTintColorView()
					.listRowInsets(EdgeInsets())
					.listRowBackground(EmptyView())
			}

			Section {
				ColorPicker(
					.localized("Custom Theme Color"),
					selection: _tintColorBinding,
					supportsOpacity: false
				)
			} footer: {
				Text(.localized("Pick an accent color used throughout the launcher."))
			}
		}
		.onChange(of: _userInterfaceStyle) { value in
			if let style = UIUserInterfaceStyle(rawValue: value) {
				UIApplication.topViewController()?.view.window?.overrideUserInterfaceStyle = style
			}
		}
	}
}
