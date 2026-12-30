import SwiftUI
import AppKit
import ServiceManagement
import UniformTypeIdentifiers

// MARK: - 설정 창

enum SettingsPage: String, CaseIterable {
    case clipboard = "Clipboard", privacy = "Privacy", awake = "Keep Awake", shortcuts = "Shortcuts", general = "General"
    var title: String {
        switch self {
        case .clipboard: L("Clipboard")
        case .privacy: L("Privacy")
        case .awake: L("Keep Awake")
        case .shortcuts: L("Shortcuts")
        case .general: L("General")
        }
    }
    var symbol: String {
        switch self {
        case .clipboard: "doc.on.clipboard"
        case .privacy: "lock.shield"
        case .awake: "cup.and.saucer"
        case .shortcuts: "command"
        case .general: "gearshape"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: Model
    @State var page = SettingsPage.clipboard
    @AppStorage("openKey") private var openKey = 0
    @AppStorage("grabKey") private var grabKey = 0
    @State private var hasBattery = Battery.exists
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    /// 스위치를 껐다 켜도 고른 때를 기억한다.
    @State private var lastRule = 100
    static let size = NSSize(width: 684, height: 420)

    /// 제목 막대 없이 사이드바가 위까지 닿는 창.
    static func window(_ model: Model, page: SettingsPage = .clipboard) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = L("Pocket Settings"); w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false; w.isMovableByWindowBackground = true
        let host = NSHostingView(rootView: SettingsView(model: model, page: page))
        host.sizingOptions = []
        w.contentView = host
        return w
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Theme.text.opacity(0.08).frame(width: 1)
            VStack(alignment: .leading, spacing: 0) {
                Text(page.title).font(.system(size: 20, weight: .bold)).padding(.leading, 28).padding(.top, 26)
                    .accessibilityAddTraits(.isHeader)
                Form { content }
                    .formStyle(.grouped).scrollContentBackground(.hidden)
                    .toggleStyle(PocketSwitch()).tint(Theme.accentText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(Theme.text)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Theme.background)
        .ignoresSafeArea()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(SettingsPage.allCases, id: \.self) { p in
                SidebarButton(title: p.title, symbol: p.symbol, on: p == page) { page = p }
            }
            Spacer()
            SidebarButton(title: L("Quit Pocket"), symbol: "power", on: false) { NSApp.terminate(nil) }
        }
        .padding(.horizontal, 10).padding(.top, 52).padding(.bottom, 12)
        .frame(width: 200).frame(maxHeight: .infinity).background(Theme.text.opacity(0.035))
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .clipboard:
            Section {
                Toggle(isOn: $model.cleansLinks) {
                    label("link", "Remove tracking from links", "Takes off well-known tags such as utm_source and fbclid.")
                }
                Toggle(isOn: $model.quickAnswers) {
                    label("equal", "Quick answers", "Shows the result of math, colors and US units you copy.")
                }
                HStack {
                    label("arrow.down.doc", "Instant Paste", model.canPaste ? "Pocket pastes for you when you pick something." : "Without it, pick something and then press ⌘V.")
                    Spacer()
                    if model.canPaste { Label("On", systemImage: "checkmark").foregroundStyle(Theme.accentText) } else { PillButton(title: L("Turn On…"), filled: true, action: askForPaste) }
                }
            }
            Section {
                HStack {
                    label("nosign", "Apps to ignore", "Copies made in these apps are never kept.")
                    Spacer()
                    PillButton(title: L("Choose Apps…"), action: chooseApps)
                }
                ForEach(model.ignored, id: \.self) { id in
                    let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.resolvingSymlinksInPath()
                    HStack(spacing: 12) {
                        Group { if let url { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable() } else { Color.clear } }
                            .frame(width: 22, height: 22).frame(width: 26)
                        Text(url.map { FileManager.default.displayName(atPath: $0.path) } ?? id)
                        Spacer()
                        Button("Remove") { model.ignored.removeAll { $0 == id } }.buttonStyle(.link)
                    }
                }
            }
        case .privacy:
            Section {
                HStack {
                    label("eye.slash", "Hide password images", hidingNote)
                    Spacer()
                    PocketSegments(title: L("Hide images that may show a password"), selection: $model.imageHiding,
                                   options: [(L("Ask"), .ask), (L("On"), .on), (L("Off"), .off)])
                }
                HStack {
                    label("rectangle.fill.on.rectangle.fill", "Cover style", "Used by Copy with Secrets Covered. The bar is black, or white on dark images.")
                    Spacer()
                    PocketSegments(title: L("Cover style"), selection: $model.coverStyle, options: [(L("Solid"), .solid), (L("Black Bar"), .bar)])
                }
                Picker(selection: $model.secretLife) {
                    Text("1 minute").tag(60.0)
                    Text("5 minutes").tag(300.0)
                    Text("1 hour").tag(3600.0)
                } label: { label("timer", "Delete passwords after") }
            }
            Section { label("internaldrive", "Stays on this Mac", "Nothing you copy is saved to disk or sent anywhere.") }
        case .awake:
            Section {
                Toggle(isOn: $model.screenToo) { label("display", "Keep the screen on too", "Off lets the screen sleep while your Mac keeps working.") }
            }
            if hasBattery {
                Section {
                    Toggle(isOn: batteryOn) {
                        label("battery.50percent", "Turn off on battery", model.batteryRule == 0 ? "Only you or the timer turns Keep Awake off." : "If you turn it back on, it stays on.")
                    }
                    if model.batteryRule > 0 {
                        Picker(selection: $model.batteryRule) {
                            Text("Right when unplugged").tag(100)
                            ForEach([50, 30, 20, 10], id: \.self) { Text("Below \($0)%").tag($0) }
                        } label: { label("clock", "When") }
                    }
                }
            }
        case .shortcuts:
            Section {
                shortcut("macwindow", "Open Pocket", $openKey, "V")
                shortcut("text.viewfinder", "Grab Text", $grabKey, "G")
            }
            Section("In the list") {
                keys("Paste", "↩"); keys("Paste answer", "⌥↩"); keys("Paste without formatting", "⇧↩"); keys("See large", L("Space"))
                keys("Switch kind", "← →"); keys("Pin or unpin", "⌘P"); keys("Choose several", "⇥"); keys("Delete", "⌘⌫"); keys("Undo", "⌘Z")
            }
        case .general:
            Section {
                Toggle(isOn: Binding(get: { atLogin }, set: { on in
                    try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    atLogin = SMAppService.mainApp.status == .enabled
                })) { label("person.crop.circle", "Open at login", "Pocket is ready as soon as you sign in.") }
                HStack {
                    label("globe", "Language", "Pocket follows your Mac unless you pick one for it.")
                    Spacer()
                    PillButton(title: L("Change…")) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension")!) }
                }
            }
            Section {
                Toggle(isOn: Binding(get: { model.updates.on }, set: { model.updates.turn($0) })) {
                    label("bell", "New version alerts", "Checks GitHub once a day while this is on. Pocket never installs anything by itself.")
                }
                if let v = model.updates.newer {
                    HStack {
                        label("arrow.down.circle", "Pocket \(v) is out", "You can get it on GitHub.")
                        Spacer()
                        PillButton(title: L("Show"), filled: true) { NSWorkspace.shared.open(Updates.page) }
                    }
                }
                if model.updates.blocked {
                    HStack {
                        label("bell.slash", "Notifications are off", "New versions will only show here.")
                        Spacer()
                        PillButton(title: L("Change…")) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!) }
                    }
                }
            }
            .task { await model.updates.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await model.updates.refresh() } }
            Section {
                HStack {
                    label("sparkles", "Welcome guide", "A quick look at what Pocket can do.")
                    Spacer()
                    PillButton(title: L("Show"), action: { model.openWelcome() })
                }
            }
            Section {
                HStack(spacing: 14) {
                    PocketMark(size: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Pocket").font(.system(size: 15, weight: .bold))
                        note("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                        note("Copies stay in memory and are gone when you lock or quit.")
                    }
                }
                .padding(.vertical, 6).accessibilityElement(children: .combine)
            }
        }
    }

    private var batteryOn: Binding<Bool> {
        Binding(get: { model.batteryRule > 0 }, set: { on in
            if on { model.batteryRule = lastRule } else { lastRule = model.batteryRule; model.batteryRule = 0 }
        })
    }
    private func label(_ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.accentText).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail { note(detail) }
            }
        }
        .padding(.vertical, 2)
    }
    private func keys(_ title: LocalizedStringKey, _ key: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(key).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.dim)
                .padding(.horizontal, 8).frame(minWidth: 28, minHeight: 20).background(Theme.text.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    private var hidingNote: LocalizedStringKey {
        switch model.imageHiding {
        case .ask: "Hides them first, then asks whether to keep each one hidden."
        case .on: "Hides them without asking. Point at an image to see it."
        case .off: "Shows every image. Passwords copied as text stay hidden."
        }
    }
    private func note(_ text: LocalizedStringKey) -> some View { Text(text).font(.system(size: 11)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true) }
    private func shortcut(_ symbol: String, _ title: LocalizedStringKey, _ choice: Binding<Int>, _ letter: String) -> some View {
        Picker(selection: choice) { ForEach(HotKeys.choices.indices, id: \.self) { Text(HotKeys.choices[$0].0 + letter).tag($0) } } label: { label(symbol, title) }
            .onChange(of: choice.wrappedValue) { model.rebind() }
    }
    private func chooseApps() {
        let p = NSOpenPanel()
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowedContentTypes = [.application]; p.allowsMultipleSelection = true; p.prompt = L("Ignore")
        guard p.runModal() == .OK else { return }
        for id in p.urls.compactMap({ Bundle(url: $0)?.bundleIdentifier }) where !model.ignored.contains(id) { model.ignored.append(id) }
    }
}

/// 설정 사이드바의 한 줄.
struct SidebarButton: View {
    let title: String, symbol: String
    let on: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: 13, weight: .medium)).frame(width: 20)
                Text(title).font(.system(size: 13, weight: on ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .foregroundStyle(on ? Theme.ink : Theme.text)
            .padding(.horizontal, 8).frame(height: 32)
            .background(on ? Theme.accent : Theme.text.opacity(hover ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
