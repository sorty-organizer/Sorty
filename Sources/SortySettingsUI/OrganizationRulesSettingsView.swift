//
//  OrganizationRulesSettingsView.swift
//  Sorty
//
//  Organization Rules settings section
//

import SwiftUI

/// Shapes what organized folders look like: persona style and Finder tags.
struct OrganizationRulesSettingsView: View {
    @SortyHotReload private var hotReload
    @EnvironmentObject var viewModel: SettingsViewModel

    var body: some View {
        VStack(spacing: 16) {
            SettingsCard(title: "Organization Style", icon: "paintpalette", color: .purple) {
                PersonaPickerView()
            }
            .settingsFocusable(.rulesOrganizationStyle)

            SettingsCard(title: "Finder Tags", icon: "tag", color: .orange) {
                SettingsToggle(
                    isOn: $viewModel.config.enableFileTagging,
                    title: "Enable File Tagging",
                    description: "Allow Sorty to suggest and apply Finder tags to files",
                    focusTarget: .rulesFileTagging
                )
            }
            .settingsFocusable(.rulesContentRules)
        }
    }
}

#Preview {
    OrganizationRulesSettingsView()
        .environmentObject(SettingsViewModel())
        .frame(width: 500, height: 400)
}
