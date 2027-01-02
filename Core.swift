import AppKit
import AVFoundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

// MARK: - 복사 기록 (메모리에만 둔다. 파일로 저장하지 않는다)

struct Clip: Identifiable {
    enum Kind { case text, image, files }
    let id = UUID()
    var date = Date()
    let kind: Kind
    var contents: [[NSPasteboard.PasteboardType: Data]]
    var text: String
    var preview: String
    let image: NSImage?
    let files: [URL]
    var icon: NSImage?
    /// 원본 이미지의 긴 쪽 픽셀 수.
    var longSide = 0
    /// 지금 가리는 중인지. settle이 정한다.
    private(set) var secret = false
    /// 비밀번호 관리자에서 왔거나 기록하지 말라는 표시가 붙은 것. 묻지 않고 늘 가린다.
    var marked = false
    /// 비밀번호처럼 보이는지. 이미지는 글자를 읽기 전까지 nil이고, 그동안은 가려 둔다.
    var looks: Bool?
    /// 사용자의 답. true는 계속 가리기, false는 보이기.
    var answer: Bool?
    /// 지우는 시계가 시작된 때.
    var from = Date()
    var pinned: Date?
    /// 어느 앱에서 복사했는지.
    var app: String?
    /// 이미지 안의 글자. 검색에만 쓴다.
    var found = ""
    /// 추적 꼬리표를 떼기 전의 주소.
    var original: String?
    /// 계산식이나 색, 단위일 때의 답.
    var quick: QuickAnswer?

    static let imageTypes: [NSPasteboard.PasteboardType] = [.png, .tiff, .init("public.jpeg"), .init("public.heic")]
    var imageData: Data? {
        guard kind == .image else { return nil }
        for entry in contents { for type in Self.imageTypes { if let d = entry[type] { return d } } }
        return nil
    }
    mutating func settle(_ hiding: ImageHiding) {
        if marked || answer == true { secret = true }
        else if answer == false { secret = false }
        else { secret = kind == .image ? hiding != .off && looks != false : looks == true }
        if secret { pinned = nil }
    }
    /// 아직 짐작일 뿐인 이미지. 틀렸을 수 있으니 일찍 지우지 않는다.
    var guessed: Bool { secret && kind == .image && !marked && answer == nil }
    var checking: Bool { kind == .image && !marked && looks == nil }

    var hasStyle: Bool { kind == .text && contents.contains { $0[.rtf] != nil || $0[.html] != nil } }
    /// 두 줄로는 다 안 보이는 글이나 이미지.
    var worthPreview: Bool { !secret && (kind == .image || kind == .text && (text.count > 90 || text.contains("\n"))) }

    /// 글 전체가 웹 주소 하나일 때 사이트 이름과 그 뒤. 사이트는 @ 앞의 가짜 이름에 속지 않게 진짜 호스트를 쓴다.
    var link: (site: String, rest: String)? {
        guard kind == .text, !secret, text.utf8.count <= 4096 else { return nil }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines), low = t.lowercased()
        guard low.hasPrefix("http://") || low.hasPrefix("https://"), !t.contains(where: \.isWhitespace),
              let host = URL(string: t)?.host(), !host.isEmpty, let start = t.range(of: "://")?.upperBound else { return nil }
        let rest = t[start...].firstIndex { "/?#".contains($0) }.map { String(t[$0...]) } ?? ""
        return (host.lowercased().hasPrefix("www.") ? String(host.dropFirst(4)) : host, rest == "/" ? "" : rest)
    }
    var group: ClipFilter { kind == .image ? .images : kind == .files ? .files : link != nil ? .links : .text }

    func matches(_ query: String) -> Bool {
        query.isEmpty || !secret && (text.localizedStandardContains(query) || found.localizedStandardContains(query))
    }
    func same(as other: Clip) -> Bool {
        guard kind == other.kind else { return false }
        return kind == .text ? text == other.text : contents == other.contents
    }
}

/// 목록을 종류로 거르기.
enum ClipFilter: String, CaseIterable { case all = "All", text = "Text", links = "Links", images = "Images", files = "Files"
    var title: String {
        switch self { case .all: L("All"); case .text: L("Text"); case .links: L("Links"); case .images: L("Images"); case .files: L("Files") }
    }
}

/// 찾은 말이 보이도록 글에서 그 언저리만 잘라낸다.
enum Snippet {
    /// 없으면 nil. lead는 찾은 말 앞에 남길 글자 수.
    static func around(_ query: String, in text: String, lead: Int = 24, length: Int = 160) -> String? {
        guard !query.isEmpty, let hit = text.localizedStandardRange(of: query) else { return nil }
        var start = text.index(hit.lowerBound, offsetBy: -lead, limitedBy: text.startIndex) ?? text.startIndex
        // 낱말 중간이나 쉼표에서 시작하지 않게 한다.
        if start > text.startIndex, let gap = text[start..<hit.lowerBound].firstIndex(where: \.isWhitespace) { start = text.index(after: gap) }
        let end = text.index(start, offsetBy: max(length, lead + query.count), limitedBy: text.endIndex) ?? text.endIndex
        let piece = text[start..<end].split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return (start > text.startIndex ? "…" : "") + piece + (end < text.endIndex ? "…" : "")
    }
    static func ranges(_ query: String, in text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = [], from = text.startIndex
        while !query.isEmpty, from < text.endIndex, let r = text[from...].localizedStandardRange(of: query), !r.isEmpty { found.append(r); from = r.upperBound }
        return found
    }
}

/// 비밀번호가 보이는 듯한 이미지를 어떻게 할지.
enum ImageHiding: String, CaseIterable { case ask, on, off }

/// 주소에 붙은 추적 꼬리표 떼기. 잘 알려진 것만 떼고 나머지는 한 글자도 바꾸지 않는다.
enum Links {
    private static let names: Set<String> = [
        "fbclid", "gclid", "gclsrc", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "ttclid", "twclid", "li_fat_id", "igshid", "igsh",
        "mc_cid", "mc_eid", "_hsenc", "_hsmi", "mkt_tok", "vero_id", "oly_anon_id", "oly_enc_id", "srsltid", "n_media", "n_query", "n_rank", "n_ad", "n_ad_group", "n_campaign_type"]
    /// 다른 곳에서는 뜻이 있을 수 있어 그 사이트에서만 뗀다.
    private static let bySite: [(String, Set<String>)] = [
        ("youtube.com", ["si", "pp"]), ("youtu.be", ["si"]), ("spotify.com", ["si"]), ("twitter.com", ["s", "t", "ref_src", "ref_url"]), ("x.com", ["s", "t", "ref_src", "ref_url"])]

    /// 글 전체가 주소 하나이고 뗄 것이 있을 때만 새 주소를 준다.
    static func clean(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count <= 4096, !t.contains(where: \.isWhitespace), let host = URL(string: t)?.host()?.lowercased(),
              t.lowercased().hasPrefix("http://") || t.lowercased().hasPrefix("https://") else { return nil }
        let hash = t.firstIndex(of: "#") ?? t.endIndex
        guard let mark = t[..<hash].firstIndex(of: "?") else { return nil }
        let site = bySite.first { host == $0.0 || host.hasSuffix("." + $0.0) }?.1 ?? []
        let parts = t[t.index(after: mark)..<hash].split(separator: "&", omittingEmptySubsequences: false)
        let kept = parts.filter { part in
            let name = part.prefix { $0 != "=" }.lowercased()
            return !(name.hasPrefix("utm_") || names.contains(name) || site.contains(name))
        }
        guard kept.count < parts.count else { return nil }
        return t[..<mark] + (kept.isEmpty ? "" : "?" + kept.joined(separator: "&")) + t[hash...]
    }
}

/// 비밀번호를 알아보는 법. 틀려도 커서를 올리면 보이므로, 애매하면 가리는 쪽을 고른다.
enum Secret {
    static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    /// 비밀번호 관리자가 "기록하지 말라"고 붙이는 표시.
    static let marks: Set<NSPasteboard.PasteboardType> = [concealed, .init("org.nspasteboard.TransientType"), .init("com.agilebits.onepassword")]
    static let managers: Set<String> = [
        "com.apple.passwords", "com.apple.keychainaccess", "com.1password.1password", "com.agilebits.onepassword7", "com.agilebits.onepassword-osx",
        "com.bitwarden.desktop", "org.keepassxc.keepassxc", "com.lastpass.lastpass", "com.lastpass.lastpassmacdesktop", "com.dashlane.dashlanephonefinal",
        "me.proton.pass.electron", "in.sinew.enpass-desktop", "com.nordpass.macos.nordpass", "com.markmcguill.strongbox.mac"]

    static func marked(_ board: NSPasteboard) -> Bool {
        (board.pasteboardItems ?? []).contains { !marks.isDisjoint(with: $0.types) } || !marks.isDisjoint(with: board.types ?? [])
    }
    /// 표시 없이 복사된 것 중 비밀번호처럼 생긴 한 덩어리.
    static func looksLike(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (8...256).contains(t.count), t.allSatisfy({ $0.isASCII && !$0.isWhitespace }) else { return false }
        let digit = t.contains(where: \.isNumber), upper = t.contains(where: \.isUppercase), lower = t.contains(where: \.isLowercase)
        let symbol = t.contains { "!@#$%^&*?+=~".contains($0) }
        guard digit, upper && lower || symbol && (upper || lower) else { return false }
        // 주소, 이메일, 경로, 파일 이름은 비밀번호가 아니다.
        if t.contains("://") || t.hasPrefix("/") || t.hasPrefix("~/") || t.lowercased().hasPrefix("www.") { return false }
        if t.range(of: #"^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$"#, options: .regularExpression) != nil { return false }
        if let dot = t.lastIndex(of: "."), let type = UTType(filenameExtension: String(t[t.index(after: dot)...])), !type.isDynamic { return false }
        return true
    }
}

final class ClipStore: ObservableObject {
    static let limit = 20
    static let pinLimit = 20
    static let lifetime: TimeInterval = 3600
    static let undoTime: TimeInterval = 5
    static let maxBytes = 60_000_000

    /// 고정한 것이 앞, 나머지는 최근 순.
    @Published private(set) var clips: [Clip] = []
    @Published var paused = false
    /// 방금 지운 것. 비밀번호는 여기에도 남기지 않는다.
    @Published private(set) var removed: Removed?
    struct Removed {
        let items: [(index: Int, clip: Clip)]
        let date: Date
        /// 함께 비운 클립보드 내용과, 비운 직후의 changeCount.
        let board: (contents: [[NSPasteboard.PasteboardType: Data]], id: UUID, count: Int)?
    }
    var hiding = ImageHiding.ask { didSet { if hiding != oldValue { settleAll() } } }
    var secretLife: TimeInterval = 300
    var cleansLinks = true
    var ignored: Set<String> = []

    let board: NSPasteboard
    private var seen: Int
    private var lastApp: String?
    /// 지금 클립보드에 올라가 있는 기록과 그때의 changeCount.
    private var held: (ids: Set<UUID>, count: Int) = ([], -1)
    /// 전부 지울 때마다 오른다. 진행 중이던 작업이 지운 뒤에 되살려 쓰지 않도록 확인한다.
    private(set) var generation = 0
    var heldIDs: Set<UUID> { held.count == board.changeCount ? held.ids : [] }

    init(board: NSPasteboard = .general) {
        self.board = board
        seen = board.changeCount
    }

    /// 새로 복사된 게 있으면 담고, 오래된 건 지운다.
    func poll(now: Date = Date(), from app: String? = nil, name: String? = nil, icon: () -> NSImage? = { nil }) {
        prune(now: now)
        // 복사하자마자 다른 앱으로 넘어갔을 수 있으니, 바로 앞에 있던 앱도 함께 본다.
        let apps = Set([app, lastApp].compactMap { $0?.lowercased() })
        lastApp = app
        guard board.changeCount != seen else { return }
        seen = board.changeCount
        guard !paused, apps.isDisjoint(with: ignored.map { $0.lowercased() }) else { return }
        guard var clip = Self.read(board) else { return }
        clip.icon = icon(); clip.app = name
        clip.date = now; clip.from = now
        if clip.kind != .files, !apps.isDisjoint(with: Secret.managers) { clip.marked = true }
        if cleansLinks, board.changeCount == seen, clip.kind == .text, !clip.marked, let link = Links.clean(clip.text) {
            clip.original = clip.text
            clip.text = link; clip.preview = link
            clip.contents = [[.string: Data(link.utf8), .URL: Data(link.utf8)]]
            write(clip.contents)
            seen = board.changeCount
        }
        held = ([add(clip)], seen)
    }
    /// 이미 있던 것과 같으면 앞으로 옮기고, 고정과 답한 것은 이어 간다.
    @discardableResult
    func add(_ new: Clip) -> UUID {
        var clip = new
        if let old = clips.first(where: { $0.same(as: clip) }) {
            clip.marked = clip.marked || old.marked
            clip.answer = old.answer; clip.pinned = old.pinned
            if clip.kind == .image { clip.looks = old.looks; clip.found = old.found }
            clip.original = clip.original ?? old.original
        }
        clip.settle(hiding)
        clips = Self.sorted([clip] + clips.filter { !$0.same(as: clip) })
        return clip.id
    }
    /// 고정한 것은 먼저 고정한 순서대로 앞에 두고, 개수 제한에서 뺀다.
    private static func sorted(_ all: [Clip]) -> [Clip] {
        all.filter { $0.pinned != nil }.sorted { $0.pinned! < $1.pinned! } + all.filter { $0.pinned == nil }.prefix(limit)
    }
    private func change(_ id: UUID, _ edit: (inout Clip) -> Void) {
        guard let i = clips.firstIndex(where: { $0.id == id }) else { return }
        var clip = clips[i]
        edit(&clip); clip.settle(hiding)
        var all = clips
        all[i] = clip
        clips = Self.sorted(all)
    }
    private func settleAll() {
        clips = Self.sorted(clips.map { var c = $0; c.settle(hiding); return c })
    }

    /// 이미지에서 읽은 글자와 비밀번호가 보이는지.
    func learned(_ id: UUID, text: String, looks: Bool) { change(id) { $0.found = text; $0.looks = looks } }
    /// 계속 가릴지에 대한 답. 가리기로 하면 그때부터 지우는 시계가 돈다.
    func answer(_ id: UUID, hide: Bool, now: Date = Date()) { change(id) { $0.answer = hide; if hide { $0.from = now } } }
    /// 고정할 자리가 없으면 false.
    @discardableResult
    func pin(_ id: UUID, now: Date = Date()) -> Bool {
        guard let clip = clips.first(where: { $0.id == id }), !clip.secret else { return false }
        guard clip.pinned != nil || clips.filter({ $0.pinned != nil }).count < Self.pinLimit else { return false }
        change(id) { if $0.pinned == nil { $0.pinned = now } else { $0.pinned = nil; $0.from = now } }
        return true
    }

    /// 저절로 지워지는 때. 고정한 것은 없다.
    func expiry(_ clip: Clip) -> Date? {
        clip.pinned != nil ? nil : clip.from.addingTimeInterval(clip.secret && !clip.guessed ? min(secretLife, Self.lifetime) : Self.lifetime)
    }
    func prune(now: Date) {
        if let r = removed, now.timeIntervalSince(r.date) >= Self.undoTime { removed = nil }
        let old = clips.filter { expiry($0).map { $0 <= now } ?? false }
        guard !old.isEmpty else { return }
        let ids = Set(old.map(\.id))
        clips.removeAll { ids.contains($0.id) }
        for clip in old where clip.secret { emptyBoard(of: clip) }
    }

    // MARK: 지우기와 되돌리기

    func remove(_ clip: Clip, now: Date = Date()) {
        guard let i = clips.firstIndex(where: { $0.id == clip.id }) else { return }
        let gone = clips.remove(at: i), wasHeld = heldIDs.contains(gone.id)
        emptyBoard(of: gone)
        removed = gone.secret ? nil : Removed(items: [(i, gone)], date: now, board: wasHeld ? (gone.contents, gone.id, board.changeCount) : nil)
    }
    /// 지운 것이 아직 클립보드에 있으면 그것도 비운다. 그 뒤에 새로 복사한 건 건드리지 않는다.
    private func emptyBoard(of clip: Clip) {
        guard heldIDs.contains(clip.id) else { return }
        board.clearContents()
        held = ([], -1)
        skipCurrent()
    }
    /// 기록과 함께 지금 클립보드에 있는 것도 비운다. 안 그러면 마지막 복사가 ⌘V로 남는다.
    func clear(now: Date = Date()) {
        let ids = heldIDs, items = Array(clips.enumerated()).filter { !$0.element.secret }.map { (index: $0.offset, clip: $0.element) }
        let last = ids.count == 1 ? items.first { ids.contains($0.clip.id) }?.clip : nil
        wipe()
        if !items.isEmpty { removed = Removed(items: items, date: now, board: last.map { ($0.contents, $0.id, board.changeCount) }) }
    }
    /// 되돌릴 수 없게 전부 지운다(화면 잠금).
    func wipe() {
        clips = []; removed = nil
        generation += 1
        held = ([], -1)
        board.clearContents()
        skipCurrent()
    }
    func undo() {
        guard let r = removed else { return }
        removed = nil
        var all = clips
        for (i, clip) in r.items where !all.contains(where: { $0.same(as: clip) }) { all.insert(clip, at: min(i, all.count)) }
        clips = Self.sorted(all)
        if let b = r.board, board.changeCount == b.count { write(b.contents, ids: [b.id]); skipCurrent() }
    }
    /// 지금 클립보드에 있는 건 기록하지 않고 지나간다.
    func skipCurrent() { seen = board.changeCount }

    func put(_ clip: Clip, plain: Bool = false, original: Bool = false) {
        var contents = plain && clip.kind == .text ? [[.string: Data(clip.text.utf8)]] : clip.contents
        if original, let link = clip.original { contents = [[.string: Data(link.utf8)]] }
        write(contents, secret: clip.secret, ids: [clip.id])
        skipCurrent()
        if let i = clips.firstIndex(where: { $0.id == clip.id }) {
            var c = clips[i], all = clips
            c.date = Date(); c.from = c.date
            all.remove(at: i)
            clips = Self.sorted([c] + all)
        }
    }
    /// 앱이 만든 이미지를 클립보드에 올리고 목록에도 새로 담는다. 원본은 그대로 둔다.
    func putImage(_ png: Data, from clip: Clip, text: String = "", looks: Bool? = nil) {
        write([[.png: png]]); skipCurrent()
        guard !paused, var new = Self.read(board) else { return }
        new.app = clip.app; new.icon = clip.icon; new.found = text; new.looks = looks
        held = ([add(new)], seen)
    }
    func putText(_ text: String, secret: Bool = false) {
        write([[.string: Data(text.utf8)]], secret: secret || Secret.looksLike(text))
    }
    /// 비밀번호는 표시를 다시 붙여 다른 클립보드 앱도 남기지 않게 하고, 다른 기기로도 보내지 않는다.
    func write(_ contents: [[NSPasteboard.PasteboardType: Data]], secret: Bool = false, ids: Set<UUID> = []) {
        if secret { board.prepareForNewContents(with: .currentHostOnly) } else { board.clearContents() }
        board.writeObjects(contents.map { entry in
            let item = NSPasteboardItem()
            for (type, data) in entry { item.setData(data, forType: type) }
            if secret { item.setString("", forType: Secret.concealed) }
            return item
        })
        held = (ids, board.changeCount)
    }

    /// 여러 개를 고른 순서대로 붙여넣을 묶음으로 만든다. 이어진 글은 한 줄씩, 이어진 파일은 한꺼번에, 이미지는 하나씩.
    static func batches(_ clips: [Clip]) -> [[[NSPasteboard.PasteboardType: Data]]] {
        var out: [[[NSPasteboard.PasteboardType: Data]]] = [], lines: [String] = [], last: Clip.Kind?
        func flush() {
            if !lines.isEmpty { out.append([[.string: Data(lines.joined(separator: "\n").utf8)]]) }
            lines = []
        }
        for clip in clips {
            switch clip.kind {
            case .text:
                var t = clip.text
                while t.last?.isNewline == true { t.removeLast() }
                lines.append(t)
            case .files where last == .files: out[out.count - 1] += clip.contents
            default: flush(); out.append(clip.contents)
            }
            last = clip.kind
        }
        flush()
        return out
    }

    static func contents(_ board: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        (board.pasteboardItems ?? []).compactMap { item in
            var entry: [NSPasteboard.PasteboardType: Data] = [:]
            for type in [.string, .rtf, .html, .fileURL, .URL, .png] as [NSPasteboard.PasteboardType] where item.types.contains(type) {
                entry[type] = item.data(forType: type)
            }
            if entry[.png] == nil {
                for type in [.tiff, .init("public.jpeg"), .init("public.heic")] as [NSPasteboard.PasteboardType] where item.types.contains(type) {
                    if let d = item.data(forType: type) { entry[type] = d; break }
                }
            }
            return entry.isEmpty ? nil : entry
        }
    }

    static func read(_ board: NSPasteboard) -> Clip? {
        let marked = Secret.marked(board)
        let all = contents(board)
        guard !all.isEmpty, all.reduce(0, { $0 + $1.values.reduce(0) { $0 + $1.count } }) <= maxBytes else { return nil }
        let files = all.compactMap { $0[.fileURL].flatMap { URL(dataRepresentation: $0, relativeTo: nil) }?.standardizedFileURL }
        if !files.isEmpty {
            let names = files.map(\.lastPathComponent).joined(separator: ", ")
            return Clip(kind: .files, contents: all, text: names, preview: names, image: nil, files: files, marked: marked)
        }
        let text = all.compactMap { $0[.string].flatMap { String(data: $0, encoding: .utf8) } }.joined(separator: "\n")
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let short = text.prefix(600).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return Clip(kind: .text, contents: all, text: text, preview: short, image: nil, files: [], marked: marked, looks: Secret.looksLike(text), quick: QuickAnswer.of(text))
        }
        for entry in all {
            for type in Clip.imageTypes {
                guard let data = entry[type], let (thumb, size) = thumbnail(data) else { continue }
                return Clip(kind: .image, contents: all, text: "Image", preview: "\(size.0) × \(size.1)", image: thumb, files: [], longSide: max(size.0, size.1), marked: marked)
            }
        }
        return nil
    }

    private static func thumbnail(_ data: Data) -> (NSImage, (Int, Int))? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 640] as CFDictionary) else { return nil }
        return (NSImage(cgImage: cg, size: .zero), (w, h))
    }
}

// MARK: - 변환 (원본은 그대로 두고 옆에 새 파일을 만든다)

enum Conversion: Hashable, Identifiable {
    case audio, image(UTType), smaller, mergePDF
    var id: Self { self }
    var title: String {
        switch self {
        case .audio: L("Extract Audio")
        case .image(let t): L("To \(t == .jpeg ? "JPEG" : t == .png ? "PNG" : "HEIC")")
        case .smaller: L("Shrink")
        case .mergePDF: L("Merge PDFs")
        }
    }

    static func options(for urls: [URL]) -> [Conversion] {
        let types = urls.map { UTType(filenameExtension: $0.pathExtension) ?? .data }
        guard !types.isEmpty else { return [] }
        if types.allSatisfy({ $0.conforms(to: .movie) }) { return [.audio] }
        if types.allSatisfy({ $0.conforms(to: .pdf) }) { return types.count > 1 ? [.mergePDF] : [] }
        if types.allSatisfy({ $0.conforms(to: .image) && !$0.conforms(to: .svg) }) {
            return [UTType.jpeg, .png, .heic].filter { t in !types.allSatisfy { $0 == t } }.map { .image($0) } + [.smaller]
        }
        return []
    }
}

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

enum Converter {
    static func run(_ conversion: Conversion, on urls: [URL]) async throws -> [URL] {
        switch conversion {
        case .mergePDF: return [try merge(urls)]
        case .image(let type): return try urls.filter { UTType(filenameExtension: $0.pathExtension) != type }.map { try image($0, to: type) }
        case .smaller:
            let made = try urls.compactMap(smaller)
            if made.isEmpty { throw Problem(L(urls.count == 1 ? "This image is already small." : "These images are already small.")) }
            return made
        case .audio:
            var out: [URL] = []
            for url in urls { out.append(try await audio(url)) }
            return out
        }
    }

    /// 원본 폴더에 겹치지 않는 이름으로. 쓸 수 없는 폴더면 다운로드 폴더로.
    static func output(_ source: URL, name: String? = nil, ext: String) -> URL {
        let fm = FileManager.default
        var folder = source.deletingLastPathComponent()
        if !fm.isWritableFile(atPath: folder.path) { folder = fm.urls(for: .downloadsDirectory, in: .userDomainMask)[0] }
        let base = name ?? source.deletingPathExtension().lastPathComponent
        var url = folder.appendingPathComponent("\(base).\(ext)"), n = 2
        while fm.fileExists(atPath: url.path) { url = folder.appendingPathComponent("\(base) \(n).\(ext)"); n += 1 }
        return url
    }

    static func image(_ url: URL, to type: UTType) throws -> URL {
        let bad = Problem(L("Couldn't read \(url.lastPathComponent)."))
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw bad }
        let ext = type == .jpeg ? "jpg" : type.preferredFilenameExtension ?? "png"
        let out = output(url, ext: ext)
        guard let dst = CGImageDestinationCreateWithURL(out as CFURL, type.identifier as CFString, 1, nil) else { throw Problem(L("Couldn't save the new image.")) }
        var props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] ?? [:]
        props[kCGImageDestinationLossyCompressionQuality] = 0.92
        var picture = cg
        let opaque: [CGImageAlphaInfo] = [.none, .noneSkipFirst, .noneSkipLast]
        if type == .jpeg, !opaque.contains(cg.alphaInfo) {   // 투명한 곳은 흰색으로
            guard let white = flat(cg) else { throw bad }
            picture = white
        }
        CGImageDestinationAddImage(dst, picture, props as CFDictionary)
        guard CGImageDestinationFinalize(dst) else {
            try? FileManager.default.removeItem(at: out)
            throw Problem(L("Couldn't save the new image."))
        }
        return out
    }

    private static func flat(_ cg: CGImage) -> CGImage? {
        guard let c = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let r = CGRect(x: 0, y: 0, width: cg.width, height: cg.height)
        c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(r); c.draw(cg, in: r)
        return c.makeImage()
    }

    /// 투명 정보가 있다고 적혀 있어도 실제로 비치는 곳이 있는지 본다.
    private static func seeThrough(_ cg: CGImage) -> Bool {
        if [.none, .noneSkipFirst, .noneSkipLast].contains(cg.alphaInfo) { return false }
        guard let c = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return true }
        c.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard let p = c.data?.assumingMemoryBound(to: UInt8.self) else { return true }
        for i in stride(from: 3, to: cg.width * cg.height * 4, by: 4) where p[i] != 255 { return true }
        return false
    }

    /// 긴 쪽을 2560픽셀까지로 줄이고 더 가볍게 저장한다. 별로 안 줄면 파일을 만들지 않고 nil.
    static func smaller(_ url: URL) throws -> URL? {
        let bad = Problem(L("Couldn't read \(url.lastPathComponent)."))
        guard let old = try? Data(contentsOf: url), let src = CGImageSourceCreateWithData(old as CFData, nil),
              let kind = (CGImageSourceGetType(src) as String?).flatMap({ UTType($0) }) else { throw bad }
        let heic = kind == .heic || kind == .heif
        if CGImageSourceGetCount(src) > 1, !heic, kind != .jpeg {
            throw Problem(L("\(url.lastPathComponent) has more than one picture in it, so it was left alone."))
        }
        let info = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        guard let w = info?[kCGImagePropertyPixelWidth] as? Int, let h = info?[kCGImagePropertyPixelHeight] as? Int,
              var cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: min(max(w, h), 2560)] as CFDictionary) else { throw bad }
        let type: UTType = heic ? .heic : seeThrough(cg) ? .png : .jpeg
        if type == .jpeg { guard let white = flat(cg) else { throw bad }; cg = white }
        let new = NSMutableData()
        guard let dst = CGImageDestinationCreateWithData(new, type.identifier as CFString, 1, nil) else { throw Problem(L("Couldn't save the new image.")) }
        CGImageDestinationAddImage(dst, cg, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        guard CGImageDestinationFinalize(dst) else { throw Problem(L("Couldn't save the new image.")) }
        guard Double(new.length) < Double(old.count) * 0.9 else { return nil }
        let out = output(url, name: url.deletingPathExtension().lastPathComponent + " small", ext: type == .jpeg ? "jpg" : type == .png ? "png" : "heic")
        do { try new.write(to: out, options: .withoutOverwriting) } catch { throw Problem(L("Couldn't save the new image.")) }
        return out
    }

    static func size(_ urls: [URL]) -> String {
        let bytes = urls.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        return Int64(bytes).formatted(.byteCount(style: .file).locale(Words.now.locale))
    }

    static func merge(_ urls: [URL]) throws -> URL {
        let result = PDFDocument()
        for url in urls {
            guard let doc = PDFDocument(url: url) else { throw Problem(L("Couldn't read \(url.lastPathComponent).")) }
            guard !doc.isLocked else { throw Problem(L("\(url.lastPathComponent) is locked with a password.")) }
            for i in 0..<doc.pageCount {
                if let page = doc.page(at: i)?.copy() as? PDFPage { result.insert(page, at: result.pageCount) }
            }
        }
        let out = output(urls[0], name: urls[0].deletingPathExtension().lastPathComponent + " merged", ext: "pdf")
        guard result.write(to: out) else { throw Problem(L("Couldn't save the merged PDF.")) }
        return out
    }

    static func audio(_ url: URL) async throws -> URL {
        let asset = AVURLAsset(url: url)
        guard let tracks = try? await asset.loadTracks(withMediaType: .audio) else { throw Problem(L("This type of video isn't supported.")) }
        guard !tracks.isEmpty else { throw Problem(L("\(url.lastPathComponent) has no sound.")) }
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { throw Problem(L("This type of video isn't supported.")) }
        let out = output(url, ext: "m4a")
        do { try await session.export(to: out, as: .m4a) } catch {
            try? FileManager.default.removeItem(at: out)
            throw Problem(L("Couldn't get the sound out of \(url.lastPathComponent)."))
        }
        return out
    }
}

// MARK: - 이미지에서 글자 읽기 (맥 안에서만)

/// QR 코드. 읽기만 하고 링크를 열지는 않는다.
enum QR {
    struct Found: Sendable, Equatable { var text: String; var secret = false; var note: String }

    /// QR만 잡았거나 글자가 없으면 QR을, 글 옆에 작게 있으면 글자를 쓴다. share는 QR이 차지하는 넓이.
    static func read(_ data: Data) -> (found: Found, share: CGFloat)? {
        let r = VNDetectBarcodesRequest()
        r.symbologies = [.qr, .microQR]
        try? VNImageRequestHandler(data: data).perform([r])
        var seen = Set<String>()
        let codes = (r.results ?? []).filter { c in c.payloadStringValue.map { !$0.isEmpty && seen.insert($0).inserted } ?? false }
        guard !codes.isEmpty else { return nil }
        let share = codes.reduce(0) { $0 + $1.boundingBox.width * $1.boundingBox.height }
        let all = codes.sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }.map { meaning($0.payloadStringValue!) }
        if all.count == 1 { return (all[0], share) }
        return (Found(text: all.map(\.text).joined(separator: "\n"), secret: all.contains(where: \.secret), note: L("Copied \(all.count) QR codes")), share)
    }

    static func meaning(_ raw: String) -> Found {
        let low = raw.lowercased()
        if low.hasPrefix("wifi:") {
            let f = fields(String(raw.dropFirst(5)))
            if let p = f["P"], !p.isEmpty { return Found(text: p, secret: true, note: L("Copied the Wi-Fi password. It’s hidden")) }
            if let s = f["S"], !s.isEmpty { return Found(text: s, note: L("Copied the Wi-Fi name. It has no password")) }
        }
        if low.hasPrefix("otpauth") { return Found(text: raw, secret: true, note: L("Copied a sign-in code setup. It’s hidden")) }
        // 어디로 가는 링크인지 바로 보이게 주소를 적는다.
        if low.hasPrefix("http://") || low.hasPrefix("https://"), let host = URL(string: raw)?.host() {
            return Found(text: raw, note: L("Copied link to \(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)"))
        }
        if Secret.looksLike(raw) { return Found(text: raw, secret: true, note: L("Copied. Hidden in case it’s a password")) }
        return Found(text: raw, note: L("Copied “\(short(raw, 40))”"))
    }

    /// WIFI:T:WPA;S:이름;P:비밀번호;; 에서 값을 꺼낸다. \\ 뒤의 글자는 그대로 쓴다.
    private static func fields(_ s: String) -> [String: String] {
        var out: [String: String] = [:], key: String?, now = "", escaped = false
        for c in s {
            if escaped { now.append(c); escaped = false } else if c == "\\" { escaped = true } else if c == ":", key == nil { key = now.uppercased(); now = "" } else if c == ";" {
                if let k = key, out[k] == nil { out[k] = now }
                key = nil; now = ""
            } else { now.append(c) }
        }
        if let k = key, out[k] == nil { out[k] = now }
        return out
    }
}

enum TextReader {
    /// 한 줄과 그 자리. 자리는 이미지 크기를 1로 본 값이고 아래쪽이 0이다.
    /// ends는 읽는 방향으로 왼쪽 위, 오른쪽 위, 오른쪽 아래, 왼쪽 아래 모서리다. 기울거나 뒤집힌 글자의 방향을 여기서 안다.
    struct Line: Sendable, Codable { var text: String; let box: CGRect; var ends: [CGPoint]? = nil; var sure: Float? = nil }
    struct Result: Sendable { var text: String; var needsCheck: Bool; var lines: [Line] = [] }

    /// 한글용으로 읽으면 영어를 자주 틀리고(I'll → III), 영어용은 한글을 못 읽는다.
    /// 그래서 한글이 있는 줄은 한글용, 나머지는 영어용 결과를 쓴다. 영어용은 유럽 말과 러시아어도 잘 읽는다.
    /// 중국어와 일본어는 중국어용이 둘 다 잘 읽어서, 한자나 가나가 있는 줄에만 그 결과를 쓴다.
    /// 코드나 주소는 낱말에 맞춰 고쳐 읽으면 오히려 틀리므로, 고치지 않은 결과를 쓴다.
    /// screen: 같은 자리의 앱이 알려 준 진짜 글자. 있으면 줄마다 대조해서 진짜 글자로 바꾼다.
    static func read(_ data: Data, screen: ScreenText? = nil) throws -> Result {
        func request(_ languages: [String], corrected: Bool) -> VNRecognizeTextRequest {
            let r = VNRecognizeTextRequest()
            r.recognitionLevel = .accurate
            r.recognitionLanguages = languages
            r.usesLanguageCorrection = corrected
            return r
        }
        func lines(_ r: VNRecognizeTextRequest) -> [Line] {
            (r.results ?? []).compactMap { o in o.topCandidates(1).first.map { Line(text: $0.string, box: o.boundingBox, ends: [o.topLeft, o.topRight, o.bottomRight, o.bottomLeft], sure: $0.confidence) } }
        }
        let korean = request(["ko-KR", "en-US"], corrected: true)
        let english = request(["en-US"], corrected: true), plain = request(["en-US"], corrected: false)
        let chinese = request(["zh-Hans", "en-US"], corrected: true)
        try VNImageRequestHandler(data: data).perform([korean, english, plain, chinese])
        let raw = lines(plain)
        let latin = lines(english).map { line -> Line in
            let twins = raw.filter { same($0.box, line.box) }
            guard twins.count == 1, Glyphs.looksLikeCode(line.text) || Glyphs.looksLikeCode(twins[0].text) else { return line }
            return Line(text: twins[0].text, box: line.box, ends: line.ends)
        }
        var check = false
        let out = merge(lines(korean), latin, lines(chinese)).map { line -> Line in
            let text = Glyphs.tidy(line.text)
            if let real = screen?.match(text) { return Line(text: real, box: line.box, ends: line.ends) }
            if Glyphs.looksLikeCode(text) { check = true }   // 확인하지 못한 코드나 주소
            return Line(text: text, box: line.box, ends: line.ends)
        }
        return Result(text: out.map(\.text).joined(separator: "\n"), needsCheck: check, lines: out)
    }

    /// 새로 깐 앱은 처음 읽을 때 준비에 20초쯤 걸린다. 앱을 처음 켤 때 뒤에서 한 번 읽어 미리 끝내 둔다.
    static func warmUp() {
        let made = (try? FileManager.default.attributesOfItem(atPath: Bundle.main.executablePath ?? ""))?[.modificationDate] as? Date
        let stamp = made?.timeIntervalSince1970 ?? 0
        guard UserDefaults.standard.double(forKey: "warmedUp") != stamp else { return }
        Task.detached(priority: .utility) {
            guard let c = CGContext(data: nil, width: 400, height: 80, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 400, height: 80))
            let text = NSAttributedString(string: "Hello 안녕하세요", attributes: [.font: NSFont.systemFont(ofSize: 32)])
            c.textPosition = CGPoint(x: 20, y: 28)
            CTLineDraw(CTLineCreateWithAttributedString(text), c)
            guard let image = c.makeImage(), let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
                  let read = try? TextReader.read(data), !read.text.isEmpty else { return }
            UserDefaults.standard.set(stamp, forKey: "warmedUp")
        }
    }

    private static func merge(_ korean: [Line], _ english: [Line], _ chinese: [Line]) -> [Line] {
        let (hangul, han) = settle(korean.filter { hasHangul($0.text) }, chinese)
        guard !han.isEmpty else { return merge(korean, english) }
        // 한자나 가나가 있는 화면: 줄 순서는 중국어용을 따르고, 자리마다 맞는 결과로 바꿔 넣는다.
        let east = hangul + han
        var rest = east + english.filter { e in !east.contains { same($0.box, e.box) } }, out: [Line] = []
        for line in chinese {
            let better = rest.filter { same($0.box, line.box) }
            out += better
            rest.removeAll { e in better.contains { $0.box == e.box } }
        }
        for line in rest where line.text.contains(where: { !$0.isWhitespace }) {
            out.insert(line, at: out.firstIndex { $0.box.midY < line.box.midY - line.box.height / 2 } ?? out.count)
        }
        return out
    }
    /// 같은 자리를 한글로도 한자로도 읽었을 때 한쪽만 남긴다. 확실한 한글이 먼저고, 그다음은 화면 전체가 어느 말인지로 정한다.
    private static func settle(_ hangul: [Line], _ chinese: [Line]) -> ([Line], [Line]) {
        func sum(_ l: [Line], _ n: (String) -> Int) -> Int { l.filter { $0.sure ?? 0 >= 0.9 }.reduce(0) { $0 + n($1.text) } }
        let k = sum(hangul, hangulCount), c = sum(chinese, hanCount)
        var han = chinese.filter { hanCount($0.text) >= (c >= 4 && c > k ? 1 : 2) }
        var lost: [CGRect] = []
        han.removeAll { h in
            let rivals = hangul.filter { same($0.box, h.box) }
            guard !rivals.isEmpty else { return k > c && h.sure ?? 0 < 0.5 }   // 한글 화면의 그림을 한자로 잘못 본 것
            let korean = rivals.contains { $0.sure ?? 0 >= 0.9 } || (k != c ? k > c : rivals.reduce(0) { $0 + hangulCount($1.text) } >= hanCount(h.text))
            if !korean { lost += rivals.map(\.box) }
            return korean
        }
        return (hangul.filter { !lost.contains($0.box) }, han)
    }
    private static func hangulCount(_ s: String) -> Int { s.unicodeScalars.filter { (0xAC00...0xD7A3).contains($0.value) }.count }
    private static func hanCount(_ s: String) -> Int { s.unicodeScalars.filter(Glyphs.isHan).count }

    private static func merge(_ korean: [Line], _ english: [Line]) -> [Line] {
        let hangul = korean.filter { hasHangul($0.text) }
        // 한글 줄과 겹치는 영어용 결과는 한글을 엉뚱하게 읽은 것이라 버린다.
        var rest = english.filter { e in !hangul.contains { same($0.box, e.box) } }
        var out: [Line] = [], used: [CGRect] = []
        for line in korean {
            if hasHangul(line.text) { out.append(line); continue }
            let better = rest.filter { same($0.box, line.box) }
            if !better.isEmpty {
                out += better; used += better.map(\.box)
                rest.removeAll { e in better.contains { $0.box == e.box } }
            } else if !used.contains(where: { same($0, line.box) }) { out.append(line) }
        }
        return out
    }

    private static func hasHangul(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) || (0x3131...0x318E).contains($0.value) }
    }

    /// 같은 자리의 글인지: 작은 쪽 넓이의 40% 넘게 겹치면 같은 줄로 본다.
    private static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        let c = a.intersection(b), least = min(a.width * a.height, b.width * b.height)
        return !c.isNull && least > 0 && c.width * c.height > least * 0.4
    }
}

// MARK: - 헷갈리는 글자

enum Glyphs {
    /// 키릴 문자처럼 모양만 같은 글자와, 비슷한 부호를 원래 쓰려던 글자로 돌린다.
    private static let lookalikes: [Character: Character] = Dictionary(uniqueKeysWithValues: zip(
        "АВЕКМНОРСТХІЅЈаеорсухіѕј‹›", "ABEKMHOPCTXISJaeopcyxisj<>"))

    /// 한자와 가나.
    static func isHan(_ u: Unicode.Scalar) -> Bool { (0x3400...0x9FFF).contains(u.value) || (0x3041...0x30FF).contains(u.value) && u.value != 0x30FB }

    /// 러시아어 줄인지: 라틴 글자와 헷갈릴 수 없는 키릴 글자가 셋 넘게 있다.
    private static func cyrillic(_ s: String) -> Bool { s.filter { isCyrillic($0) && lookalikes[$0] == nil }.count >= 3 }
    private static func isCyrillic(_ c: Character) -> Bool { c.unicodeScalars.contains { (0x400...0x4FF).contains($0.value) } }

    static func tidy(_ line: String) -> String {
        // 러시아어 줄에서는 키릴 글자로만 된 낱말을 그대로 둔다.
        let russian = cyrillic(line)
        var s = line.split(separator: " ", omittingEmptySubsequences: false).map { w in
            let letters = w.filter(\.isLetter)
            return russian && !letters.isEmpty && letters.allSatisfy(isCyrillic) && !w.contains(where: \.isNumber) ? String(w) : String(w.map { lookalikes[$0] ?? $0 })
        }.joined(separator: " ")
        s = s.replacingOccurrences(of: "：//", with: "://")
        // 주소 한가운데에 끼어든 빈칸
        s = s.replacingOccurrences(of: #"(https?://) (?=\S)"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(https?://\S+) (?=[?&=#]\S)"#, with: "$1", options: .regularExpression)
        // @types/node를 Qtypes/node로 읽는다.
        s = s.replacingOccurrences(of: #"(^| )Q(?=[a-z][a-z0-9-]*/[a-z])"#, with: "$1@", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\bO(?=\.\.[.<])"#, with: "0", options: .regularExpression)
        // 커밋 번호처럼 16진수뿐인 자리에는 l과 O가 올 수 없다.
        return s.components(separatedBy: " ").map { word in
            let fixed = word.replacingOccurrences(of: "l", with: "1").replacingOccurrences(of: "O", with: "0")
            guard fixed != word, fixed.range(of: #"^(0x|#)?([0-9a-f]{7,}|[0-9A-F]{7,})$"#, options: .regularExpression) != nil
                    || (word.hasPrefix("#") && fixed.range(of: #"^#[0-9A-Fa-f]{6}$"#, options: .regularExpression) != nil),
                  word.filter(\.isNumber).count >= 2 else { return word }
            return fixed
        }.joined(separator: " ")
    }

    static func looksLikeCode(_ s: String) -> Bool { s.split(separator: " ").contains { codeWord($0) } }

    private static func codeWord(_ w: Substring) -> Bool {
        if w.contains(where: { "/\\_@={}[]<>|#$;`~".contains($0) }) || w.contains("()") { return true }
        let ascii = w.filter { $0.isASCII }
        guard ascii.contains(where: \.isNumber), ascii.contains(where: \.isLetter) else { return false }
        // 3pm, 10th, 5GB처럼 흔한 말은 뺀다.
        return String(ascii).range(of: #"^\W*[0-9.,:]+(st|nd|rd|th|am|pm|AM|PM|[KMGT]B|kg|km|cm|mm|ms|s|x|%)?\W*$"#, options: .regularExpression) == nil
    }

    /// 모양이 비슷한 글자끼리 한 글자로 모은다.
    static func fold(_ c: UInt32) -> UInt32 { c < 128 ? table[Int(c)] : (wide[c] ?? c) }
    private static let table: [UInt32] = {
        var t = (0..<128).map { UInt32($0) }
        for group in ["l1I|!i", "0OoQD", "cC", "sS5", "vV", "wW", "xX", "zZ2", "kK", "pP", "uU", "B8", "g9q", "G6", "({[<", ")}]>", "'`\"", "-_~", ".,", ":;"] {
            let u = group.unicodeScalars.map(\.value)
            for c in u { t[Int(c)] = u[0] }
        }
        return t
    }()
    private static let wide: [UInt32: UInt32] = {
        var t: [UInt32: UInt32] = [:]
        for (from, to) in zip("‘’“”–—·•…→".unicodeScalars, "''''--...-".unicodeScalars) { t[from.value] = to.value }
        return t
    }()
}

// MARK: - 화면의 진짜 글자

/// 앱이 손쉬운 사용으로 알려 주는 글자. 저장하지 않고 한 번 대조한 뒤 버린다.
struct ScreenText: Sendable {
    private var chars: [UInt32] = [], folded: [UInt32] = []
    private var gap: [UInt8] = []      // 앞 글자와의 사이. 0 붙음, 1 빈칸, 2 줄바꿈이나 다른 칸
    private var places: [UInt64: [Int32]] = [:]   // 이어진 세 글자가 나오는 자리
    static let limit = 120_000

    init(_ pieces: [String]) {
        load(pieces)
        if folded.count > 2 { for p in 0..<(folded.count - 2) { places[Self.key(folded, p), default: []].append(Int32(p)) } }
    }
    private static func key(_ a: [UInt32], _ p: Int) -> UInt64 { UInt64(a[p]) << 42 | UInt64(a[p + 1]) << 21 | UInt64(a[p + 2]) }

    /// 줄과 닮은 데가 많은 구간만 고른다. 글이 많은 화면을 전부 맞춰 보면 느리다.
    private func regions(_ f: [UInt32]) -> [Range<Int>] {
        let n = f.count, m = folded.count
        var votes = [Int](repeating: 0, count: m / n + 3)
        for i in 0..<(n - 2) { for p in places[Self.key(f, i)] ?? [] { votes[max(0, Int(p) - i) / n] += 1 } }
        let need = max(1, (n - 2) * 3 / 10)
        // Kept as small typed steps: one chained expression is too slow to type-check on older compilers.
        let pairs: [Int] = (0..<(votes.count - 1)).map { (i: Int) -> Int in votes[i] + votes[i + 1] }
        let enough: [Int] = pairs.indices.filter { (i: Int) -> Bool in pairs[i] >= need }
        let good = enough.sorted { (a: Int, b: Int) -> Bool in pairs[a] > pairs[b] }.prefix(8)
        return good.compactMap { b in
            let a = max(0, b * n - n / 2), z = min(m, (b + 3) * n + n / 2)
            return a < z ? a..<z : nil
        }
    }

    private mutating func load(_ pieces: [String]) {
        for piece in pieces {
            var g: UInt8 = 2
            for u in piece.precomposedStringWithCanonicalMapping.unicodeScalars {
                if u.properties.isWhitespace { g = max(g, u.properties.generalCategory == .spaceSeparator || u == "\t" ? 1 : 2); continue }
                if u.properties.isDefaultIgnorableCodePoint { continue }
                guard chars.count < Self.limit else { return }
                chars.append(u.value); folded.append(Glyphs.fold(u.value)); gap.append(g); g = 0
            }
        }
    }

    private static let never = 10_000
    private static func isDigit(_ c: UInt32) -> Bool { c >= 48 && c <= 57 }
    private static func isWord(_ c: UInt32) -> Bool { Unicode.Scalar(c)?.properties.isAlphabetic ?? false }

    /// 읽은 글자 a를 진짜 글자 b로 바꾸는 값. 숫자를 다른 숫자로 바꾸는 일은 절대 없다.
    private static func swap(_ a: UInt32, _ b: UInt32, _ fa: UInt32, _ fb: UInt32) -> Int {
        if a == b { return 0 }
        if isDigit(a) && isDigit(b) { return never }
        if fa == fb { return 1 }
        if (a == 93 && fb == 108) || (a == 81 && b == 64) || (a == 101 && b == 64) { return 1 }   // ]→l, Q→@, e→@
        return isDigit(a) || isDigit(b) ? never : 4
    }
    private static func skip(_ c: UInt32) -> Int { isDigit(c) ? never : isWord(c) ? 4 : 3 }

    /// 읽은 줄과 같은 글이 화면에 있으면 진짜 글자를 돌려준다. 확실하지 않으면 nil.
    func match(_ line: String) -> String? {
        var read: [UInt32] = [], space: [Bool] = [], s = false
        for u in line.precomposedStringWithCanonicalMapping.unicodeScalars {
            if u.properties.isWhitespace { s = true; continue }
            read.append(u.value); space.append(s); s = false
        }
        let n = read.count, m = chars.count
        guard n >= 4, n <= 1000, m > 0 else { return nil }
        let f = read.map(Glyphs.fold), drop = read.map(Self.skip), limit = max(1, n * 3 / 10)   // 짧은 줄은 거의 같아야 한다

        // 1. 화면 글자 어디에서 끝나는 토막이 가장 비슷한지
        var fresh = [Int](repeating: 0, count: n + 1)
        for i in 0..<n { fresh[i + 1] = min(Self.never, fresh[i] + drop[i]) }
        var best = limit + 1, end = -1
        for region in regions(f) {
        var col = fresh
        chars.withUnsafeBufferPointer { c in folded.withUnsafeBufferPointer { fc in read.withUnsafeBufferPointer { r in f.withUnsafeBufferPointer { fr in
            drop.withUnsafeBufferPointer { d in col.withUnsafeMutableBufferPointer { col in
                for j in region {
                    var diagonal = 0
                    let add = Self.skip(c[j])
                    for i in 0..<n {
                        let up = col[i + 1]
                        let cost = r[i] == c[j] ? 0 : Self.swap(r[i], c[j], fr[i], fc[j])
                        col[i + 1] = min(diagonal + cost, up + add, col[i] + d[i], Self.never)
                        diagonal = up
                    }
                    if col[n] < best { best = col[n]; end = j + 1 }
                }
            } } } } } }
        }
        guard end > 0 else { return nil }

        // 2. 그 토막을 한 글자씩 짝지어 빈칸을 되살린다.
        let from = max(0, end - 2 * n), w = end - from
        var t = [[Int]](repeating: [Int](repeating: 0, count: w + 1), count: n + 1)
        for i in 1...n {
            t[i][0] = min(Self.never, t[i - 1][0] + drop[i - 1])
            for j in 1...w {
                let k = from + j - 1
                t[i][j] = min(t[i - 1][j - 1] + Self.swap(read[i - 1], chars[k], f[i - 1], folded[k]), t[i][j - 1] + Self.skip(chars[k]), t[i - 1][j] + drop[i - 1], Self.never)
            }
        }
        var i = n, j = w, spaced = Set<Int>()
        while i > 0 {
            if j > 0, t[i][j] == t[i - 1][j - 1] + Self.swap(read[i - 1], chars[from + j - 1], f[i - 1], folded[from + j - 1]) {
                if space[i - 1] { spaced.insert(from + j - 1) }
                i -= 1; j -= 1
            } else if j > 0, t[i][j] == t[i][j - 1] + Self.skip(chars[from + j - 1]) { j -= 1 }
            else { i -= 1 }
        }
        let start = from + j
        guard start < end else { return nil }

        // 3. 모양만 비슷한 다른 글이 화면에 또 있으면(l0과 10 등) 어느 쪽인지 알 수 없다.
        let len = end - start
        if m >= len {
            for p in 0...(m - len) where p != start && folded[p] == folded[start] {
                var k = 0, differs = false
                while k < len, folded[p + k] == folded[start + k] { if chars[p + k] != chars[start + k] { differs = true }; k += 1 }
                if k == len && differs { return nil }
            }
        }
        // 줄 끝의 괄호나 쉼표 한두 개는 그림에서 자주 빠진다.
        var stop = end
        while stop < m, stop < end + 3, gap[stop] != 2, !Self.isWord(chars[stop]), !Self.isDigit(chars[stop]) { stop += 1 }
        if stop < m, gap[stop] != 2 { stop = end }
        var out = String.UnicodeScalarView()
        for k in start..<stop {
            if k > start, gap[k] == 1 || (gap[k] == 2 && spaced.contains(k)) { out.append(" ") }
            if let u = Unicode.Scalar(chars[k]) { out.append(u) }
        }
        return String(out)
    }

    /// 방금 고른 자리에 있는 창에서 글자를 모은다. corner는 선택을 끝낸 마우스 자리(고른 네모의 한 모서리).
    static func collect(corner: CGPoint, size: CGSize, seconds: Double = 0.8) -> ScreenText? {
        guard AXIsProcessTrusted() else { return nil }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.3)
        var windows: [AXUIElement] = []
        for (x, y) in [(0.0, 0.0), (-0.5, -0.5), (0.5, -0.5), (-0.5, 0.5), (0.5, 0.5)] {
            var hit: AXUIElement?
            guard AXUIElementCopyElementAtPosition(system, Float(corner.x + x * size.width), Float(corner.y + y * size.height), &hit) == .success, let hit else { continue }
            var w: CFTypeRef?
            let ok = AXUIElementCopyAttributeValue(hit, kAXWindowAttribute as CFString, &w) == .success && w.map { CFGetTypeID($0) == AXUIElementGetTypeID() } == true
            let top = ok ? (w as! AXUIElement) : hit
            if !windows.contains(where: { CFEqual($0, top) }) { windows.append(top) }
        }
        let area = CGRect(x: corner.x - size.width, y: corner.y - size.height, width: size.width * 2, height: size.height * 2)
        return collect(windows, area: area, seconds: seconds)
    }

    static func collect(_ roots: [AXUIElement], area: CGRect, seconds: Double) -> ScreenText? {
        let deadline = Date().addingTimeInterval(seconds)
        let names = [kAXRoleAttribute, kAXSubroleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXChildrenAttribute] as CFArray
        var pieces: [String] = [], total = 0, stack = Array(roots.reversed())
        while let e = stack.popLast(), Date() < deadline, total < limit {
            AXUIElementSetMessagingTimeout(e, 0.3)
            var got: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(e, names, AXCopyMultipleAttributeOptions(), &got) == .success,
                  let v = got as? [AnyObject], v.count == 8 else { continue }
            if v[1] as? String == kAXSecureTextFieldSubrole { continue }
            var origin = CGPoint.zero, size = CGSize.zero
            if CFGetTypeID(v[2]) == AXValueGetTypeID(), AXValueGetValue(v[2] as! AXValue, .cgPoint, &origin),
               CFGetTypeID(v[3]) == AXValueGetTypeID(), AXValueGetValue(v[3] as! AXValue, .cgSize, &size),
               size.width > 0, size.height > 0, !area.intersects(CGRect(origin: origin, size: size)) { continue }
            for s in [text(of: e, value: v[4]), v[5] as? String, v[6] as? String] {
                if let s, !s.isEmpty { pieces.append(s); total += s.utf16.count }
            }
            if let children = v[7] as? [AXUIElement] { stack += children.reversed() }
        }
        return pieces.isEmpty ? nil : ScreenText(pieces)
    }

    /// 긴 글(편집기, 터미널)은 지금 보이는 부분만 가져온다.
    private static func text(of e: AXUIElement, value: AnyObject) -> String? {
        guard let s = value as? String else { return nil }
        guard s.utf16.count > 5000 else { return s }
        var r: CFTypeRef?, range = CFRange()
        guard AXUIElementCopyAttributeValue(e, kAXVisibleCharacterRangeAttribute as CFString, &r) == .success, let r,
              CFGetTypeID(r) == AXValueGetTypeID(), AXValueGetValue(r as! AXValue, .cfRange, &range), range.length > 0 else { return String(s.suffix(30_000)) }
        let ns = s as NSString, from = max(0, min(ns.length, range.location - 1000)), to = min(ns.length, range.location + range.length + 1000)
        return to > from ? ns.substring(with: NSRange(location: from, length: to - from)) : nil
    }
}
