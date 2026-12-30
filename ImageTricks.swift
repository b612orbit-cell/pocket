import AppKit
import ImageIO
import UniformTypeIdentifiers
import Vision

/// 복사한 이미지를 고쳐 새로 만든다. 원본은 건드리지 않고, 전부 이 맥 안에서 한다.
enum ImageTricks {
    /// 덮개 모양. 둘 다 한 가지 색뿐이라 글자에 대해 알려 주는 것이 없다.
    enum Style: String { case solid, bar }
    enum Covered { case done(Data, text: String), nothing, failed }

    /// 비밀번호처럼 보이는 자리와 QR을 덮은 사본. 덮은 뒤 다시 읽어 보고, 아직 보이면 만들지 않은 것으로 친다.
    static func cover(_ data: Data, style: Style = .solid) -> Covered {
        guard let image = upright(data) else { return .failed }
        // 글자에 딱 맞춰 덮어 보고, 조금이라도 남으면 넉넉하게, 그래도 남으면 그 줄을 통째로 덮는다.
        for reach in [Reach.snug, .loose] {
            let made = cover(image, style, reach)
            if case .failed = made { continue }
            return made
        }
        return cover(image, style, .line)
    }
    private enum Reach { case snug, loose, line }
    private static func cover(_ original: CGImage, _ style: Style, _ reach: Reach) -> Covered {
        var image = original, patches: [Patch] = [], hidden: Set<String> = [], open: String?
        for _ in 0..<4 {
            guard let png = png(image), let read = try? TextReader.read(png) else { return .failed }
            if patches.contains(where: { $0.leaks(read.lines) }) || leaks(hidden, read.lines, open: open ?? "") { return .failed }
            let spots = spots(read.lines), codes = codes(png)
            if open == nil {
                let covered = Set(spots.map(\.line.text))
                open = flat(read.lines.filter { !covered.contains($0.text) })
            }
            if spots.isEmpty, codes.isEmpty {
                guard !ImageSecret.likely(read.lines) else { return .failed }
                if patches.isEmpty { return .nothing }
                return .done(png, text: read.text)
            }
            guard let pixels = Pixels(image) else { return .failed }
            // 덮개 길이의 단위는 비밀번호 줄이 아닌 다른 줄들의 글자 크기로 정한다.
            let taken = Set(spots.map { $0.line.box.midY }), size = CGSize(width: image.width, height: image.height), others = read.lines.filter { !taken.contains($0.box.midY) }.map { Slant($0, size).tall }.sorted()
            let normal = others.isEmpty ? spots.map { Slant($0.line, size).tall }.max() ?? 1 : others[others.count / 2]
            // 이미지 너비를 2, 4, 8…로 나눈 값만 써서, 읽을 때의 작은 오차로 길이가 달라지지 않게 한다.
            let step = size.width / pow(2, max((log2(size.width / (normal * 9))).rounded(.down), 0))
            var new = codes.map { patch(code: $0, pixels) }
            for s in spots {
                // 기운 줄은 그 줄이 수평이 되게 돌려 놓고 자리를 찾은 뒤, 덮개를 다시 그만큼 돌려 덮는다.
                let slant = Slant(s.line, size)
                var p: Patch
                if slant.turned {
                    guard let (part, place) = straighten(image, slant, room: step), let level = Pixels(part) else { return .failed }
                    p = patch(s, slant.moved(place), level, step: step, reach); p.place = place
                } else { p = patch(s, slant, pixels, step: step, reach) }
                p.size = size
                // 코드의 줄 번호처럼 왼쪽에 따로 읽힌 글자는 원래 있던 것이라, 남아도 되는 글자로 센다.
                if let own = p.head { p.head = own + Patch.letters(p.left(read.lines).filter { $0.end <= p.rect.minX && $0.text != s.line.text }) }
                new.append(p)
            }
            guard let next = paint(image, new, style) else { return .failed }
            image = next; patches += new; hidden.formUnion(spots.flatMap(\.hidden))
        }
        return .failed
    }

    /// 덮을 줄. start번째 글자부터 줄 끝까지가 비밀이고, tail은 그 뒤에 붙은 보여도 되는 낱말 수다.
    struct Spot { let line: TextReader.Line; var start = 0, tail = 0; var hidden: [String] = [] }

    private static func piece(before start: Int, in text: String) -> (start: Int, text: String)? {
        let head = text.prefix(start)
        guard head.last?.isWhitespace == true, let word = head.split(whereSeparator: \.isWhitespace).last, let last = word.last, !":=,".contains(last) else { return nil }
        let first = word.startIndex == text.firstIndex { !$0.isWhitespace }, small = word.contains(where: \.isLowercase), digit = word.contains(where: \.isNumber)
        let plain = word.lowercased().filter(\.isLetter), known = ["wifi", "iphone", "ipad", "macos", "ios", "github"].contains(plain)
        let mixed = word.contains(where: \.isLetter) && digit || small && word.dropFirst().contains(where: \.isUppercase)
        let marks = word.contains { "#$!?@%^&*_~+".contains($0) }
        guard word.allSatisfy(\.isASCII), !known, mixed || !first && (digit || marks) else { return nil }
        return (text.distance(from: text.startIndex, to: word.startIndex), String(word))
    }
    static func spots(_ lines: [TextReader.Line]) -> [Spot] {
        if ImageSecret.seedPhrase(lines) {
            return lines.filter { l in l.text.split(whereSeparator: \.isWhitespace).allSatisfy { p in p.allSatisfy { $0.isNumber || ".):#".contains($0) || $0.isASCII && $0.isLowercase } } }.map { Spot(line: $0) }
        }
        let all = ImageSecret.candidates(lines), scores = all.map { ImageSecret.score($0.features) }
        // 확실한 것이 하나라도 있으면 조금 덜 확실한 것까지 덮는다.
        guard scores.contains(where: { $0 >= SecretTrees.threshold }) else { return [] }
        let hits = Set(zip(all, scores).filter { $0.1 >= SecretTrees.threshold / 2 }.map(\.0.text))
        var found: [Int: Spot] = [:]
        for c in all where hits.contains(c.text) {
            var s = found[c.line] ?? Spot(line: lines[c.line], start: c.start)
            s.start = min(s.start, c.start); s.hidden.append(c.text); found[c.line] = s
        }
        return found.values.map { s in
            var s = s
            // 읽을 때 비밀번호가 둘로 쪼개지기도 한다. 바로 앞 낱말도 비밀번호 조각처럼 생겼으면 같이 덮는다.
            while let piece = piece(before: s.start, in: s.line.text) { s.start = piece.start; s.hidden.append(piece.text + (s.hidden.first ?? "")) }
            // 뒤에 붙은 "입니다."처럼 한글과 부호뿐인 낱말은 남겨 둔다.
            let words = s.line.text.dropFirst(s.start).split(whereSeparator: \.isWhitespace)
            s.tail = words.dropFirst().reversed().prefix { w in
                w.contains { !$0.isASCII } && w.allSatisfy { ("가"..."힣").contains($0) || ".,!?)".contains($0) } && !s.hidden.contains { $0.contains(w) }
            }.count
            return s
        }
    }
    private static func codes(_ data: Data) -> [CGRect] {
        let r = VNDetectBarcodesRequest()
        try? VNImageRequestHandler(data: data).perform([r])
        return (r.results ?? []).map(\.boundingBox)
    }

    /// 숨긴 말이 네 글자라도 다시 읽히는지.
    private static func flat(_ lines: [TextReader.Line]) -> String { lines.map { $0.text.lowercased().filter { !$0.isWhitespace } }.joined(separator: "\n") }
    /// open은 처음부터 가릴 것이 없던 줄들이다. 아이디와 비밀번호에 우연히 같은 네 글자가 있으면, 그 줄에 있던 횟수까지는 샌 것으로 치지 않는다.
    /// 여섯 글자 넘게 겹치면 비밀번호가 거기에도 적힌 것일 수 있어 봐주지 않는다.
    private static func leaks(_ hidden: Set<String>, _ lines: [TextReader.Line], open: String) -> Bool {
        let seen = flat(lines)
        return hidden.contains { h in
            let c = Array(h.lowercased().filter { !$0.isWhitespace })
            guard c.count >= 4 else { return false }
            func parts(_ n: Int) -> [String] { c.count < n ? [] : (0...(c.count - n)).map { String(c[$0..<($0 + n)]) } }
            let chance = c.count >= 8 && !parts(6).contains { open.contains($0) }
            return parts(4).contains { seen.contains($0) && (!chance || seen.components(separatedBy: $0).count > open.components(separatedBy: $0).count) }
        }
    }

    // MARK: 기운 줄

    /// 줄의 진짜 방향과 크기. 픽셀이고 위쪽이 0이다.
    struct Slant {
        var box: CGRect, tall: CGFloat, angle: CGFloat, from: CGPoint, to: CGPoint
        /// 이보다 덜 기운 것은 읽을 때 생기는 오차로 보고 수평으로 친다.
        var turned: Bool { abs(angle) > 1.5 * .pi / 180 }

        init(_ l: TextReader.Line, _ size: CGSize) {
            box = CGRect(x: l.box.minX * size.width, y: (1 - l.box.maxY) * size.height, width: l.box.width * size.width, height: l.box.height * size.height)
            tall = box.height; angle = 0; from = CGPoint(x: box.minX, y: box.midY); to = CGPoint(x: box.maxX, y: box.midY)
            guard let e = l.ends, e.count == 4 else { return }
            let p = e.map { CGPoint(x: $0.x * size.width, y: (1 - $0.y) * size.height) }
            let a = CGPoint(x: (p[0].x + p[3].x) / 2, y: (p[0].y + p[3].y) / 2), b = CGPoint(x: (p[1].x + p[2].x) / 2, y: (p[1].y + p[2].y) / 2)
            angle = atan2(b.y - a.y, b.x - a.x)
            guard turned else { angle = 0; return }
            from = a; to = b
            // 글자 높이는 줄에 수직인 길이로 잰다. 양쪽이 다르면 큰 쪽을 쓴다.
            func off(_ q: CGPoint, _ o: CGPoint) -> CGFloat { abs(-(q.x - o.x) * sin(angle) + (q.y - o.y) * cos(angle)) }
            tall = max(off(p[0], p[3]), off(p[1], p[2]), 1)
        }
        /// 바로 세운 그림 안에서의 자리.
        func moved(_ back: CGAffineTransform) -> Slant {
            var s = self; let t = back.inverted()
            s.from = from.applying(t); s.to = to.applying(t); s.angle = 0
            s.box = CGRect(x: s.from.x, y: min(s.from.y, s.to.y) - tall / 2, width: max(s.to.x - s.from.x, 1), height: tall)
            return s
        }
    }
    /// 그 줄만 수평으로 돌려 잘라 낸 그림과, 거기서 원래 자리로 돌아가는 변환.
    private static func straighten(_ image: CGImage, _ s: Slant, room: CGFloat) -> (CGImage, CGAffineTransform)? {
        let long = hypot(s.to.x - s.from.x, s.to.y - s.from.y), side = s.tall * 2, w = min(long + side * 2 + room, 12000), h = s.tall * 4
        guard w >= 1, h >= 1, let c = CGContext(data: nil, width: Int(w.rounded(.up)), height: Int(h.rounded(.up)), bitsPerComponent: 8, bytesPerRow: 0,
                                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let back = CGAffineTransform(translationX: s.from.x, y: s.from.y).rotated(by: s.angle).translatedBy(x: -side, y: -h / 2)
        c.interpolationQuality = .high
        c.translateBy(x: 0, y: CGFloat(c.height)); c.scaleBy(x: 1, y: -1); c.concatenate(back.inverted())
        c.translateBy(x: 0, y: CGFloat(image.height)); c.scaleBy(x: 1, y: -1)
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return c.makeImage().map { ($0, back) }
    }

    // MARK: 덮개

    /// 덮개 하나. 자리는 픽셀이고 위쪽이 0이다.
    private struct Patch {
        var rect: CGRect
        /// 글자가 실제로 있는 자리. 둥근 모서리와 상관없이 여기는 반드시 덮는다.
        var ink: CGRect
        var fill: SIMD3<Float>, bar: SIMD3<Float>
        var code = false
        /// 덮개 왼쪽에 남아야 하는 글자 수와, 이미지 크기.
        var head: Int?, size = CGSize.zero
        /// 돌려 놓고 찾은 덮개를 원래 자리로 돌리는 변환.
        var place = CGAffineTransform.identity

        /// 덮개와 같은 줄에서, 덮개보다 왼쪽에서 시작하는 글.
        func left(_ lines: [TextReader.Line]) -> [(text: String, end: CGFloat)] {
            let t = place.inverted()
            return lines.compactMap { l in
                let s = Slant(l, size), a = s.from.applying(t), b = s.to.applying(t), y = (a.y + b.y) / 2
                return y > rect.minY && y < rect.maxY && min(a.x, b.x) < rect.minX ? (l.text, max(a.x, b.x)) : nil
            }
        }
        static func letters(_ found: [(text: String, end: CGFloat)]) -> Int { found.reduce(0) { $0 + $1.text.filter { $0.isLetter || $0.isNumber }.count } }
        func leaks(_ lines: [TextReader.Line]) -> Bool {
            guard let head else { return false }
            let left = left(lines)
            // 덮개 오른쪽까지 이어 읽은 줄은 어디까지가 앞말인지 알 수 없어, 네 글자 검사에 맡긴다.
            guard left.allSatisfy({ $0.end < rect.midX }) else { return false }
            return Self.letters(left) > head
        }
    }

    private static func patch(_ s: Spot, _ line: Slant, _ p: Pixels, step: CGFloat, _ reach: Reach) -> Patch {
        let box = line.box, tall = line.tall, snug = reach == .snug
        let look = p.look(box.insetBy(dx: -tall * 0.3, dy: 0)), text = s.line.text
        let ends = look.ends ?? (Int(box.minX), Int(box.maxX))
        var x0 = CGFloat(ends.0), x1 = CGFloat(ends.1), room = tall * 0.3, roomAfter = tall * 0.3, exact = false
        let gaps = look.words(text.split(whereSeparator: \.isWhitespace).count)
        if s.start > 0, reach != .line {
            let before = text.prefix(s.start), n = before.split(whereSeparator: \.isWhitespace).count
            if snug, let gaps, before.last?.isWhitespace == true, n > 0, n <= gaps.count {
                x0 = CGFloat(gaps[n - 1].upperBound); room = CGFloat(gaps[n - 1].count) * 0.45; exact = true
            } else if snug, let gaps, before.last?.isWhitespace == false, n > 0, n - 1 <= gaps.count {
                // KEY=값처럼 붙은 말: 그 낱말 안에서만 어림해 틀릴 폭을 줄인다.
                let from = n > 1 ? gaps[n - 2].upperBound : ends.0, to = n - 1 < gaps.count ? gaps[n - 1].lowerBound : ends.1
                let start = before.lastIndex(where: \.isWhitespace).map { before.index(after: $0) } ?? before.startIndex
                let word = String(text[start...].prefix { !$0.isWhitespace }), head = String(before[start...])
                (x0, room) = look.gap(at: from + Int(CGFloat(to - from) * share(head, of: word) + tall * 0.05))
            } else {
                x0 = box.minX + box.width * share(before.trimmingCharacters(in: .whitespaces), of: text); room = tall * 0.2
                if snug { (x0, room) = look.gap(at: Int(x0)) } else { x0 = CGFloat(look.blank(before: Int(x0 - tall * 0.5))) }
            }
        }
        if exact, let gaps, s.tail > 0, s.tail <= gaps.count {
            let g = gaps[gaps.count - s.tail]
            if CGFloat(g.lowerBound) > x0 { x1 = CGFloat(g.lowerBound); roomAfter = CGFloat(g.count) * 0.45 }
        }
        // 넉넉하게 덮을 때는 글자 상자보다 좁아지지 않게 한다.
        if !snug { x1 = max(x1, box.maxX) }
        if reach == .line { x0 = min(x0, box.minX) }
        let rows = p.rows(x0, x1, box, look, snug: snug)
        let ink = CGRect(x: x0, y: rows.ink.lowerBound, width: max(x1 - x0, 1), height: rows.ink.upperBound - rows.ink.lowerBound)
        let left = min(room, tall * 0.3)
        var rect = CGRect(x: x0 - left, y: rows.pad.lowerBound, width: ink.width + left + min(roomAfter, tall * 0.3), height: rows.pad.upperBound - rows.pad.lowerBound)
        // 덮개 길이로 비밀번호 길이를 짐작하지 못하게, 오른쪽 빈자리로 정해진 길이까지 늘린다.
        let want = rect.minX + (rect.width / step).rounded(.up) * step, free = p.free(after: rect, look) - tall * 0.3
        rect.size.width = max(rect.width, min(want, free) - rect.minX)
        return Patch(rect: rect, ink: ink, fill: look.paper + (look.pen - look.paper) * 0.2, bar: Self.bar(on: look.paper),
                     head: s.start > 0 && reach != .line ? text.prefix(s.start).filter { $0.isLetter || $0.isNumber }.count : nil)
    }
    private static func patch(code b: CGRect, _ p: Pixels) -> Patch {
        let w = CGFloat(p.width), h = CGFloat(p.height)
        let box = CGRect(x: b.minX * w, y: (1 - b.maxY) * h, width: b.width * w, height: b.height * h)
        let r = box.insetBy(dx: -max(box.width * 0.04, 4), dy: -max(box.height * 0.04, 4)), look = p.look(r)
        // 바코드는 검은 칸이 더 많을 수 있어, 밝은 쪽을 바탕으로 본다.
        let light = look.paper.sum() > look.pen.sum() ? look.paper : look.pen, dark = look.paper.sum() > look.pen.sum() ? look.pen : look.paper
        return Patch(rect: r, ink: r.insetBy(dx: 2, dy: 2).intersection(box), fill: light + (dark - light) * 0.14, bar: Self.bar(on: light), code: true)
    }
    /// 밝은 바탕에는 검정, 어두운 바탕에는 흰색.
    private static func bar(on paper: SIMD3<Float>) -> SIMD3<Float> { SIMD3(repeating: paper.sum() > 1.2 ? 0.07 : 0.96) }
    /// 앞말이 차지하는 너비. 글꼴마다 달라 두 가지로 어림해 더 왼쪽을 쓴다.
    private static func share(_ head: String, of all: String) -> CGFloat {
        func width(_ s: String) -> CGFloat { NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 20)]).size().width }
        return min(width(head) / max(width(all), 1), CGFloat(head.count) / CGFloat(max(all.count, 1)))
    }

    private static func paint(_ image: CGImage, _ patches: [Patch], _ style: Style) -> CGImage? {
        guard let c = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        c.translateBy(x: 0, y: CGFloat(image.height)); c.scaleBy(x: 1, y: -1)
        func color(_ v: SIMD3<Float>) -> CGColor { CGColor(srgbRed: CGFloat(v.x), green: CGFloat(v.y), blue: CGFloat(v.z), alpha: 1) }
        for p in patches {
            c.saveGState(); defer { c.restoreGState() }
            c.concatenate(p.place)
            // 흐리게 하면 되살릴 수 있으니 한 가지 색으로 완전히 덮는다. 색은 그 이미지의 바탕과 글자 색에서 고른다.
            c.setFillColor(color(style == .bar ? p.bar : p.fill))
            c.setShouldAntialias(false); c.fill(p.ink.integral); c.setShouldAntialias(true)
            let side = min(p.rect.width, p.rect.height), round = side * (p.code ? 0.08 : style == .bar ? 0.12 : 0.3)
            // 여백이 좁으면 모서리를 덜 둥글게 해서, 글자 자리가 모서리 밖으로 나오지 않게 한다.
            let px = max(min(p.ink.integral.minX - p.rect.minX, p.rect.maxX - p.ink.integral.maxX), 0), py = max(min(p.ink.integral.minY - p.rect.minY, p.rect.maxY - p.ink.integral.maxY), 0)
            let r = min(round, px + py + (2 * px * py).squareRoot() + 1)
            c.addPath(CGPath(roundedRect: p.rect, cornerWidth: r, cornerHeight: r, transform: nil)); c.fillPath()
        }
        return c.makeImage()
    }

    /// 글자 자리를 픽셀로 찾는다.
    private struct Pixels {
        let width: Int, height: Int
        private let data: [UInt8]

        init?(_ image: CGImage) {
            width = image.width; height = image.height
            var bytes = [UInt8](repeating: 255, count: width * height * 4)
            let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
                guard let c = CGContext(data: raw.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                let all = CGRect(x: 0, y: 0, width: image.width, height: image.height)
                // 투명한 곳은 흰 종이로 본다.
                c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(all); c.draw(image, in: all)
                return true
            }
            guard ok else { return nil }
            data = bytes
        }
        func at(_ x: Int, _ y: Int) -> SIMD3<Float> {
            let i = (y * width + x) * 4
            return SIMD3(Float(data[i]), Float(data[i + 1]), Float(data[i + 2])) / 255
        }
        func clamp(_ r: CGRect) -> (x: Range<Int>, y: Range<Int>) {
            let x = max(0, min(width - 1, Int(r.minX))), y = max(0, min(height - 1, Int(r.minY)))
            return (x..<max(x + 1, min(width, Int(r.maxX.rounded(.up)))), y..<max(y + 1, min(height, Int(r.maxY.rounded(.up)))))
        }

        /// 그 줄의 바탕색, 글자색, 글자가 있는 세로줄.
        struct Look {
            var paper = SIMD3<Float>(repeating: 1), pen = SIMD3<Float>(repeating: 0), from = 0
            var columns: [Bool] = []
            var ends: (Int, Int)? {
                guard let a = columns.firstIndex(of: true), let b = columns.lastIndex(of: true) else { return nil }
                return (from + a, from + b + 1)
            }
            func far(_ c: SIMD3<Float>) -> Float { let d = c - paper; return (d * d).sum().squareRoot() }
            func inked(_ c: SIMD3<Float>) -> Bool { let d = pen - paper; return far(c) > max((d * d).sum().squareRoot() * 0.25, 0.06) }

            /// 낱말 사이의 빈자리. 글자 사이보다 뚜렷하게 넓을 때만 믿는다.
            func words(_ count: Int) -> [Range<Int>]? {
                guard count > 0, let ends else { return nil }
                var runs: [Range<Int>] = [], start: Int?
                for x in ends.0..<ends.1 {
                    if columns[x - from] { if let s = start { runs.append(s..<x); start = nil } } else if start == nil { start = x }
                }
                let wide = runs.sorted { $0.count > $1.count }
                guard wide.count >= count - 1 else { return nil }
                let picked = wide.prefix(count - 1)
                if let least = picked.last, wide.count > count - 1, Float(least.count) < Float(wide[count - 1].count) * 1.3 { return nil }
                return picked.sorted { $0.lowerBound < $1.lowerBound }
            }
            /// 그 자리나 그 왼쪽의 가장 가까운 빈 세로줄.
            func blank(before x: Int) -> Int {
                var k = min(max(x - from, 0), columns.count - 1)
                while k > 0, columns[k] { k -= 1 }
                return from + k
            }
            /// 그 빈자리의 오른쪽 끝(거기부터 덮는다)과, 앞 글자에 닿지 않는 여백.
            func gap(at x: Int) -> (CGFloat, CGFloat) {
                let k = blank(before: x) - from; var a = k, b = k
                guard !columns[k] else { return (CGFloat(from + k), 0) }
                while a > 0, !columns[a - 1] { a -= 1 }
                while b < columns.count - 1, !columns[b + 1] { b += 1 }
                return (CGFloat(from + b + 1), CGFloat(b + 1 - a) * 0.5)
            }
        }
        func look(_ r: CGRect) -> Look {
            let (xs, ys) = clamp(r)
            var look = Look(), counts: [Int: Int] = [:]
            look.from = xs.lowerBound
            // 가장 많은 색이 바탕이고, 거기서 가장 먼 쪽이 글자다.
            for y in ys { for x in xs { let c = at(x, y) * 15; counts[Int(c.x.rounded()) << 8 | Int(c.y.rounded()) << 4 | Int(c.z.rounded()), default: 0] += 1 } }
            let top = counts.max { $0.value < $1.value }!.key
            var sum = SIMD3<Float>(repeating: 0), n: Float = 0
            for y in ys { for x in xs { let c = at(x, y), q = c * 15; if Int(q.x.rounded()) << 8 | Int(q.y.rounded()) << 4 | Int(q.z.rounded()) == top { sum += c; n += 1 } } }
            look.paper = sum / max(n, 1)
            var far: Float = -1
            for y in ys { for x in xs { let c = at(x, y), d = look.far(c); if d > far { far = d; look.pen = c } } }
            look.columns = xs.map { x in ys.contains { look.inked(at(x, $0)) } }
            return look
        }

        /// 덮개 오른쪽에서 다음 글자나 선, 이미지 끝이 나오는 자리.
        func free(after r: CGRect, _ look: Look) -> CGFloat {
            let ys = clamp(r).y; var x = max(Int(r.maxX.rounded(.up)), 0)
            while x < width, !ys.contains(where: { look.inked(at(x, $0)) }) { x += 1 }
            return CGFloat(x)
        }
        /// 글자의 위아래 끝과, 옆줄에 닿지 않는 덮개의 위아래 끝.
        func rows(_ x0: CGFloat, _ x1: CGFloat, _ box: CGRect, _ look: Look, snug: Bool) -> (ink: Range<CGFloat>, pad: Range<CGFloat>) {
            let tall = box.height, (xs, ys) = clamp(CGRect(x: x0, y: box.minY - tall * 0.45, width: max(x1 - x0, 1), height: tall * 1.9))
            let wide = (box.minY - tall * 0.12)..<(box.maxY + tall * 0.12)
            guard snug else { return (wide, wide) }
            let ink = ys.map { y in xs.contains { look.inked(at($0, y)) } }
            let mid = min(max(Int(box.midY) - ys.lowerBound, 0), ink.count - 1)
            guard ink[mid] else { return (wide, wide) }
            var a = mid, b = mid
            while a > 0, ink[a - 1] { a -= 1 }
            while b < ink.count - 1, ink[b + 1] { b += 1 }
            // 밑줄이나 점처럼 떨어져 있는 획도 글자 상자 안에서 시작하면 같이 덮는다.
            let first = Int(box.minY) - ys.lowerBound, last = Int(box.maxY + tall * 0.08) - ys.lowerBound, far = Int(tall * 0.2)
            while let k = (max(first, 0)..<max(a, max(first, 0))).last(where: { ink[$0] }) {
                var e = k; while e > 0, ink[e - 1] { e -= 1 }
                guard e >= first - far else { break }
                a = e
            }
            while let k = (min(b + 1, ink.count)..<max(min(last, ink.count), min(b + 1, ink.count))).first(where: { ink[$0] }) {
                var e = k; while e < ink.count - 1, ink[e + 1] { e += 1 }
                guard e <= last + far else { break }
                b = e
            }
            // 옆줄과 이어져 끝을 알 수 없을 때
            guard a > 0, b < ink.count - 1, CGFloat(b - a) > tall * 0.35 else { return (box.minY..<box.maxY, box.minY..<box.maxY) }
            var up = a - 1, down = b + 1
            while up > 0, !ink[up - 1] { up -= 1 }
            while down < ink.count - 1, !ink[down + 1] { down += 1 }
            let most = tall * 0.2, top = CGFloat(ys.lowerBound + a), bottom = CGFloat(ys.lowerBound + b + 1)
            return (top..<bottom, (top - min(most, CGFloat(a - up) * 0.5))..<(bottom + min(most, CGFloat(down - b) * 0.5)))
        }
    }

    /// 배경을 뺀 피사체. 뚜렷한 것이 없으면 nil.
    static func subject(_ data: Data) throws -> Data? {
        guard let image = upright(data) else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: image)
        try handler.perform([request])
        guard let found = request.results?.first, !found.allInstances.isEmpty else { return nil }
        let buffer = try found.generateMaskedImage(ofInstances: found.allInstances, from: handler, croppedToInstancesExtent: true)
        let cut = CIImage(cvPixelBuffer: buffer)
        guard let cg = CIContext().createCGImage(cut, from: cut.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) else { return nil }
        return png(cg)
    }

    /// 돌려 찍은 사진은 바로 세운다. 위치 같은 딸린 정보는 여기서 떨어진다.
    static func upright(_ data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(src, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(max(w, h), 8000)] as CFDictionary)
    }
    static func png(_ image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let d = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(d, image, nil)
        return CGImageDestinationFinalize(d) ? out as Data : nil
    }
}
