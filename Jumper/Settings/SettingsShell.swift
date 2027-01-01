import ServiceManagement
import SwiftUI

/// Settings: pages listed on the left, the chosen page on the right.
struct SettingsShell: View {
    static let size = CGSize(width: 720, height: 580)

    @ObservedObject var controller: LauncherController
    let coordinator: AppCoordinator
    @ObservedObject var navigation: SettingsNavigation

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            pageArea
        }
        .frame(width: Self.size.width, height: Self.size.height)
        // A new language redraws every page; the page itself is kept in `navigation`.
        .id(controller.config.language)
    }

    /// The chosen page, scrolled from the top each time the page changes.
    private var pageArea: some View {
        ScrollView(.vertical) {
            page
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(28)
        }
        .id(navigation.section)
    }

    private var sidebar: some View {
        VStack(spacing: 2) {
            ForEach(SettingsSection.allCases) { s in
                SidebarButton(section: s, selected: navigation.section == s) { navigation.section = s }
            }
            Spacer()
        }
        .padding(EdgeInsets(top: 16, leading: 8, bottom: 16, trailing: 8))
        .frame(width: 160)
        .background(Color.primary.opacity(0.04))
    }

    @ViewBuilder private var page: some View {
        switch navigation.section {
        case .general: GeneralPage(controller: controller, coordinator: coordinator)
        case .actions: ActionsPage(controller: controller, navigation: navigation)
        case .routines: RoutinesPage(controller: controller, navigation: navigation)
        case .ai: AIPage(controller: controller)
        case .about: AboutPage()
        }
    }
}

// MARK: - General

struct GeneralPage: View {
    @ObservedObject var controller: LauncherController
    let coordinator: AppCoordinator

    @State private var shortcut = ""
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginProblem: String?
    @State private var searchAddress = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            PageTitle(text: L("General"), symbol: "gearshape")
            Panel {
                VStack(spacing: 16) {
                    LabeledLine(title: L("Language")) {
                        Picker(L("Language"), selection: Binding(
                            get: { controller.config.language },
                            set: { lang in controller.updateConfig { $0.language = lang } }
                        )) {
                            ForEach(AppLanguage.allCases, id: \.self) { Text(verbatim: $0.displayName).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                    SeparatorLine(indent: 0)
                    LabeledLine(title: L("Hotkey")) {
                        ShortcutMenuButton(current: shortcut) { title in
                            coordinator.changeShortcut(to: title)
                            shortcut = coordinator.currentShortcutTitle
                        }
                    }
                    if shortcut == "⌘ Space" && SpotlightShortcut.isOn {
                        FixableWarning(text: L("Spotlight still uses ⌘ Space. In Keyboard → Keyboard Shortcuts → Spotlight, turn off “Show Spotlight search”.")) {
                            SpotlightShortcut.openKeyboardSettings()
                        }
                    }
                    SeparatorLine(indent: 0)
                    LabeledLine(title: L("Launch at login")) {
                        Toggle(L("Launch at login"), isOn: $opensAtLogin)
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .onChange(of: opensAtLogin) { _, on in setLoginItem(on) }
                    }
                    if let loginProblem {
                        Footnote(text: loginProblem, color: Tint.settingsError)
                    }
                    SeparatorLine(indent: 0)
                    VStack(spacing: 4) {
                        LabeledLine(title: L("Show icon in menu bar")) {
                            Toggle(L("Show icon in menu bar"), isOn: Binding(
                                get: { controller.config.showMenuBarIcon },
                                set: { on in controller.updateConfig { $0.showMenuBarIcon = on } }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                        }
                        Footnote(text: L("Without it, press F3 in the launcher or open Jumper again from Finder to get here."))
                    }
                    SeparatorLine(indent: 0)
                    LabeledLine(title: L("Show all apps before typing")) {
                        Toggle(L("Show all apps before typing"), isOn: Binding(
                            get: { controller.config.showAppGrid },
                            set: { on in controller.updateConfig { $0.showAppGrid = on } }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                    }
                    SeparatorLine(indent: 0)
                    LabeledLine(title: L("Open launcher at")) {
                        Picker(L("Open launcher at"), selection: Binding(
                            get: { controller.config.panelPlacement },
                            set: { placement in controller.updateConfig { $0.panelPlacement = placement } }
                        )) {
                            Text(L("Top center")).tag(PanelPlacement.topCenter)
                            Text(L("Last position")).tag(PanelPlacement.lastPosition)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                }
            }
            Panel {
                VStack(spacing: 4) {
                    LabeledLine(title: L("Full Disk Access")) {
                        if controller.hasFullDiskAccess {
                            Label(L("Allowed"), systemImage: "checkmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        } else {
                            Button(L("Set up…")) { controller.openFullDiskAccessGuide(nil) }
                        }
                    }
                    Footnote(text: L("Only for actions and routines that read other apps’ data, such as KakaoTalk chats or Mail."))
                }
            }
            Panel {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Web search address")).font(.system(size: 14))
                    TextField(JumperConfig.defaultSearchURL, text: $searchAddress)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .onSubmit(saveSearchAddress)
                    Footnote(text: L("{query} is replaced with the search text. Pages open in the default browser."))
                }
            }
        }
        .onAppear {
            controller.refreshFullDiskAccess()
            shortcut = coordinator.currentShortcutTitle
            searchAddress = controller.config.searchURL
        }
        .onDisappear(perform: saveSearchAddress)
    }

    private func setLoginItem(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginProblem = nil
        } catch {
            loginProblem = error.localizedDescription
        }
    }

    private func saveSearchAddress() {
        let address = searchAddress.trimmingCharacters(in: .whitespaces)
        controller.updateConfig { $0.searchURL = address.isEmpty ? JumperConfig.defaultSearchURL : address }
    }
}

// MARK: - About

struct AboutPage: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "Jumper").font(.system(size: 22, weight: .semibold))
                    Text(L("Version %@", version)).foregroundStyle(.secondary)
                }
            }
            Panel {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("A launcher for apps, web search, script actions, and routines."))
                    Group {
                        Text(L("License: GNU General Public License v3.0 or later. This program comes with ABSOLUTELY NO WARRANTY."))
                        Text(L("Uses HotKey by Sam Soffes (MIT License)."))
                    }
                    .foregroundStyle(.secondary)
                }
                .font(.system(size: 12))
                .selectableParagraph()
            }
            HStack(spacing: 10) {
                LinkPill(title: L("Source code"), symbol: "chevron.left.forwardslash.chevron.right", url: "https://github.com/jaewonE/jumper")
                LinkPill(title: L("License"), symbol: "doc.text", url: "https://www.gnu.org/licenses/gpl-3.0.html")
                Button {
                    if let url = Bundle.main.url(forResource: "ThirdPartyNotices", withExtension: "txt") { CodeOpener.open(url) }
                } label: {
                    Label(L("Third-party notices"), systemImage: "text.book.closed")
                }
                .buttonStyle(PillStyle())
            }
        }
    }
}
