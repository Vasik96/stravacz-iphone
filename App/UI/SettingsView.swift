import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @AppStorage("theme") private var theme = ThemeMode.system
    @State private var confirmSignOut = false

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L("settings_appearance")) {
                    Picker(selection: $theme) {
                        ForEach(ThemeMode.allCases, id: \.self) { Text($0.label).tag($0) }
                    } label: {
                        Label(L("settings_theme"), systemImage: "circle.lefthalf.filled")
                    }
                    .accessibilityIdentifier("theme")
                }

                Section {
                    // iOS keeps the per-app language and notification switches in Settings.
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        LabeledContent {
                            Text(appLocale.localizedString(forLanguageCode: appLanguage)?.capitalized(with: appLocale) ?? "")
                        } label: {
                            Label(L("settings_language"), systemImage: "globe")
                        }
                    }
                    Button {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    } label: {
                        Label(L("settings_notifications"), systemImage: "bell.badge")
                    }
                } header: {
                    Text(L("settings_general"))
                } footer: {
                    Text(L("settings_notifications_body"))
                }
                .tint(.primary)

                Section(L("settings_about")) {
                    LabeledContent {
                        Text(version)
                    } label: {
                        Label(L("settings_version_label"), systemImage: "info.circle")
                    }
                }

                Section {
                    Label {
                        VStack(alignment: .leading) {
                            Text(model.userName ?? L("settings_signed_in"))
                            Text([model.username, model.canteen].filter { !$0.isBlank }.joined(separator: " · "))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "person.crop.circle")
                    }
                    Button(L("sign_out"), systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        confirmSignOut = true
                    }
                    .confirmationDialog(L("sign_out_title"), isPresented: $confirmSignOut, titleVisibility: .visible) {
                        Button(L("sign_out"), role: .destructive) { Task { await model.signOut() } }
                    } message: {
                        Text(L("sign_out_body"))
                    }
                } header: {
                    Text(L("settings_account"))
                } footer: {
                    Text(L("settings_sign_out_body"))
                }
            }
            .navigationTitle(L("nav_settings"))
        }
    }
}
