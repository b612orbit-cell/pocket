import SwiftUI
import AppKit
import Combine
import Carbon.HIToolbox
import IOKit.pwr_mgt
import IOKit.ps
import QuickLookThumbnailing
import ServiceManagement

// MARK: - 상태

@MainActor
final class Model: ObservableObject {
    let store: ClipStore
    @Published var query = "" { didSet { if query != oldValue { cursor = home } } }
    /// 고른 종류. 그 종류가 다 사라졌을 수 있으니 읽을 때는 group을 쓴다.
    @Published var filter = ClipFilter.all { didSet { if filter != oldValue { cursor = home } } }
    @Published var cursor = 0 {
        didSet {   // 크게 보는 중이면 고른 줄을 따라간다
            guard let id = previewing else { return }
            let list = shown
            if !list.indices.contains(cursor) { look(nil) } else if list[cursor].id != id { look(list[cursor]) }
        }
    }
    /// 한 번에 붙여넣으려고 고른 것들. 고른 순서대로.
    @Published var chosen: [UUID] = []
    /// 글자를 읽고 있는 이미지.
    @Published var reading: UUID?
    private(set) var previewing: UUID?
    @Published var shelf: [URL] = []
    @Published var picked: Set<URL> = []
    @Published var busy = false
    @Published var problem: String?
    @Published private(set) var awake = false
    /// Keep Awake가 저절로 꺼질 때. 없으면 끌 때까지.
    @Published private(set) var awakeUntil: Date?
    /// 시간을 고르는 줄이 열려 있는지.
    @Published var choosingAwake = false
    /// 직접 정한 시간(분).
    @Published var awakeMinutes = Awake.steps.min { abs($0 - (UserDefaults.standard.object(forKey: "awakeMinutes") as? Int ?? 30)) < abs($1 - (UserDefaults.standard.object(forKey: "awakeMinutes") as? Int ?? 30)) }! {
        didSet { UserDefaults.standard.set(awakeMinutes, forKey: "awakeMinutes") }
    }
    /// Keep Awake가 화면까지 켜 둘지.
    @Published var screenToo = UserDefaults.standard.object(forKey: "awakeScreen") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(screenToo, forKey: "awakeScreen")
            if awake { hold(until: awakeUntil) }
        }
    }
    /// 배터리로 쓸 때 Keep Awake를 끌 때. 0은 안 끔, 100은 충전기를 뽑으면, 그 밖에는 그 % 밑으로 떨어지면.
    @Published var batteryRule = UserDefaults.standard.integer(forKey: "awakeBattery") {
        didSet { UserDefaults.standard.set(batteryRule, forKey: "awakeBattery"); batteryLow = Battery.meets(batteryRule, battery()) }
    }
    /// 배터리로 쓰는 중이면 남은 %, 충전기가 꽂혀 있으면 nil.
    var battery: () -> Int? = Battery.level
    private var batteryLow = false, batteryRead = Date.distantPast
    @Published var imageHiding = ImageHiding(rawValue: UserDefaults.standard.string(forKey: "imageHiding") ?? "") ?? .ask {
        didSet { UserDefaults.standard.set(imageHiding.rawValue, forKey: "imageHiding"); store.hiding = imageHiding }
    }
    @Published var coverStyle = ImageTricks.Style(rawValue: UserDefaults.standard.string(forKey: "coverStyle") ?? "") ?? .solid {
        didSet { UserDefaults.standard.set(coverStyle.rawValue, forKey: "coverStyle") }
    }
    /// 고른 언어. 빈 글자면 Mac을 따른다.
    @Published var language = Words.now.choice ?? "" {
        didSet {
            guard language != oldValue else { return }
            Words.pick(language.isEmpty ? nil : language)
            problem = nil   // 전 언어로 적힌 안내는 지운다
        }
    }
    @Published var secretLife = UserDefaults.standard.object(forKey: "secretLife") as? Double ?? 300 {
        didSet { UserDefaults.standard.set(secretLife, forKey: "secretLife"); store.secretLife = secretLife }
    }
    @Published var quickAnswers = UserDefaults.standard.object(forKey: "quickAnswers") as? Bool ?? true {
        didSet { UserDefaults.standard.set(quickAnswers, forKey: "quickAnswers") }
    }
    @Published var cleansLinks = UserDefaults.standard.object(forKey: "cleansLinks") as? Bool ?? true {
        didSet { UserDefaults.standard.set(cleansLinks, forKey: "cleansLinks"); store.cleansLinks = cleansLinks }
    }
    @Published var ignored = UserDefaults.standard.stringArray(forKey: "ignoredApps") ?? [] {
        didSet { UserDefaults.standard.set(ignored, forKey: "ignoredApps"); store.ignored = Set(ignored) }
    }
    /// 줄마다 적는 "몇 분 전"의 기준. 창이 열려 있을 때만 가끔 바뀐다.
    @Published var now = Date()
    let updates: Updates
    private var updating: AnyCancellable?
    /// 커서가 올라가 있는 줄. 오른쪽 클릭 메뉴에 쓴다.
    var hovered: UUID?
    private var watching: AnyCancellable?
    private var checkingImage = false
    @Published var canPaste = AXIsProcessTrusted()
    @Published var readBlocked = false
    @Published var opened = 0
    /// 창이 열릴 때 커서가 있던 자리. 창이 커서 밑에 열렸다고 비밀번호가 드러나면 안 된다.
    var openedAt = NSPoint.zero
    @Published var dropping = false
    var draggingOut = false
    private var assertion: IOPMAssertionID = 0

    var close: () -> Void = {}
    var toast: (String, String) -> Void = { _, _ in }
    var grab: () -> Void = {}
    var rebind: () -> Void = {}
    var openSettings: () -> Void = {}
    var openWelcome: () -> Void = {}
    var show: (Clip?) -> Void = { _ in }
    var trusted: () -> Bool = { AXIsProcessTrusted() }
    var pressPaste: () -> Void = {
        let src = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
            e?.flags = .maskCommand
            e?.post(tap: .cghidEventTap)
        }
    }

    init(store: ClipStore = ClipStore(), updates: Updates? = nil) {
        self.store = store
        self.updates = updates ?? Updates()
        updating = self.updates.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        store.hiding = imageHiding; store.secretLife = secretLife; store.cleansLinks = cleansLinks; store.ignored = Set(ignored)
        // 값이 다 바뀐 뒤에 본다.
        watching = store.$clips.receive(on: DispatchQueue.main).sink { [weak self] _ in MainActor.assumeIsolated {
            guard let self else { return }
            if self.filter != self.group { self.filter = .all }
            self.checkImages()
        } }
    }

    /// 새 이미지의 글자를 하나씩 읽어 검색에 쓰고, 비밀번호가 보이는지 살핀다. 읽은 글자는 메모리에만 둔다.
    private func checkImages() {
        guard !checkingImage, let clip = store.clips.first(where: \.checking) else { return }
        checkingImage = true
        Task {
            let (text, looks) = await Task.detached(priority: .utility) { () -> (String, Bool) in
                guard let data = clip.imageData, let read = try? TextReader.read(data) else { return ("", false) }
                return (read.text, ImageSecret.likely(read.lines))
            }.value
            checkingImage = false
            // 읽는 사이에 지웠으면 store가 아무것도 하지 않는다.
            store.learned(clip.id, text: text, looks: looks)
            checkImages()
        }
    }

    /// 지금 있는 종류들. 한 가지뿐이면 거를 것이 없다.
    var groups: [ClipFilter] {
        let have = Set(store.clips.map(\.group))
        return have.count < 2 ? [.all] : ClipFilter.allCases.filter { $0 == .all || have.contains($0) }
    }
    var group: ClipFilter { filter == .all || !groups.contains(filter) ? .all : filter }
    var shown: [Clip] {
        let g = group
        return store.clips.filter { (g == .all || $0.group == g) && $0.matches(query) }
    }
    private func stepGroup(_ by: Int) {
        let all = groups, i = (all.firstIndex(of: group) ?? 0) + by
        if all.indices.contains(i) { filter = all[i] }
    }
    /// 처음 골라 두는 줄: 고정한 것 다음의 가장 최근 것.
    var home: Int { query.isEmpty ? shown.firstIndex { $0.pinned == nil } ?? 0 : 0 }
    var pickedFiles: [URL] { shelf.filter(picked.contains) }

    func togglePin(_ clip: Clip) {
        if !store.pin(clip.id), !clip.secret { toast(L("You can pin up to \(ClipStore.pinLimit)"), "pin") }
    }

    func use(_ clip: Clip, plain: Bool = false, original: Bool = false) {
        store.put(clip, plain: plain, original: original)
        paste()
    }
    func quick(_ clip: Clip) -> QuickAnswer? { quickAnswers && !clip.secret ? clip.quick : nil }
    /// 답만 붙여넣는다. 목록에는 새로 담지 않는다.
    func useAnswer(_ clip: Clip) {
        guard let answer = quick(clip) else { return }
        store.putText(answer.paste); store.skipCurrent()
        paste()
    }
    private func paste() {
        close()
        canPaste = trusted()
        guard canPaste else { toast(L("Copied. Press ⌘V to paste"), "doc.on.clipboard"); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { self.pressPaste() }
    }

    // MARK: 여러 개 붙여넣기

    var chosenClips: [Clip] { chosen.compactMap { id in store.clips.first { $0.id == id } } }
    func choose(_ clip: Clip) {
        if let i = chosen.firstIndex(of: clip.id) { chosen.remove(at: i) } else { chosen.append(clip.id) }
    }
    func pasteChosen() {
        let clips = chosenClips
        if clips.count == 1 { use(clips[0]); return }
        let batches = ClipStore.batches(clips)
        guard let first = batches.first else { return }
        canPaste = trusted()
        // 한 번의 ⌘V로 안 되는 조합은 대신 눌러 줄 수 있어야 한다.
        guard canPaste || batches.count == 1 else { toast(L("To paste these together, turn on Instant Paste in Settings"), "doc.on.clipboard"); return }
        let secret = clips.contains(where: \.secret), ids = Set(clips.map(\.id)), generation = store.generation
        store.write(first, secret: secret, ids: ids); store.skipCurrent()
        close()
        guard canPaste else { toast(L("Copied \(clips.count) together. Press ⌘V to paste"), "doc.on.clipboard"); return }
        let target = NSWorkspace.shared.frontmostApplication?.processIdentifier
        Task {
            for (i, batch) in batches.enumerated() {
                if i > 0 {
                    try? await Task.sleep(for: .seconds(0.5))   // 앞의 것을 다 읽어 갈 틈
                    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target else {
                        toast(L("Stopped. You switched to another app"), "exclamationmark.triangle"); return
                    }
                    guard store.generation == generation else { return }   // 그사이 전부 지웠다
                    store.write(batch, secret: secret, ids: ids); store.skipCurrent()
                }
                try? await Task.sleep(for: .seconds(0.09))
                guard store.generation == generation else { return }
                pressPaste()
            }
        }
    }

    // MARK: 크게 보기

    func look(_ clip: Clip?) {
        previewing = clip?.id
        show(clip)
        if let clip, let i = shown.firstIndex(where: { $0.id == clip.id }), i != cursor { cursor = i }
    }

    // MARK: 복사한 이미지에서 글자 뽑기

    func readText(_ clip: Clip) {
        guard reading == nil, let data = clip.imageData else { return }
        reading = clip.id
        Task {
            let (code, read) = await Task.detached { Self.take(data) }.value
            let text = code?.text ?? read?.text ?? ""
            reading = nil
            // 읽는 사이에 기록을 지웠으면(화면 잠금 등) 아무것도 남기지 않는다.
            guard store.clips.contains(where: { $0.id == clip.id }) else { return }
            guard !text.isEmpty else { toast(L("No text found in that image"), "text.viewfinder"); return }
            store.putText(text, secret: code?.secret ?? false)
            store.poll(name: clip.app) { clip.icon }
            filter = .all; query = ""
            if let code { toast(code.note, "qrcode") } else if read?.needsCheck == true { toast(Self.check(text), "exclamationmark.triangle") } else { toast(Self.copied(text), "text.viewfinder") }
        }
    }
    /// 비밀번호 같은 부분만 덮은 사본을 복사한다.
    func copyCovered(_ clip: Clip) {
        remake(clip) { [style = coverStyle] in ImageTricks.cover($0, style: style) } then: { result in
            switch result {
            case .done(let png, let text):
                self.store.putImage(png, from: clip, text: text, looks: false)
                self.toast(L("Copied with secrets covered. Look it over first"), "rectangle.fill.on.rectangle.fill")
            case .nothing: self.toast(L("Found nothing to cover"), "eye")
            case .failed: self.toast(L("Couldn’t cover it safely, so nothing was copied"), "exclamationmark.triangle")
            }
        }
    }
    /// 배경을 뺀 피사체를 복사한다.
    func copySubject(_ clip: Clip) {
        remake(clip) { data in Result { try ImageTricks.subject(data) } } then: { result in
            switch result {
            case .success(let png?): self.store.putImage(png, from: clip); self.toast(L("Copied the subject"), "person.and.background.dotted"); self.checkImages()
            case .success: self.toast(L("No clear subject in that image"), "person.and.background.dotted")
            case .failure: self.toast(L("Couldn’t cut out the subject"), "exclamationmark.triangle")
            }
        }
    }
    private func remake<T>(_ clip: Clip, _ work: @escaping (Data) -> T, then: @escaping (T) -> Void) {
        guard reading == nil, let data = clip.imageData else { return }
        reading = clip.id
        Task {
            let result = await Task.detached { work(data) }.value
            reading = nil
            guard store.clips.contains(where: { $0.id == clip.id }) else { return }
            filter = .all; query = ""
            then(result)
        }
    }
    /// 잡은 그림에서 QR이나 글자 가운데 하나를 꺼낸다.
    nonisolated static func take(_ data: Data, screen: () -> ScreenText? = { nil }) -> (QR.Found?, TextReader.Result?) {
        let code = QR.read(data)
        if let code, code.share >= 0.1 { return (code.found, nil) }
        let read = try? TextReader.read(data, screen: screen())
        if let code, read?.text.isEmpty != false { return (code.found, nil) }
        return (nil, read)
    }
    /// 코드나 주소인데 진짜 글자와 대조하지 못했을 때
    static func check(_ text: String) -> String {
        if Secret.looksLike(text) { return L("Copied, but double-check it in Pocket") }
        return L("Copied, but double-check “\(short(text, 24))”")
    }
    static func copied(_ text: String) -> String {
        if Secret.looksLike(text) { return L("Copied. Hidden in case it’s a password") }
        return L("Copied “\(short(text, 40))”")
    }

    func hold(_ urls: [URL]) {
        let new = urls.map(\.standardizedFileURL).filter { !shelf.contains($0) }
        guard !urls.isEmpty else { return }
        shelf.append(contentsOf: new)
        picked = Set(urls.map(\.standardizedFileURL))
        problem = nil
    }
    func letGo(_ urls: [URL]) {
        shelf.removeAll(where: urls.contains)
        picked.subtract(urls)
        problem = nil
    }
    func dropMissing() { letGo(shelf.filter { !FileManager.default.fileExists(atPath: $0.path) }) }

    func convert(_ c: Conversion) {
        let files = pickedFiles
        busy = true; problem = nil
        Task {
            do {
                let made = try await Task.detached { try await Converter.run(c, on: files) }.value
                hold(made)
                if c == .smaller {
                    let from = files.filter { f in made.contains { $0.lastPathComponent.hasPrefix(f.deletingPathExtension().lastPathComponent + " small") } }
                    toast("\(Converter.size(from)) → \(Converter.size(made))", "checkmark")
                } else { toast(made.count == 1 ? L("Saved \(made[0].lastPathComponent)") : L("Saved \(made.count) files"), "checkmark") }
            } catch { problem = error.localizedDescription }
            busy = false
        }
    }

    /// minutes가 없으면 끌 때까지 깨워 둔다.
    func keepAwake(_ minutes: Int?, from: Date = Date()) {
        now = from
        hold(until: minutes.map { from.addingTimeInterval(Double($0) * 60) })
        choosingAwake = false
        batteryLow = Battery.meets(batteryRule, battery())   // 이미 배터리일 때 켰으면 그 뜻을 따른다
        if !awake { toast(L("Couldn't keep the Mac awake"), "exclamationmark.triangle") }
    }
    func addAwake(_ minutes: Int) { if let u = awakeUntil { awakeUntil = u.addingTimeInterval(Double(minutes) * 60) } }
    func stopAwake() {
        if awake { IOPMAssertionRelease(assertion) }
        awake = false; awakeUntil = nil; choosingAwake = false
    }
    /// 시간이 다 됐으면 끈다.
    func checkAwake(_ at: Date = Date()) {
        guard let u = awakeUntil, at >= u else { return }
        stopAwake()
        toast(L("Keep Awake ended"), "cup.and.saucer")
    }
    /// 고른 조건에 새로 들어선 순간에만 끈다. 그 뒤에 다시 켜면 또 끄지 않는다.
    func checkBattery(_ at: Date = Date()) {
        guard awake, batteryRule > 0, abs(at.timeIntervalSince(batteryRead)) >= 2 else { return }
        batteryRead = at
        let low = Battery.meets(batteryRule, battery())
        defer { batteryLow = low }
        guard low, !batteryLow else { return }
        stopAwake()
        toast(batteryRule == 100 ? L("Unplugged. Keep Awake is off") : L("Battery below \(batteryRule)%. Keep Awake is off"), "battery.25percent")
    }
    private func hold(until: Date?) {
        if awake { IOPMAssertionRelease(assertion) }
        awakeUntil = until
        awake = IOPMAssertionCreateWithName((screenToo ? kIOPMAssertPreventUserIdleDisplaySleep : kIOPMAssertPreventUserIdleSystemSleep) as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                            "Pocket: Keep Awake" as CFString, &assertion) == kIOReturnSuccess
        if !awake { awakeUntil = nil }
    }

    private static let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
    private static func handles(_ code: Int, _ mods: NSEvent.ModifierFlags) -> Bool {
        [kVK_Escape, kVK_DownArrow, kVK_UpArrow, kVK_Return, kVK_ANSI_KeypadEnter].contains(code)
            || mods.isEmpty && code == kVK_Tab
            || mods == .command && (code == kVK_Delete || code == kVK_ANSI_Y || code == kVK_ANSI_P || code == kVK_ANSI_Comma || digits.contains(code))
    }

    /// 창이 열려 있을 때의 키. 처리했으면 true.
    func key(_ e: NSEvent, in editor: NSTextView? = nil) -> Bool {
        let mods = e.modifierFlags.intersection([.command, .shift, .option, .control])
        // 방금 지운 것이 있으면 ⌘Z로 되돌린다. 없으면 검색창의 되돌리기로 넘긴다.
        if Int(e.keyCode) == kVK_ANSI_Z, mods == .command, store.removed != nil { store.undo(); return true }
        // 스페이스는 검색어가 없을 때만 크게 보기. 글자를 치는 중이면 그냥 띄어쓰기다.
        if Int(e.keyCode) == kVK_Space, mods.isEmpty, editor?.hasMarkedText() != true,
           previewing != nil || query.isEmpty && editor?.string.isEmpty != false && !shown.isEmpty {
            if !e.isARepeat { togglePreview() }
            return true
        }
        // ←→도 검색어가 없을 때만 종류를 바꾼다. 있으면 글자 사이를 옮겨 다닌다.
        if [kVK_LeftArrow, kVK_RightArrow].contains(Int(e.keyCode)), mods.isEmpty, editor?.hasMarkedText() != true,
           query.isEmpty, editor?.string.isEmpty != false, groups.count > 1 {
            stepGroup(Int(e.keyCode) == kVK_RightArrow ? 1 : -1)
            return true
        }
        guard Self.handles(Int(e.keyCode), mods) else { return false }
        // 한글을 조합하던 중이면 마지막 글자까지 확정하고 나서 처리한다.
        if let editor, editor.hasMarkedText() {
            editor.unmarkText()
            editor.inputContext?.discardMarkedText()
            if query != editor.string { query = editor.string }
        }
        let list = shown
        switch Int(e.keyCode) {
        case kVK_Escape:
            if previewing != nil { look(nil) } else if choosingAwake { choosingAwake = false } else if !chosenClips.isEmpty { chosen = [] } else if !query.isEmpty { query = "" } else if group != .all { filter = .all } else { close() }
        case kVK_Tab:
            if list.indices.contains(cursor) { choose(list[cursor]); cursor = min(cursor + 1, list.count - 1) }
        case kVK_ANSI_Y: togglePreview()
        case kVK_ANSI_P:
            guard list.indices.contains(cursor) else { break }
            let clip = list[cursor]
            if clip.secret { toast(L("Hidden items can’t be pinned"), "eye.slash"); break }
            togglePin(clip)
            if let i = shown.firstIndex(where: { $0.id == clip.id }) { cursor = i }   // 자리를 옮겨도 계속 골라 둔다
        case kVK_ANSI_Comma: openSettings()
        case kVK_DownArrow: cursor = min(cursor + 1, max(list.count - 1, 0))
        case kVK_UpArrow: cursor = max(cursor - 1, 0)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if !chosenClips.isEmpty { pasteChosen() }
            else if mods == .option, list.indices.contains(cursor), quick(list[cursor]) != nil { useAnswer(list[cursor]) }
            else if list.indices.contains(cursor) { use(list[cursor], plain: mods == .shift) }
        case kVK_Delete where mods == .command:
            if list.indices.contains(cursor) { store.remove(list[cursor]); cursor = min(cursor, max(shown.count - 1, 0)) }
        default:
            guard let i = Self.digits.firstIndex(of: Int(e.keyCode)) else { return false }
            if list.indices.contains(i) { if chosenClips.isEmpty { use(list[i]) } else { choose(list[i]) } }
        }
        return true
    }
    private func togglePreview() {
        let list = shown
        look(previewing == nil && list.indices.contains(cursor) ? list[cursor] : nil)
    }
}

// MARK: - 화면

struct PocketView: View {
    @ObservedObject var model: Model
    @ObservedObject var store: ClipStore
    @FocusState private var searching: Bool
    @State private var listHeight: CGFloat = 0
    @AppStorage("grabKey") private var grabKey = 0
    static let width: CGFloat = 420

    var body: some View {
        VStack(spacing: 0) {
            search
            if model.groups.count > 1 { filters }
            if !model.shelf.isEmpty { ShelfView(model: model); divider }
            if model.readBlocked { notice(L("Pocket can't see what you copy yet."), L("Allow"), "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard") }
            if store.paused { pausedBar }
            history
            divider
            if !model.chosenClips.isEmpty { choosing } else if let gone = store.removed { undoBar(gone.items.count) } else {
                if model.choosingAwake { AwakeBar(model: model); divider }
                footer
            }
        }
        .frame(width: Self.width)
        .foregroundStyle(Theme.text)
        .clipShape(shape)
        .background { Theme.panel.clipShape(shape) }
        .background { Color.clear.glassEffect(.regular, in: shape) }
        .overlay(shape.strokeBorder(model.dropping ? Theme.accent : Theme.text.opacity(0.1), lineWidth: model.dropping ? 2 : 1))
        .background { OuterShadow(shape: shape, radius: 22, y: 10) }
        .onDrop(of: [.fileURL], isTargeted: $model.dropping) { providers in
            guard !model.draggingOut else { return false }
            Task { @MainActor in
                var urls: [URL] = []
                for p in providers {
                    if let u = await withCheckedContinuation({ c in _ = p.loadObject(ofClass: URL.self) { u, _ in c.resume(returning: u) } }) { urls.append(u) }
                }
                model.hold(urls)
            }
            return true
        }
        .padding(PocketPanel.margin)
        .frame(maxHeight: .infinity, alignment: .top)
        .spoken().id(model.language)   // 줄마다 직접 적은 글자까지 새로 그린다
        .onChange(of: model.opened) { searching = true }
        .onAppear { searching = true }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 22, style: .continuous) }
    private var divider: some View { Rectangle().fill(Theme.text.opacity(0.08)).frame(height: 1) }

    private var search: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.dim)
            TextField("", text: $model.query, prompt: Text("Search text, links and images").foregroundStyle(Theme.dim))
                .accessibilityLabel("Search text, links and images")
                .textFieldStyle(.plain).font(.system(size: 16)).focused($searching)
            RoundButton(symbol: store.paused ? "play.fill" : "pause.fill", help: L(store.paused ? "Resume" : "Pause"), on: store.paused) { store.paused.toggle() }
            RoundButton(symbol: "gearshape", help: L("Settings (⌘,)")) { model.openSettings() }
        }
        .padding(.leading, 18).padding(.trailing, 12).frame(height: 54)
    }

    private var filters: some View {
        HStack(spacing: 4) {
            ForEach(model.groups, id: \.self) { g in
                FilterChip(title: g.title, on: g == model.group) { model.filter = g }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.bottom, 6)
        .accessibilityElement(children: .contain).accessibilityLabel("Show")
    }

    @ViewBuilder private var history: some View {
        let list = model.shown
        if list.isEmpty {
            VStack(spacing: 5) {
                if model.query.isEmpty { PocketMark(size: 76).padding(.bottom, 8) }
                Text(model.query.isEmpty ? "Nothing copied yet" : model.group == .all ? "No matches" : "No matches in \(model.group.title)").font(.system(size: 14, weight: .semibold))
                if model.query.isEmpty {
                    Text("Text, links and images you copy show up here.\nDrag a file to the top of the screen to hold it.")
                        .font(.system(size: 12)).foregroundStyle(Theme.dim).multilineTextAlignment(.center)
                } else if model.group != .all, store.clips.contains(where: { $0.matches(model.query) }) {
                    PillButton(title: L("Search All")) { model.filter = .all }.padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity).padding(.top, model.query.isEmpty ? 20 : 34).padding(.bottom, 34)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    let pins = list.prefix { $0.pinned != nil }.count
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, clip in
                            if pins > 0, i == 0 { header(L("Pinned"), L("Kept until you lock or quit")) }
                            if pins > 0, i == pins { header(L("Recent"), nil).padding(.top, 6) }
                            ClipRow(clip: clip, number: i < 9 ? i + 1 : nil, selected: i == model.cursor, model: model).id(clip.id)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
                }
                .scrollIndicators(.never)
                .frame(height: min(listHeight, model.shelf.isEmpty ? 440 : 360))
                .onChange(of: model.cursor) { if list.indices.contains(model.cursor) { proxy.scrollTo(list[model.cursor].id) } }
                .onChange(of: model.opened) { if let f = list.first { proxy.scrollTo(f.id, anchor: .bottom) } }
            }
        }
    }

    private var current: Clip? {
        let list = model.shown
        return list.indices.contains(model.cursor) ? list[model.cursor] : nil
    }

    private func header(_ title: String, _ note: String?) -> some View {
        HStack(spacing: 6) {
            Text(title).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
            if let note { Text(note) }
        }
        .font(.system(size: 11)).foregroundStyle(Theme.dim).padding(.horizontal, 11).padding(.top, 2).padding(.bottom, 3)
    }

    private var pausedBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "pause.fill").font(.system(size: 11))
            Text("Paused. New copies are not kept.").font(.system(size: 12, weight: .medium))
            Spacer()
            Button("Resume") { store.paused = false }.buttonStyle(.plain).font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(Theme.ink).padding(.horizontal, 14).frame(height: 34)
        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .padding(.horizontal, 10).padding(.bottom, 4)
    }

    private func undoBar(_ count: Int) -> some View {
        HStack(spacing: 4) {
            Text(count == 1 ? "Deleted" : "Deleted \(count)").font(.system(size: 12, weight: .semibold)).monospacedDigit().padding(.leading, 10)
            Spacer(minLength: 0)
            FooterButton(title: L("Undo"), symbol: "arrow.uturn.backward", hint: "⌘Z", on: true) { store.undo(); model.cursor = model.home }
        }
        .padding(.horizontal, 10).frame(height: 46)
    }

    private func notice(_ text: String, _ button: String, _ link: String) -> some View {
        HStack {
            Text(text).font(.system(size: 12))
            Spacer()
            Button(button) { NSWorkspace.shared.open(URL(string: link)!); model.close() }
                .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accentText)
        }
        .padding(.horizontal, 18).padding(.vertical, 8)
    }

    /// 여러 개를 고르는 동안만 아래 줄을 대신한다.
    private var choosing: some View {
        HStack(spacing: 4) {
            Text("\(model.chosenClips.count) chosen").font(.system(size: 12, weight: .semibold)).monospacedDigit().padding(.leading, 10)
            Text("Click more to add").font(.system(size: 12)).foregroundStyle(Theme.dim).padding(.leading, 4)
            Spacer(minLength: 0)
            FooterButton(title: L("Cancel"), symbol: nil) { model.chosen = [] }
            FooterButton(title: L(model.canPaste ? "Paste All" : "Copy All"), symbol: "return", on: true) { model.pasteChosen() }
        }
        .padding(.horizontal, 10).frame(height: 46)
    }

    private var footer: some View {
        HStack(spacing: 4) {
            FooterButton(title: L("Grab Text"), symbol: "text.viewfinder", hint: HotKeys.label(grabKey, "G")) { model.close(); model.grab() }
                .help("Copies text or a QR code from any part of the screen")
            FooterButton(title: L(model.awakeUntil == nil ? "Keep Awake" : "Awake"), symbol: model.awake ? "cup.and.saucer.fill" : "cup.and.saucer",
                         hint: model.awakeUntil.map { Awake.left($0, from: model.now) }, on: model.awake) { model.choosingAwake.toggle() }
                .help(model.screenToo ? "Keeps the Mac and its screen on" : "Keeps the Mac on. The screen can still turn off")
                .accessibilityValue(model.choosingAwake ? "Expanded" : "Collapsed")
            Spacer(minLength: 0)
            if model.query.isEmpty, let clip = current, clip.worthPreview {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) { Text("Space").fontWeight(.semibold); Image(systemName: "eye") }
                        .font(.system(size: 11)).foregroundStyle(Theme.dim).fixedSize().padding(.trailing, 4)
                    Color.clear.frame(width: 0, height: 0)
                }
                .accessibilityHidden(true)
            }
            RoundButton(symbol: "trash", help: L("Clear All")) { model.look(nil); store.clear(); model.cursor = 0 }
                .disabled(store.clips.isEmpty)
                .help("Clear All. Deletes everything, pins too, and empties the clipboard. Passwords can’t be brought back.")
        }
        .padding(.horizontal, 10).frame(height: 46)
    }
}

func askForPaste() {
    _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
}

enum Battery {
    private static func info() -> [String: Any]? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        return list.lazy.compactMap { IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any] }
            .first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }
    }
    static var exists: Bool { info() != nil }
    static func level() -> Int? {
        guard let i = info(), i[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue,
              let now = i[kIOPSCurrentCapacityKey] as? Int, let full = i[kIOPSMaxCapacityKey] as? Int, full > 0 else { return nil }
        return now * 100 / full
    }
    static func meets(_ rule: Int, _ level: Int?) -> Bool { level.map { rule == 100 || $0 < rule } ?? false }
}

/// Keep Awake 시간.
enum Awake {
    static let steps = [5, 10, 15, 20, 30, 45, 60, 90, 120, 150, 180, 240, 300, 360, 480, 600, 720]
    static func step(_ m: Int, up: Bool) -> Int { (up ? steps.first { $0 > m } : steps.last { $0 < m }) ?? m }
    static func text(_ m: Int) -> String {
        let h = m / 60, r = m % 60
        return h == 0 ? L("\(r) min") : r == 0 ? L("\(h) hr") : L("\(h) hr \(r) min")
    }
    static func left(_ until: Date, from: Date) -> String { text(max(1, Int((until.timeIntervalSince(from) / 60).rounded(.up)))) }
    /// 오늘이 아니면 요일까지 적는다.
    static func clock(_ d: Date, from: Date) -> String {
        Calendar.current.isDate(d, inSameDayAs: from) ? d.clock : d.formatted(.dateTime.weekday(.abbreviated).hour().minute().locale(Words.now.locale))
    }
}

/// 아래 줄 위로 펼쳐지는 Keep Awake 시간 고르기.
struct AwakeBar: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if model.awake {
                HStack(spacing: 6) {
                    title(model.awakeUntil.map { L("Awake until \(Awake.clock($0, from: model.now))") } ?? L("Awake until you turn it off"))
                    Spacer(minLength: 0)
                    if model.awakeUntil != nil { PillButton(title: L("+30 min")) { model.addAwake(30) }.accessibilityLabel("Add 30 minutes") }
                    PillButton(title: L("Turn Off"), filled: true) { model.stopAwake() }
                }
            } else {
                title(L("Keep your Mac awake for"))
                HStack(spacing: 6) {
                    PillButton(title: L("1 hr")) { model.keepAwake(60) }.accessibilityLabel("1 hour")
                    PillButton(title: L("2 hr")) { model.keepAwake(120) }.accessibilityLabel("2 hours")
                    PillButton(title: L("Always")) { model.keepAwake(nil) }.help("Until you turn it off")
                    Spacer(minLength: 0)
                    custom
                    PillButton(title: L("Start"), filled: true) { model.keepAwake(model.awakeMinutes) }
                        .help("Until \(Awake.clock(model.now.addingTimeInterval(Double(model.awakeMinutes) * 60), from: model.now))")
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 11)
    }

    private func title(_ s: String) -> some View { Text(s).font(.system(size: 12, weight: .semibold)).monospacedDigit() }

    private var custom: some View {
        HStack(spacing: 0) {
            nudge("minus", up: false)
            Text(Awake.text(model.awakeMinutes)).font(.system(size: 12, weight: .medium)).monospacedDigit().lineLimit(1).frame(width: 78)
            nudge("plus", up: true)
        }
        .background(Theme.text.opacity(0.08), in: Capsule())
        .accessibilityElement(children: .ignore).accessibilityLabel("Custom time").accessibilityValue(Awake.text(model.awakeMinutes))
        .accessibilityAdjustableAction { model.awakeMinutes = Awake.step(model.awakeMinutes, up: $0 == .increment) }
    }
    private func nudge(_ symbol: String, up: Bool) -> some View {
        let next = Awake.step(model.awakeMinutes, up: up)
        return Button { model.awakeMinutes = next } label: {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain).buttonRepeatBehavior(.enabled).disabled(next == model.awakeMinutes).opacity(next == model.awakeMinutes ? 0.35 : 1)
    }
}

struct PillButton: View {
    let title: String
    var filled = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(filled ? Theme.ink : Theme.text)
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 12).frame(height: 26)
                .background(filled ? Theme.accent.opacity(hover ? 0.85 : 1) : Theme.text.opacity(hover ? 0.14 : 0.08), in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
    }
}

/// 종류를 고르는 알약.
struct FilterChip: View {
    let title: String
    let on: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: on ? .semibold : .medium)).foregroundStyle(on ? Theme.ink : Theme.dim)
                .padding(.horizontal, 11).frame(height: 24)
                .background(on ? Theme.accent : Theme.text.opacity(hover ? 0.09 : 0), in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct FooterButton: View {
    let title: String
    let symbol: String?
    var hint: String? = nil
    var on = false
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .medium)) }
                Text(title).font(.system(size: 12, weight: .medium))
                if let hint { Text(hint).font(.system(size: 11)).foregroundStyle(on ? Theme.ink.opacity(0.7) : Theme.dim) }
            }
            .foregroundStyle(on ? Theme.ink : Theme.text)
            .padding(.horizontal, 10).frame(height: 28)
            .background(on ? Theme.accent : Theme.text.opacity(hover && enabled ? 0.09 : 0), in: Capsule())
            .contentShape(Capsule())
        }
        .fixedSize().layoutPriority(1)   // 옆의 안내가 자리를 뺏지 못하게
        .buttonStyle(.plain).opacity(enabled ? 1 : 0.4).onHover { hover = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct RoundButton: View {
    let symbol: String
    let help: String
    var on = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(on ? Theme.ink : Theme.dim)
                .frame(width: 30, height: 30).background(on ? Theme.accent : Theme.text.opacity(hover ? 0.09 : 0), in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.help(help).accessibilityLabel(help)
    }
}

// MARK: - 크게 보기

struct PreviewView: View {
    let clip: Clip
    let size: CGSize
    @State private var full: NSImage?
    static let caption: CGFloat = 34

    /// 내용 크기에 맞추되 화면의 80%를 넘지 않게.
    static func size(for clip: Clip, in screen: CGSize) -> CGSize {
        if clip.secret { return CGSize(width: 360, height: 90 + caption) }
        let most = CGSize(width: screen.width * 0.8, height: screen.height * 0.8 - caption)
        if let i = clip.image, i.size.width > 0, i.size.height > 0 {
            let up = CGFloat(clip.longSide) / max(i.size.width, i.size.height)
            let w = i.size.width * up, h = i.size.height * up, k = min(1, most.width / w, most.height / h)
            return CGSize(width: max(w * k, 260), height: max(h * k, 80) + caption)
        }
        let width = min(680, most.width)
        let box = NSAttributedString(string: String(body(clip).prefix(20_000)), attributes: PreviewText.style)
            .boundingRect(with: NSSize(width: width - PreviewText.inset * 2, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading])
        return CGSize(width: width, height: min(max(ceil(box.height) + PreviewText.inset * 2 + 4, 90), most.height) + caption)
    }
    static func body(_ clip: Clip) -> String { clip.kind == .files ? clip.files.map(\.path).joined(separator: "\n") : clip.text }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(spacing: 0) {
            Group {
                if clip.secret { SecretDots(size: 10) } else if let small = clip.image { Image(nsImage: full ?? small).resizable().interpolation(.high).scaledToFit() } else { PreviewText(text: Self.body(clip)) }
            }
            .frame(width: size.width, height: size.height - Self.caption)
            Text(note).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.dim).frame(height: Self.caption)
        }
        .foregroundStyle(Theme.text)
        .background(Theme.background)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.text.opacity(0.12), lineWidth: 1))
        .shadow(color: Theme.shadow, radius: 24, y: 10)
        .padding(PocketPanel.margin)
        .task {
            guard !clip.secret, let data = clip.imageData else { return }
            let most = min(clip.longSide, 3200)
            let cg = await Task.detached { () -> CGImage? in
                guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(src, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: most] as CFDictionary)
            }.value
            if let cg { full = NSImage(cgImage: cg, size: .zero) }
        }
    }
    private var note: String {
        if clip.secret { return L("Point at it in the list to see it") }
        return switch clip.kind {
        case .image: clip.preview
        case .files: clip.files.count == 1 ? L("1 file") : L("\(clip.files.count) files")
        case .text: clip.text.count == 1 ? L("1 character") : L("\(clip.text.count.formatted(.number.locale(Words.now.locale))) characters")
        }
    }
}

/// 아주 긴 글도 바로 뜨도록 AppKit 글상자를 쓴다.
struct PreviewText: NSViewRepresentable {
    let text: String
    static let inset: CGFloat = 24
    static var style: [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle(); p.lineSpacing = 4
        return [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor(Theme.text), .paragraphStyle: p]
    }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false; scroll.scrollerStyle = .overlay
        if let v = scroll.documentView as? NSTextView {
            v.isEditable = false; v.isSelectable = false; v.drawsBackground = false
            v.textContainer?.lineFragmentPadding = 0
            v.textContainerInset = NSSize(width: Self.inset, height: Self.inset)
            v.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: Self.style))
        }
        return scroll
    }
    func updateNSView(_ v: NSScrollView, context: Context) {}
}

// MARK: - 파일 선반

struct ShelfView: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) { ForEach(model.shelf, id: \.self) { FileTile(url: $0, model: model) } }
                    .padding(.horizontal, 12)
            }
            .scrollIndicators(.never)
            let files = model.pickedFiles, options = Conversion.options(for: files)
            HStack(spacing: 6) {
                if model.busy {
                    ProgressView().controlSize(.small)
                    Text("Working…").font(.system(size: 12)).foregroundStyle(Theme.dim)
                } else {
                    ForEach(options) { c in
                        Button { model.convert(c) } label: {
                            Text(c.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink)
                                .padding(.horizontal, 12).frame(height: 26).background(Theme.accent, in: Capsule())
                        }.buttonStyle(.plain)
                    }
                    if options.isEmpty { Text("Drag files out to where you need them").font(.system(size: 12)).foregroundStyle(Theme.dim) }
                }
                Spacer()
                FooterButton(title: L(files.isEmpty ? "Remove All" : "Remove"), symbol: nil) { model.letGo(files.isEmpty ? model.shelf : files) }
                    .help("Takes files off the shelf. The files themselves stay where they are.")
            }
            .frame(height: 28).padding(.leading, 16).padding(.trailing, 8)
            if let p = model.problem {
                Text(p).font(.system(size: 12)).foregroundStyle(Theme.danger).padding(.horizontal, 16)
            }
        }
        .padding(.bottom, 10)
    }
}

struct FileTile: View {
    let url: URL
    @ObservedObject var model: Model
    @State private var thumb: NSImage?

    var body: some View {
        let on = model.picked.contains(url)
        VStack(spacing: 5) {
            Image(nsImage: thumb ?? NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit()
                .frame(width: 60, height: 46).clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            Text(url.lastPathComponent).font(.system(size: 11)).lineLimit(1).truncationMode(.middle).frame(width: 76)
        }
        .padding(.horizontal, 6).padding(.vertical, 8)
        .background(on ? Theme.tint : .clear, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(DragSource(url: url, model: model))
        .help(url.lastPathComponent)
        .task(id: url) {
            let r = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 60, height: 46), scale: 2, representationTypes: .thumbnail)
            thumb = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: r).nsImage
        }
        .accessibilityLabel(url.lastPathComponent).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.picked.formSymmetricDifference([url]) }
    }
}

/// 누르면 고르고, 끌면 파일(고른 게 여러 개면 전부)을 밖으로 꺼낸다.
struct DragSource: NSViewRepresentable {
    let url: URL
    let model: Model
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ v: Handle, context: Context) { v.url = url; v.model = model }

    final class Handle: NSView, NSDraggingSource {
        var url: URL!
        weak var model: Model?
        private var out: [URL] = []
        private var start: NSPoint?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { NSWorkspace.shared.open(url) }
            start = event.locationInWindow
        }
        override func mouseUp(with event: NSEvent) {
            if start != nil { model?.picked.formSymmetricDifference([url]) }
            start = nil
        }
        override func mouseDragged(with event: NSEvent) {
            guard let model, let s = start, hypot(event.locationInWindow.x - s.x, event.locationInWindow.y - s.y) > 4 else { return }
            start = nil
            out = model.picked.contains(url) ? model.pickedFiles : [url]
            let items = out.enumerated().map { i, u in
                let item = NSDraggingItem(pasteboardWriter: u as NSURL)
                let p = convert(event.locationInWindow, from: nil), d = CGFloat(i) * 5
                item.setDraggingFrame(NSRect(x: p.x - 24 + d, y: p.y - 24 - d, width: 48, height: 48), contents: NSWorkspace.shared.icon(forFile: u.path))
                return item
            }
            model.draggingOut = true
            beginDraggingSession(with: items, event: event, source: self)
        }
        func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation {
            c == .outsideApplication ? [.copy, .move, .link, .generic] : []
        }
        func draggingSession(_ s: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) {
            model?.draggingOut = false
            if operation == .delete { return }
            if !operation.isEmpty { model?.letGo(out) }
        }
    }
}

// MARK: - 창과 메뉴 막대

final class PocketPanel: NSPanel {
    static let margin: CGFloat = 36
    var onKey: (NSEvent) -> Bool = { _ in false }
    /// 있으면 키보드를 가져가지 않고, 누르기만 하면 이걸 부른다.
    var onClick: (() -> Void)?
    var onRightClick: () -> Void = {}
    override var canBecomeKey: Bool { onClick == nil }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, let onClick { onClick(); return }
        if event.type == .rightMouseDown { onRightClick(); return }
        if event.type == .keyDown, onKey(event) { return }
        super.sendEvent(event)
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool { onKey(event) || super.performKeyEquivalent(with: event) }

    static func make(_ size: NSSize) -> PocketPanel {
        let p = PocketPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .popUpMenu
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.animationBehavior = .utilityWindow
        return p
    }
}

/// 아이콘 위에 얹어서 클릭과 파일 끌어다 놓기를 받는다.
final class IconCatcher: NSView {
    var click: () -> Void = {}
    var hover: () -> Void = {}
    var leave: () -> Void = {}
    var drop: ([URL]) -> Void = { _ in }
    var accepts: () -> Bool = { true }
    override func mouseDown(with event: NSEvent) { click() }
    var rightClick: () -> Void = {}
    override func rightMouseDown(with event: NSEvent) { rightClick() }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation {
        guard accepts() else { return [] }
        hover(); return s.draggingSourceOperationMask.contains(.copy) ? .copy : .generic
    }
    override func draggingExited(_ s: NSDraggingInfo?) { leave() }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        let urls = s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        leave(); drop(urls)
        return !urls.isEmpty
    }
}

/// 파일을 끄는 동안 화면 위쪽에 잠깐 나오는 큰 놓는 자리.
struct DropZone: View {
    let over: Bool
    static let size = NSSize(width: 300, height: 92)
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        HStack(spacing: 10) {
            Image(systemName: "tray.and.arrow.down").font(.system(size: 17, weight: .medium)).foregroundStyle(over ? Theme.ink : Theme.accentText)
            Text("Drop to hold in Pocket").font(.system(size: 14, weight: .semibold)).foregroundStyle(over ? Theme.ink : Theme.text)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background { (over ? Theme.accent : Theme.panel).clipShape(shape) }
        .background { Color.clear.glassEffect(.regular, in: shape) }
        .overlay(shape.inset(by: 6).strokeBorder(Theme.accent.opacity(over ? 0 : 0.7), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
        .background { OuterShadow(shape: shape, radius: 14, y: 6) }
        .padding(24)
        .spoken()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    #if TESTING
    let model = Testing.model()
    #else
    let model = Model()
    #endif
    private var settings: NSWindow?
    private var welcome: NSWindow?
    private var dim: Any?
    private var spoken: Any?
    private var item: NSStatusItem!
    private var panel: PocketPanel!
    private var previewPanel: PocketPanel?
    private var toastPanel: PocketPanel?
    private var toastTimer: Timer?
    private var timer: Timer?
    private var outside: Any?
    private var closedAt = Date.distantPast
    private var grabbing = false
    private var watch: Any?
    private var gone: Any?
    private var shared: Any?
    private var waiting: [URL] = []
    private var zone: PocketPanel?
    private var zoneTimer: Timer?
    private var dragWatch: Any?
    private var dragCount = NSPasteboard(name: .drag).changeCount

    func applicationDidFinishLaunching(_ note: Notification) {
        // 새로 쓰기 시작한 사람에게만 안내를 한 번 보여 준다. 전부터 쓰던 사람에게는 warmedUp이 남아 있다.
        let d = UserDefaults.standard, fresh = d.object(forKey: "warmedUp") == nil && !d.bool(forKey: "welcomed")
        TextReader.warmUp()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "Pocket"
        let button = item.button!
        button.setAccessibilityLabel("Pocket")
        let catcher = IconCatcher(frame: button.bounds)
        catcher.autoresizingMask = [.width, .height]
        catcher.registerForDraggedTypes([.fileURL])
        catcher.click = { [weak self] in self?.toggle(atIcon: true) }
        catcher.rightClick = { [weak self] in self?.iconMenu() }
        catcher.accepts = { [weak self] in self?.model.draggingOut == false }
        catcher.hover = { [weak self] in self?.item.button?.highlight(true) }
        catcher.leave = { [weak self] in self?.item.button?.highlight(false) }
        catcher.drop = { [weak self] urls in self?.model.hold(urls); self?.open(atIcon: true) }
        button.addSubview(catcher)
        watch = model.$awake.sink { [weak self] on in self?.item.button?.image = pocketGlyph(awake: on) }

        // 위젯에는 깨어 있는지만 알린다.
        shared = model.$awake.combineLatest(model.$awakeUntil).map { AwakeState(on: $0, until: $1) }
            .debounce(for: .seconds(0.2), scheduler: RunLoop.main).removeDuplicates().sink { $0.save() }

        // 언어를 바꾸면 열려 있는 창의 이름도 바꾸고, 만들어 둔 것은 다음에 새로 만든다. 값이 다 바뀐 뒤에 본다.
        spoken = model.$language.receive(on: DispatchQueue.main).sink { [weak self] _ in MainActor.assumeIsolated {
            AwakeState.share(language: Words.now.choice)
            self?.settings?.title = L("Pocket Settings"); self?.welcome?.title = L("Welcome to Pocket")
            self?.hideZone(); self?.zone = nil
        } }

        dim = model.store.$paused.sink { [weak self] in self?.item.button?.appearsDisabled = $0 }

        // 지워진 것을 크게 보고 있었으면 바로 닫는다.
        gone = model.store.$clips.receive(on: DispatchQueue.main).sink { [weak self] _ in MainActor.assumeIsolated { self?.dropPreview() } }

        panel = PocketPanel.make(NSSize(width: PocketView.width + PocketPanel.margin * 2, height: 800))
        panel.contentView = NSHostingView(rootView: PocketView(model: model, store: model.store))
        panel.delegate = self
        panel.onKey = { [weak self] e in self?.model.key(e, in: self?.panel.firstResponder as? NSTextView) ?? false }
        panel.onRightClick = { [weak self] in
            guard let m = self?.model, m.chosenClips.isEmpty, let clip = m.store.clips.first(where: { $0.id == m.hovered }) else { return }
            m.menu(for: clip)
        }
        model.openSettings = { [weak self] in self?.showSettings() }
        model.openWelcome = { [weak self] in self?.showWelcome() }
        model.close = { [weak self] in self?.hide() }
        model.toast = { [weak self] in self?.toast($0, $1) }
        model.grab = { [weak self] in self?.grabText() }
        model.show = { [weak self] in self?.preview($0) }

        // 복사 기록
        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common); timer = t
        if !waiting.isEmpty { let urls = waiting; waiting = []; DispatchQueue.main.async { [weak self] in self?.application(NSApp, open: urls) } }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.store.wipe(); self?.hide(); self?.hideToast() }
        }

        // 다른 앱에서 파일을 끌기 시작하면 놓는 자리를 보여 준다.
        dragWatch = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged]) { [weak self] e in
            MainActor.assumeIsolated { self?.watchDrag(e.type) }
        }

        model.rebind = { [weak self] in self?.bindKeys() }
        bindKeys()
        model.updates.start()
        d.set(true, forKey: "welcomed")
        if fresh { showWelcome() }
    }

    /// 위젯을 눌렀을 때.
    func application(_ app: NSApplication, open urls: [URL]) {
        // 꺼져 있던 앱을 위젯이 켠 경우, 준비가 끝난 뒤에 처리한다.
        guard timer != nil else { waiting += urls; return }
        for a in urls.compactMap(WidgetAction.init) {
            switch a {
            case .open: open(atIcon: false)
            case .grab: hide(); grabText()
            case .hour: model.keepAwake(60)
            case .twoHours: model.keepAwake(120)
            case .off: model.stopAwake()
            }
        }
    }
    func applicationWillTerminate(_ note: Notification) { AwakeState().save() }

    private func showSettings() {
        hide()
        let w = settings ?? SettingsView.window(model)
        if settings == nil { settings = w; w.center() }
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }
    /// 볼 때마다 첫 장부터 시작하도록 새로 만든다.
    private func showWelcome() {
        hide(); welcome?.close()
        let w = WelcomeView.window(model)
        welcome = w; w.center()
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }
    private func iconMenu() {
        hide()
        let m = ActionMenu(), store = model.store
        m.add(L("Open Pocket")) { [weak self] in self?.open(atIcon: true) }
        m.add(L(store.paused ? "Resume" : "Pause")) { store.paused.toggle() }
        if model.awake { m.add(L("Turn Off Keep Awake")) { [weak self] in self?.model.stopAwake() } }
        m.add(L("Settings…")) { [weak self] in self?.showSettings() }
        m.line()
        m.add(L("Quit Pocket")) { NSApp.terminate(nil) }
        m.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: item.button)
    }

    private func bindKeys() {
        #if !TESTING
        let d = UserDefaults.standard
        let opens = HotKeys.set(kVK_ANSI_V, 1, choice: d.integer(forKey: "openKey")) { [weak self] in self?.toggle(atIcon: false) }
        let grabs = HotKeys.set(kVK_ANSI_G, 2, choice: d.integer(forKey: "grabKey")) { [weak self] in self?.hide(); self?.grabText() }
        if !opens || !grabs { toast(L("That shortcut is taken. Pick another in Pocket’s Settings"), "keyboard") }
        #endif
    }

    private func tick() {
        model.checkAwake()
        model.checkBattery()
        guard !grabbing else { return }
        // 값이 같아도 넣기만 하면 화면을 다시 그려서 열려 있던 메뉴가 닫힌다. 바뀔 때만 넣는다.
        let blocked = NSPasteboard.general.accessBehavior == .alwaysDeny
        if model.readBlocked != blocked { model.readBlocked = blocked }
        let trusted = AXIsProcessTrusted()
        if model.canPaste != trusted { model.canPaste = trusted }
        let front = NSWorkspace.shared.frontmostApplication
        if panel.isVisible, Date().timeIntervalSince(model.now) > 15 { model.now = Date() }
        model.store.poll(from: front?.bundleIdentifier, name: front?.localizedName) { front?.icon }
        if model.cursor >= max(model.shown.count, 1) { model.cursor = 0 }
        dropPreview()
    }
    private func dropPreview() {
        if let id = model.previewing, !model.store.clips.contains(where: { $0.id == id }) { model.look(nil) }
    }

    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { open(atIcon: false); return false }

    private func toggle(atIcon: Bool) {
        // 아이콘을 누르면 먼저 창이 닫히므로, 방금 닫혔으면 다시 열지 않는다.
        if panel.isVisible { hide() } else if !atIcon || Date().timeIntervalSince(closedAt) > 0.25 { open(atIcon: atIcon) }
    }

    private func open(atIcon: Bool) {
        tick()
        model.dropMissing()
        model.filter = .all; model.query = ""; model.cursor = model.home; model.now = Date(); model.hovered = nil; model.chosen = []; model.choosingAwake = false; model.canPaste = AXIsProcessTrusted()
        let m = PocketPanel.margin, size = panel.frame.size
        let mouse = NSEvent.mouseLocation
        model.openedAt = mouse
        let iconFrame = item.button?.window?.frame
        let screen = (atIcon ? iconFrame.flatMap { f in NSScreen.screens.first { $0.frame.intersects(f) } } : nil)
            ?? NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main!
        let v = screen.visibleFrame
        var top = v.maxY - 6, x = v.midX - size.width / 2
        if atIcon, let f = iconFrame { x = f.midX - size.width / 2 } else { top = v.maxY - v.height * 0.16 }
        x = min(max(x, v.minX + 8 - m), v.maxX - 8 + m - size.width)
        panel.setFrameOrigin(NSPoint(x: x, y: top + m - size.height))
        panel.makeKeyAndOrderFront(nil)
        model.opened += 1
        if outside == nil {
            outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.hide() }
        }
    }

    private func hide() {
        guard panel.isVisible else { return }
        closedAt = Date()
        model.look(nil)
        panel.orderOut(nil)
        if let o = outside { NSEvent.removeMonitor(o); outside = nil }
    }
    func windowDidResignKey(_ n: Notification) { if !model.draggingOut { hide() } }

    // MARK: 크게 보기

    private func preview(_ clip: Clip?) {
        guard let clip else {
            previewPanel?.orderOut(nil); previewPanel?.contentView = nil   // 내용을 붙들고 있지 않는다
            return
        }
        let p = previewPanel ?? PocketPanel.make(.zero)
        previewPanel = p
        p.onClick = { [weak self] in self?.model.look(nil) }
        let v = (panel.screen ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame, m = PocketPanel.margin
        let size = PreviewView.size(for: clip, in: v.size)
        p.contentView = NSHostingView(rootView: PreviewView(clip: clip, size: size).spoken())
        p.setFrame(NSRect(x: v.midX - size.width / 2 - m, y: v.midY - size.height / 2 - m, width: size.width + m * 2, height: size.height + m * 2), display: true)
        p.orderFrontRegardless()
    }

    // MARK: 놓는 자리

    private func watchDrag(_ type: NSEvent.EventType) {
        let board = NSPasteboard(name: .drag)
        if type == .leftMouseDown { dragCount = board.changeCount; return }
        guard board.changeCount != dragCount else { return }
        dragCount = board.changeCount
        guard !model.draggingOut, !panel.isVisible, board.types?.contains(.fileURL) == true else { return }
        showZone()
    }

    private func showZone() {
        let p = zone ?? PocketPanel.make(NSSize(width: DropZone.size.width + 48, height: DropZone.size.height + 48))
        if zone == nil {
            zone = p
            let host = NSHostingView(rootView: DropZone(over: false))
            host.frame = NSRect(origin: .zero, size: p.frame.size)
            let catcher = IconCatcher(frame: host.bounds.insetBy(dx: 24, dy: 24))
            catcher.registerForDraggedTypes([.fileURL])
            catcher.hover = { host.rootView = DropZone(over: true) }
            catcher.leave = { host.rootView = DropZone(over: false) }
            catcher.drop = { [weak self] urls in self?.hideZone(); self?.model.hold(urls); self?.open(atIcon: false) }
            let box = NSView(frame: host.frame)
            box.addSubview(host); box.addSubview(catcher)
            p.contentView = box
        }
        let mouse = NSEvent.mouseLocation
        let v = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        p.setFrameOrigin(NSPoint(x: v.midX - p.frame.width / 2, y: v.maxY - p.frame.height + 14))
        p.orderFrontRegardless()
        // 손을 떼면 사라진다. 놓은 파일을 받을 틈을 조금 둔다.
        zoneTimer?.invalidate()
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] t in
            guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
            t.invalidate()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if self?.zoneTimer === t { self?.hideZone() } }
        }
        RunLoop.main.add(t, forMode: .common); zoneTimer = t
    }
    private func hideZone() { zoneTimer?.invalidate(); zone?.orderOut(nil) }

    // MARK: 화면 글자 복사

    private func grabText() {
        guard !grabbing else { return }
        guard CGPreflightScreenCaptureAccess() else {
            // macOS는 한 번만 물어본다. 그다음부터는 설정 화면을 직접 열어 준다.
            let asked = UserDefaults.standard.bool(forKey: "askedScreen")
            UserDefaults.standard.set(true, forKey: "askedScreen")
            CGRequestScreenCaptureAccess()
            if asked {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                toast(L("Turn on Pocket here, then reopen Pocket"), "text.viewfinder")
            }
            return
        }
        UserDefaults.standard.removeObject(forKey: "askedScreen")
        grabbing = true
        let store = model.store, board = store.board
        let before = ClipStore.contents(board), count = board.changeCount
        let secret = Secret.marked(board), ids = store.heldIDs, generation = store.generation
        // 파일을 남기지 않도록 클립보드로 받는다.
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-i", "-x", "-c"]
        p.terminationHandler = { _ in
            Task { @MainActor in
                defer { self.grabbing = false }
                // 고르는 사이에 화면이 잠겼으면 찍힌 화면도 남기지 않는다.
                guard store.generation == generation else { store.wipe(); return }
                guard board.changeCount != count else { return }   // Esc로 취소
                let data = board.data(forType: .png) ?? board.data(forType: .tiff)
                let corner = CGEvent(source: nil)?.location ?? .zero
                let scale = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }?.backingScaleFactor ?? 2
                let (code, read) = await Task.detached { () -> (QR.Found?, TextReader.Result?) in
                    guard let data, let image = NSBitmapImageRep(data: data) else { return (nil, nil) }
                    let size = CGSize(width: CGFloat(image.pixelsWide) / scale, height: CGFloat(image.pixelsHigh) / scale)
                    return Model.take(data) { ScreenText.collect(corner: corner, size: size) }
                }.value
                guard store.generation == generation else { store.wipe(); return }
                let text = code?.text ?? read?.text ?? ""
                if text.isEmpty {
                    store.write(before, secret: secret, ids: ids); store.skipCurrent()
                    self.toast(L("No text or QR code found there"), "text.viewfinder")
                } else {
                    store.putText(text, secret: code?.secret ?? false)
                    if let code { self.toast(code.note, "qrcode") } else if read?.needsCheck == true { self.toast(Model.check(text), "exclamationmark.triangle") } else { self.toast(Model.copied(text), "text.viewfinder") }
                }
            }
        }
        do { try p.run() } catch { grabbing = false; toast(L("Couldn't start screen selection"), "exclamationmark.triangle") }
    }

    // MARK: 알림

    private func toast(_ text: String, _ symbol: String) {
        let view = NSHostingView(rootView: HStack(spacing: 9) {
            Image(systemName: symbol).foregroundStyle(Theme.accentText)
            Text(text).lineLimit(1)
        }
        .font(.system(size: 13, weight: .medium)).padding(.horizontal, 18).frame(height: 40).frame(maxWidth: 460).fixedSize()
        .foregroundStyle(Theme.text)
        .background { Theme.panel.clipShape(Capsule()) }
        .background { Color.clear.glassEffect(.regular, in: Capsule()) }
        .background { OuterShadow(shape: Capsule(), radius: 12, y: 5) }.padding(24))
        let p = toastPanel ?? PocketPanel.make(.zero)
        toastPanel = p
        p.ignoresMouseEvents = true
        p.contentView = view
        p.setContentSize(view.fittingSize)
        let v = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        p.setFrameOrigin(NSPoint(x: v.midX - p.frame.width / 2, y: v.maxY - p.frame.height + 8))
        p.orderFrontRegardless()
        toastTimer?.invalidate()
        toastTimer = Timer.scheduledTimer(withTimeInterval: 1.9, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.hideToast() } }
    }
    private func hideToast() { toastTimer?.invalidate(); toastPanel?.orderOut(nil); toastPanel?.contentView = nil }
}

/// 메뉴 막대 그림: 글줄이 있는 클립보드. Keep Awake가 켜지면 안이 채워지고 글줄은 뚫린다.
func pocketGlyph(awake: Bool) -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
        NSColor.black.set()
        func cut(_ draw: () -> Void) {
            NSGraphicsContext.current?.compositingOperation = .clear
            draw()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
        }
        let board = NSBezierPath(roundedRect: NSRect(x: 3, y: 2, width: 12, height: 13), xRadius: 3.5, yRadius: 3.5)
        board.lineWidth = 1.5
        if awake { board.fill() }
        board.stroke()
        // 집게: 둘레를 조금 비워 판과 떨어져 보이게 한다
        let clip = NSBezierPath(roundedRect: NSRect(x: 5.75, y: 13, width: 6.5, height: 3.75), xRadius: 1.875, yRadius: 1.875)
        clip.lineWidth = 2.5
        cut { clip.fill(); clip.stroke() }
        clip.fill()
        let lines = NSBezierPath()
        lines.appendRoundedRect(NSRect(x: 6, y: 8.5, width: 6, height: 1.5), xRadius: 0.75, yRadius: 0.75)
        lines.appendRoundedRect(NSRect(x: 6, y: 5.5, width: 4, height: 1.5), xRadius: 0.75, yRadius: 0.75)
        if awake { cut { lines.fill() } } else { lines.fill() }
        return true
    }
    image.isTemplate = true
    return image
}

enum HotKeys {
    static let choices: [(String, Int)] = [("⌥", optionKey), ("⌃⌥", controlKey | optionKey), ("⌥⇧", optionKey | shiftKey), ("⌥⌘", optionKey | cmdKey)]
    static func label(_ choice: Int, _ letter: String) -> String { choices[choices.indices.contains(choice) ? choice : 0].0 + letter }
    private static var actions: [UInt32: () -> Void] = [:]
    private static var refs: [UInt32: EventHotKeyRef] = [:]
    private static var installed = false

    /// 단축키를 (다시) 건다. 다른 앱이 이미 쓰고 있으면 false.
    static func set(_ key: Int, _ id: UInt32, choice: Int, _ action: @escaping () -> Void) -> Bool {
        if !installed {
            installed = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                HotKeys.actions[id.id]?()
                return noErr
            }, 1, &spec, nil, nil)
        }
        if let old = refs.removeValue(forKey: id) { UnregisterEventHotKey(old) }
        actions[id] = action
        let mods = choices[choices.indices.contains(choice) ? choice : 0].1
        var ref: EventHotKeyRef?
        let ok = RegisterEventHotKey(UInt32(key), UInt32(mods), EventHotKeyID(signature: 0x504F434B, id: id), GetApplicationEventTarget(), 0, &ref) == noErr
        refs[id] = ref
        return ok
    }
}

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
