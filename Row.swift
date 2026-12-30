import SwiftUI
import AppKit

// MARK: - 기록 한 줄

struct ClipRow: View {
    let clip: Clip
    let number: Int?
    let selected: Bool
    @ObservedObject var model: Model
    @State private var hover = false
    @State private var pointed = false

    private var hidden: Bool { clip.secret && !pointed }
    /// 고정한 것은 이미 아는 것이라 한 줄로 줄인다. 찾는 중에는 다 보여 준다.
    private var compact: Bool { clip.pinned != nil && model.query.isEmpty }
    private var asks: Bool { clip.guessed && !clip.checking && model.imageHiding == .ask }

    var body: some View {
        let order = model.chosenClips.firstIndex { $0.id == clip.id }
        let tools = hover && model.reading != clip.id && model.chosenClips.isEmpty
        HStack(alignment: .center, spacing: 12) {
            source
            VStack(alignment: .leading, spacing: asks ? 6 : 3) {
                if let image = clip.image { picture(image) } else { words }
                if let line = foundLine { Text(line).font(.system(size: 12)).lineLimit(1) }
                if asks { question } else if !compact {
                    HStack(spacing: 5) {
                        Text(note).lineLimit(1)
                        if clip.original != nil { tag(L("Tracking removed")) }
                        if let quick { answer(quick) }
                    }
                    .font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.dim)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if compact, let quick { answer(quick) }
            ZStack(alignment: .trailing) {
                if tools {
                    HStack(spacing: 0) {
                        if !clip.secret {
                            small(clip.pinned == nil ? "pin" : "pin.fill", L(clip.pinned == nil ? "Pin" : "Unpin"), on: clip.pinned != nil) { model.togglePin(clip) }
                        }
                        small("ellipsis", L("More")) { model.menu(for: clip) }
                    }
                } else { status(order) }
            }
            .frame(width: 56, alignment: .trailing)
        }
        .padding(.leading, 11).padding(.trailing, 9).padding(.vertical, compact ? 5 : 7).frame(minHeight: compact ? 34 : 46)
        .background(selected || order != nil ? Theme.tint : Theme.text.opacity(hover ? 0.06 : 0),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            let mods = NSEvent.modifierFlags
            if mods.contains(.command) || !model.chosenClips.isEmpty { model.choose(clip) } else { model.use(clip, plain: mods.contains(.shift)) }
        }
        .onHover { on in
            hover = on
            if on { model.hovered = clip.id } else { pointed = false; if model.hovered == clip.id { model.hovered = nil } }
        }
        .onContinuousHover { phase in
            guard clip.secret else { return }
            if case .active = phase { if NSEvent.mouseLocation != model.openedAt { pointed = true } } else { pointed = false }
        }
        .onChange(of: model.opened) { pointed = false }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(clip.secret ? L(clip.kind == .image ? "Hidden image" : "Hidden password") : clip.preview)
        .accessibilityAddTraits(order != nil ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { if model.chosenClips.isEmpty { model.use(clip) } else { model.choose(clip) } }
        .accessibilityAction(named: "More") { model.menu(for: clip) }
    }

    private var source: some View {
        Group {
            if let icon = clip.icon { Image(nsImage: icon).resizable() } else {
                Image(systemName: clip.kind == .image ? "photo" : clip.kind == .files ? "doc" : "text.alignleft").foregroundStyle(Theme.dim)
            }
        }
        .frame(width: compact ? 20 : 24, height: compact ? 20 : 24).frame(width: 24).accessibilityHidden(true)
    }

    private var words: some View {
        shownWords.font(.system(size: 13)).lineLimit(compact || clip.link != nil && model.query.isEmpty ? 1 : 2).lineSpacing(1.5)
            .opacity(hidden ? 0 : 1).accessibilityHidden(clip.secret)
            .overlay(alignment: .leading) { if hidden { SecretDots() } }
    }

    private var shownWords: Text {
        if clip.secret { return Text(clip.preview) }
        if !model.query.isEmpty {
            // 앞부분에 있으면 그대로, 아니면 찾은 자리로 옮겨서 보여 준다.
            if let r = clip.preview.localizedStandardRange(of: model.query), clip.preview.distance(from: clip.preview.startIndex, to: r.upperBound) <= 70 { return Text(marked(clip.preview)) }
            return Text(marked(Snippet.around(model.query, in: clip.text) ?? clip.preview))
        }
        guard let link = clip.link else { return Text(clip.preview) }
        return Text("\(Text(link.site).fontWeight(.medium))\(Text(link.rest).foregroundStyle(Theme.dim))")
    }
    /// 이미지 안에서 찾은 글. 가린 이미지의 글은 절대 보이지 않는다.
    private var foundLine: AttributedString? {
        guard clip.kind == .image, !clip.secret else { return nil }
        return Snippet.around(model.query, in: clip.found, lead: 14, length: 60).map(marked)
    }
    private func marked(_ text: String) -> AttributedString {
        var a = AttributedString(text)
        for r in Snippet.ranges(model.query, in: text) {
            guard let r = Range(r, in: a) else { continue }
            a[r].backgroundColor = Theme.accent.opacity(0.45); a[r].font = .system(size: clip.kind == .image ? 12 : 13, weight: .semibold)
        }
        return a
    }

    /// 가릴 때는 흐리지 않고 아예 덮는다. 크기는 같아서 커서를 올려도 줄이 움찔하지 않는다.
    private func picture(_ image: NSImage) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let k = min(1, 210 / max(image.size.width, 1), (compact ? 30 : clip.secret ? 44 : 76) / max(image.size.height, 1))
        let size = CGSize(width: max(image.size.width * k, clip.secret ? 150 : 24), height: max(image.size.height * k, clip.secret ? 44 : 16))
        return Image(nsImage: image).resizable().scaledToFit()
            .frame(width: size.width, height: size.height).opacity(hidden ? 0 : 1)
            .background { if clip.secret { Theme.text.opacity(0.07) } }
            .overlay {
                if hidden {
                    HStack(spacing: 7) {
                        if clip.checking { ProgressView().controlSize(.small) } else { Image(systemName: "eye.slash") }
                        Text(clip.checking ? "Checking…" : "Hidden image").multilineTextAlignment(.leading).minimumScaleFactor(0.85)
                    }
                    .padding(.horizontal, 10)
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.dim)
                }
            }
            .clipShape(shape).overlay(shape.strokeBorder(Theme.text.opacity(0.1), lineWidth: 1))
            .accessibilityHidden(true)
    }

    private var question: some View {
        let text = Text("May show a password").font(.system(size: 12, weight: .medium))
        let buttons = HStack(spacing: 6) {
            PillButton(title: L("Hide"), filled: true) { model.store.answer(clip.id, hide: true) }
            PillButton(title: L("Show")) { model.store.answer(clip.id, hide: false) }
        }
        // 말이 긴 언어에서는 단추를 다음 줄로 내린다.
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { text.fixedSize(); buttons }
            VStack(alignment: .leading, spacing: 5) { text; buttons }
        }
    }

    /// 앱 이름 · 언제 · 그 밖에 알아둘 것
    private var note: String {
        var parts = [clip.app, Self.ago(clip.date, model.now)].compactMap { $0 }
        if clip.kind == .image, !clip.secret { parts.append(clip.preview) }
        if clip.secret, !clip.guessed, let end = model.store.expiry(clip) { parts.append(L("Deletes in \(Self.left(end, model.now))")) }
        if clip.guessed, !clip.checking, !asks { parts.append(L("May show a password")) }
        return parts.joined(separator: " · ")
    }
    static func ago(_ date: Date, _ now: Date) -> String {
        let s = Int(now.timeIntervalSince(date))
        return s < 60 ? L("Now") : s < 3600 ? L("\(s / 60) min") : L("\(s / 3600) hr")
    }
    static func left(_ end: Date, _ now: Date) -> String {
        let s = max(0, end.timeIntervalSince(now))
        return s < 60 ? L("under 1 min") : L("\(Int((s / 60).rounded(.up))) min")
    }

    @ViewBuilder private func status(_ order: Int?) -> some View {
        if model.reading == clip.id {
            ProgressView().controlSize(.small).accessibilityLabel("Reading text")
        } else if let order {
            Text("\(order + 1)").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink)
                .frame(width: 20, height: 20).background(Theme.accent, in: Circle())
        } else if !model.chosenClips.isEmpty {
            Circle().strokeBorder(Theme.dim.opacity(0.6), lineWidth: 1.5).frame(width: 20, height: 20)
        } else if selected {
            Image(systemName: "return").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accentText).padding(.trailing, 6)
                .accessibilityHidden(true)
        } else if let number {
            Text("⌘\(number)").font(.system(size: 11, weight: .medium)).monospacedDigit()
                .foregroundStyle(Theme.dim).fixedSize().padding(.trailing, 4)
        }
    }

    private func tag(_ text: String) -> some View {
        Text(text).font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.accentText)
            .padding(.horizontal, 6).frame(height: 16).background(Theme.tint, in: Capsule()).fixedSize()
    }
    private var quick: QuickAnswer? { model.quick(clip) }
    /// 누르면 답만 붙여넣는다. 여러 개를 고르는 중에는 줄을 누른 것과 같다.
    private func answer(_ a: QuickAnswer) -> some View {
        Button { if model.chosenClips.isEmpty { model.useAnswer(clip) } else { model.choose(clip) } } label: {
            HStack(spacing: 5) {
                if let c = a.color {
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a))
                        .overlay(RoundedRectangle(cornerRadius: 3.5, style: .continuous).strokeBorder(Theme.text.opacity(0.25), lineWidth: 1)).frame(width: 12, height: 12)
                }
                Text(a.shown).font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1)
            }
            .foregroundStyle(Theme.accentText).padding(.horizontal, 7).frame(height: 18).background(Theme.tint, in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).layoutPriority(1).help("Paste the answer  ⌥↩").accessibilityLabel("Paste answer, \(a.paste)")
    }
    private func small(_ symbol: String, _ help: String, on: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(on ? Theme.accentText : Theme.dim).help(help).accessibilityLabel(help)
    }
}

/// 비밀번호 대신 보이는 점. 길이를 알 수 없도록 개수는 늘 같다.
struct SecretDots: View {
    var size: CGFloat = 7
    var body: some View {
        HStack(spacing: size * 0.7) { ForEach(0..<12, id: \.self) { _ in Circle().frame(width: size, height: size) } }
            .foregroundStyle(Theme.dim).fixedSize()
            .accessibilityElement().accessibilityLabel("Hidden password")
    }
}

// MARK: - 메뉴

/// 화면이 다시 그려져도 닫히지 않도록 AppKit 메뉴를 쓴다.
final class ActionMenu: NSMenu {
    private final class Item: NSMenuItem {
        var run: () -> Void = {}
        @objc func fire() { run() }
    }
    init() { super.init(title: ""); autoenablesItems = false }
    required init(coder: NSCoder) { fatalError() }
    func add(_ title: String, _ symbol: String? = nil, key: String = "", _ mods: NSEvent.ModifierFlags = [], _ run: @escaping () -> Void) {
        let i = Item(title: title, action: #selector(Item.fire), keyEquivalent: key)
        i.keyEquivalentModifierMask = mods
        i.target = i; i.run = run
        if let symbol { i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        addItem(i)
    }
    func line() { if let last = items.last, !last.isSeparatorItem { addItem(.separator()) } }
}

extension Model {
    func menu(for old: Clip) {
        guard let clip = store.clips.first(where: { $0.id == old.id }) else { return }
        // 메뉴에 적힌 키가 닫은 뒤에도 이 줄에 듣도록 골라 둔다.
        if let i = shown.firstIndex(where: { $0.id == clip.id }), i != cursor { cursor = i }
        actions(for: clip).popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
    func actions(for clip: Clip) -> ActionMenu {
        let m = ActionMenu()
        m.add(L(canPaste ? "Paste" : "Copy"), "return", key: "\r") { self.use(clip) }
        if quick(clip) != nil { m.add(L("Paste Answer"), "equal", key: "\r", .option) { self.useAnswer(clip) } }
        if clip.hasStyle { m.add(L("Paste Without Formatting"), "textformat", key: "\r", .shift) { self.use(clip, plain: true) } }
        if clip.original != nil { m.add(L("Paste Original Link"), "link") { self.use(clip, original: true) } }
        if clip.worthPreview { m.add(L("See Large"), "eye", key: " ") { self.look(clip) } }
        m.line()
        if clip.kind == .image { m.add(L("Copy Text in Image"), "text.viewfinder") { self.readText(clip) } }
        if clip.kind == .image, !clip.secret { m.add(L("Copy Subject"), "person.and.background.dotted") { self.copySubject(clip) } }
        if clip.kind == .image, !clip.checking, clip.secret || clip.looks == true { m.add(L("Copy with Secrets Covered"), "rectangle.fill.on.rectangle.fill") { self.copyCovered(clip) } }
        if clip.kind == .files { m.add(L("Hold Files"), "tray.and.arrow.down") { self.hold(clip.files) } }
        if store.clips.count > 1 { m.add(L("Choose Several"), "checkmark.circle", key: "\t") { self.choose(clip) } }
        m.line()
        if !clip.secret { m.add(L(clip.pinned == nil ? "Pin" : "Unpin"), clip.pinned == nil ? "pin" : "pin.slash", key: "p", .command) { self.togglePin(clip) } }
        if clip.secret, !clip.marked { m.add(L("Don’t Hide This"), "eye") { self.store.answer(clip.id, hide: false) } }
        if !clip.secret, clip.kind != .files { m.add(L("Hide This"), "eye.slash") { self.store.answer(clip.id, hide: true) } }
        m.line()
        m.add(L("Delete"), "trash", key: "\u{8}", .command) { self.store.remove(clip) }
        return m
    }
}
