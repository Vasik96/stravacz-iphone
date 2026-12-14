import SwiftUI

enum ThemeMode: String, CaseIterable {
    case system, light, dark

    var label: String { L("theme_\(rawValue)") }

    var style: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }

    /// Applied to the windows, so sheets and dialogs follow too.
    @MainActor func apply() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
        }
    }
}

struct RootView: View {
    @State private var model = AppModel()
    @AppStorage("theme") private var theme = ThemeMode.system
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if model.loggedIn {
                MainTabs()
            } else if model.loading && model.username.isEmpty {
                ProgressView().controlSize(.large)
            } else {
                LoginView()
            }
        }
        .animation(.default, value: model.loggedIn)
        .environment(model)
        .task {
            theme.apply()
            await model.start()
        }
        .onChange(of: theme) { theme.apply() }
        .onChange(of: scenePhase) { _, phase in Task { await model.scenePhaseChanged(phase) } }
    }
}

private enum AppTab: Hashable { case menu, issued, info, settings }

struct MainTabs: View {
    @State private var tab = AppTab.menu

    var body: some View {
        TabView(selection: $tab) {
            Tab(L("nav_menu"), systemImage: "fork.knife", value: AppTab.menu) { MenuView() }
            Tab(L("nav_issued"), systemImage: "checklist", value: AppTab.issued) { IssuedView() }
            Tab(L("nav_info"), systemImage: "info.circle", value: AppTab.info) { InfoView() }
            Tab(L("nav_settings"), systemImage: "gearshape", value: AppTab.settings) { SettingsView() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}
