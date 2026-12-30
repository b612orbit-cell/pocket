import SwiftUI
import AppKit
import ServiceManagement

// MARK: - 처음 켰을 때의 안내

/// 네 장짜리 안내. 언제든 건너뛸 수 있고, 설정의 General에서 다시 볼 수 있다.
struct WelcomeView: View {
    @ObservedObject var model: Model
    var done: () -> Void = {}
    @State var page = 0
    /// 안내를 연 뒤로 단축키를 눌러 봤는지.
    @State private var openedBefore: Int?
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @AppStorage("openKey") private var openKey = 0
    @AppStorage("grabKey") private var grabKey = 0
    @Environment(\.accessibilityReduceMotion) private var still
    static let size = NSSize(width: 500, height: 500), pages = 4

    static func window(_ model: Model, page: Int = 0) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = L("Welcome to Pocket"); w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false; w.isMovableByWindowBackground = true
        let host = NSHostingView(rootView: WelcomeView(model: model, done: { [weak w] in w?.close() }, page: page))
        host.sizingOptions = []
        w.contentView = host
        return w
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) { content }
                .padding(.horizontal, 44).padding(.top, 40)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .id(page).transition(.opacity)
            footer
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(Theme.text).background(Theme.background)
        .ignoresSafeArea()
        .spoken()
        .onAppear { if openedBefore == nil { openedBefore = model.opened } }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case 0:
            PocketMark(size: 92).padding(.bottom, 20)
            heading("Welcome to Pocket", "Copy as usual. Pocket keeps your recent copies, so you can bring any of them back.")
            HStack(spacing: 8) { ForEach(Array(HotKeys.label(openKey, "V").map(String.init).enumerated()), id: \.offset) { KeyCap(text: $1) } }
                .padding(.top, 30).padding(.bottom, 18).accessibilityHidden(true)
            let tried = model.opened > (openedBefore ?? model.opened)
            HStack(spacing: 7) {
                if tried { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accentText).accessibilityHidden(true) }
                Text(tried ? "That’s it! Your copies wait there." : "Press \(HotKeys.label(openKey, "V")) to open Pocket. Try it now.")
            }
            .font(.system(size: 14, weight: .semibold)).multilineTextAlignment(.center)
            note("You can also click the clipboard icon in the menu bar.").multilineTextAlignment(.center).padding(.top, 6)
        case 1:
            symbol("lock.shield")
            heading("What you copy stays yours", "Pocket is built to forget.")
            rows {
                row("memorychip", "Kept in memory only", "Never saved to disk or logged. Your copies are gone when you lock your Mac or quit Pocket.")
                row("wifi.slash", "Offline unless you say so", "Pocket goes online only if you turn on new version alerts, and only to check the version. No account needed.")
                row("eye.slash", "Passwords stay covered", "When Pocket spots a password, it covers it and forgets it within minutes.")
            }
        case 2:
            symbol("sparkles")
            heading("More in your pocket", "A few extra things it can do.")
            rows {
                row("text.viewfinder", "Grab Text", "Drag over words or a QR code on screen to copy them.", key: HotKeys.label(grabKey, "G"))
                row("tray.and.arrow.down", "Convert files", "Drag a file to the top of the screen, then convert or merge it.")
                row("cup.and.saucer", "Keep Awake", "Stop your Mac from going to sleep for as long as you like.")
            }
        default:
            symbol("checkmark.seal")
            heading("Make it yours", "These are all optional. You can change them later in Settings.")
            rows {
                Toggle(isOn: Binding(get: { atLogin }, set: { on in
                    try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    atLogin = SMAppService.mainApp.status == .enabled
                })) { row("person.crop.circle", "Open at login", "Pocket is ready as soon as you sign in.") }
                    .toggleStyle(PocketSwitch())
                HStack(spacing: 12) {
                    row("arrow.down.doc", "Instant Paste", model.canPaste ? "Pocket pastes for you when you pick something." : "Without it, pick something and then press ⌘V.")
                    Spacer(minLength: 0)
                    if model.canPaste { Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(Theme.accentText).accessibilityLabel(L("On")) }
                    else { PillButton(title: L("Turn On…")) { askForPaste() } }
                }
                Toggle(isOn: Binding(get: { model.updates.on }, set: { model.updates.turn($0) })) {
                    row("bell", "New version alerts", "Checks GitHub once a day while this is on. Pocket never installs anything by itself.")
                }
                .toggleStyle(PocketSwitch())
            }
        }
    }

    private var footer: some View {
        ZStack {
            HStack(spacing: 7) {
                ForEach(0..<Self.pages, id: \.self) { i in
                    Circle().fill(i == page ? Theme.accentText : Theme.text.opacity(0.18)).frame(width: 7, height: 7)
                }
            }
            .accessibilityElement().accessibilityLabel(L("Page \(page + 1) of \(Self.pages)"))
            HStack {
                if page == 0 { PillButton(title: L("Skip"), action: done).keyboardShortcut(.cancelAction) }
                else { PillButton(title: L("Back")) { turn(-1) } }
                Spacer()
                let last = page == Self.pages - 1
                PillButton(title: last ? L("Start Using Pocket") : L("Continue"), filled: true) { if last { done() } else { turn(1) } }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 24).padding(.bottom, 22).padding(.top, 10)
    }
    private func turn(_ by: Int) {
        withAnimation(still ? nil : .easeInOut(duration: 0.2)) { page = min(max(page + by, 0), Self.pages - 1) }
    }

    private func heading(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(spacing: 7) {
            Text(title).font(.system(size: 24, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text(detail).font(.system(size: 13)).foregroundStyle(Theme.dim)
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 28, weight: .medium)).foregroundStyle(Theme.accentText)
            .frame(width: 64, height: 64).background(Theme.tint, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.bottom, 16).accessibilityHidden(true)
    }
    private func rows<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 20) { content() }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 28)
    }
    private func row(_ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey, key: String? = nil) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.accentText).frame(width: 28, height: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(title).font(.system(size: 14, weight: .semibold))
                    if let key {
                        Text(key).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accentText)
                            .padding(.horizontal, 6).frame(height: 18).background(Theme.tint, in: RoundedRectangle(cornerRadius: 5))
                    }
                }
                note(detail)
            }
        }
        .accessibilityElement(children: .combine)
    }
    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
    }
}

/// 자판 모양.
private struct KeyCap: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 24, weight: .semibold, design: .rounded)).frame(width: 54, height: 54)
            .background {
                RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.surface)
                    .shadow(color: Theme.shadow, radius: 5, y: 3)
                    .overlay { RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.line, lineWidth: 1) }
            }
    }
}
