import AppKit

/// 부스팅한 결정 나무. 특징 수가 적어 직접 만든다.
enum Boost {
    typealias Node = ImageSecret.Node
    static func fit(_ x: [[Float]], _ y: [Float], weight: [Float], rounds: Int, depth: Int, rate: Float) -> (Float, [[Node]]) {
        let n = x.count, m = x[0].count, bins = 24
        let cuts: [[Float]] = (0..<m).map { j in
            let v = Array(Set(x.map { $0[j] })).sorted()
            if v.count <= bins { return zip(v, v.dropFirst()).map { ($0 + $1) / 2 } }
            let all = x.map { $0[j] }.sorted()
            return Array(Set((1..<bins).map { all[$0 * n / bins] })).sorted()
        }
        let code: [[UInt8]] = (0..<m).map { j in x.map { row in UInt8(cuts[j].firstIndex { row[j] <= $0 } ?? cuts[j].count) } }
        let pos = zip(y, weight).reduce(Float(0)) { $0 + $1.0 * $1.1 }, all = weight.reduce(0, +)
        let base = log(pos / (all - pos))
        var f = [Float](repeating: base, count: n), trees: [[Node]] = []
        for _ in 0..<rounds {
            var g = [Float](repeating: 0, count: n), h = g
            for i in 0..<n { let p = 1 / (1 + exp(-f[i])); g[i] = (y[i] - p) * weight[i]; h[i] = max(p * (1 - p), 1e-6) * weight[i] }
            var nodes: [Node] = []
            func grow(_ rows: [Int], _ d: Int) -> Int {
                let G = rows.reduce(Float(0)) { $0 + g[$1] }, H = rows.reduce(Float(0)) { $0 + h[$1] }
                let me = nodes.count; nodes.append(Node(feature: -1, cut: 0, left: 0, right: 0, value: rate * G / (H + 1)))
                guard d > 0, rows.count > 40 else { for i in rows { f[i] += nodes[me].value }; return me }
                var best = [(Float, Int, Int)](repeating: (0.5, -1, 0), count: m)
                best.withUnsafeMutableBufferPointer { out in
                    nonisolated(unsafe) let out = out
                    DispatchQueue.concurrentPerform(iterations: m) { j in
                        guard !cuts[j].isEmpty else { return }
                        var gs = [Float](repeating: 0, count: cuts[j].count + 1), hs = gs
                        for i in rows { gs[Int(code[j][i])] += g[i]; hs[Int(code[j][i])] += h[i] }
                        var a: Float = 0, b: Float = 0
                        for k in 0..<cuts[j].count {
                            a += gs[k]; b += hs[k]
                            guard b > 3, H - b > 3 else { continue }
                            let gain = a * a / (b + 1) + (G - a) * (G - a) / (H - b + 1) - G * G / (H + 1)
                            if gain > out[j].0 { out[j] = (gain, j, k) }
                        }
                    }
                }
                guard let top = best.max(by: { $0.0 < $1.0 }), top.1 >= 0 else { for i in rows { f[i] += nodes[me].value }; return me }
                let l = grow(rows.filter { Int(code[top.1][$0]) <= top.2 }, d - 1), r = grow(rows.filter { Int(code[top.1][$0]) > top.2 }, d - 1)
                nodes[me] = Node(feature: top.1, cut: cuts[top.1][top.2], left: l, right: r, value: 0)
                return me
            }
            _ = grow(Array(0..<n), depth)
            trees.append(nodes)
        }
        return (base, trees)
    }
    static func score(_ f: [Float], _ m: (Float, [[Node]])) -> Float {
        var s = m.0
        for t in m.1 { var i = 0; while t[i].feature >= 0 { i = f[t[i].feature] <= t[i].cut ? t[i].left : t[i].right }; s += t[i].value }
        return 1 / (1 + exp(-s))
    }
}

func distance(_ a: String, _ b: String) -> Int {
    let a = Array(a.lowercased()), b = Array(b.lowercased()); var row = Array(0...b.count)
    for i in 0..<a.count { var last = row[0]; row[0] = i + 1; for j in 0..<b.count { let v = min(row[j] + 1, row[j + 1] + 1, last + (a[i] == b[j] ? 0 : 1)); last = row[j + 1]; row[j + 1] = v } }
    return row[b.count]
}
func isSecret(_ t: String, _ s: Sample) -> Bool {
    s.secrets.contains { $0 == t || !$0.hasPrefix("(") && Float(distance($0, t)) <= Float($0.count) * 0.34 || t.count >= 8 && $0.contains(t) }
}

/// 작은 화면 여럿을 큰 화면 하나에 창처럼 늘어놓는다. 이미 읽은 글자와 자리만 옮기므로 다시 읽지 않는다.
func tiles(_ all: [Sample], _ count: Int, _ seed: UInt64) -> [Sample] {
    var r = Rand(seed &+ 5_000)
    let yes = all.filter { !$0.secrets.isEmpty }, no = all.filter { $0.secrets.isEmpty }
    return (0..<count).map { n in
        let cols = r.int(2...3), rows = r.int(1...3), want = r.yes(), spot = r.int(0...(cols * rows - 1))
        var lines: [TextReader.Line] = [], secrets: [String] = []
        for k in 0..<cols * rows {
            let s = want && k == spot ? r.pick(yes) : r.pick(no)
            secrets += s.secrets
            let x = CGFloat(k % cols), y = CGFloat(k / cols), w = 1 / CGFloat(cols), h = 1 / CGFloat(rows)
            lines += s.lines.map { TextReader.Line(text: $0.text, box: CGRect(x: (x + $0.box.minX) * w, y: (y + $0.box.minY) * h, width: $0.box.width * w, height: $0.box.height * h)) }
        }
        return Sample(id: n, kind: want ? "tiles-yes" : "tiles-no", secrets: secrets, lines: lines)
    }
}

@main struct Main {
    static func main() throws {
        let a = CommandLine.arguments, dir = URL(fileURLWithPath: a[2])
        switch a[1] {
        case "make":   // make <폴더> <개수> <same|mix|new|fresh|last> <시작 번호>
            let count = Int(a[3])!, first = Int(a[5])!, show = dir.appendingPathComponent("samples")
            try FileManager.default.createDirectory(at: show, withIntermediateDirectories: true)
            var out = [Sample?](repeating: nil, count: count)
            let lock = NSLock()
            DispatchQueue.concurrentPerform(iterations: count) { i in
                autoreleasepool {
                    var (kind, page) = make(first + i, a[4])
                    let data = page.render()
                    if i < 48 { try? data.write(to: show.appendingPathComponent("\(a[6])-\(i)-\(kind).png")) }
                    let lines = (try? TextReader.read(data))?.lines ?? []
                    lock.lock(); out[i] = Sample(id: first + i, kind: kind, secrets: page.secrets, lines: lines); lock.unlock()
                }
            }
            try JSONEncoder().encode(out.compactMap { $0 }).write(to: dir.appendingPathComponent(a[6] + ".json"))
        case "train":  // train <폴더> <나무 파일>
            func load(_ n: String) throws -> [Sample] { try JSONDecoder().decode([Sample].self, from: Data(contentsOf: dir.appendingPathComponent(n + ".json"))) }
            let small = try load("train") + load("mix"), check = try load("tune") + load("new") + load("fresh")
            let train = small + tiles(small, 2500, 1), tune = check + tiles(check, 1500, 2)   // new와 fresh의 화면은 학습에 없다
            var x: [[Float]] = [], y: [Float] = []
            for s in train { for c in ImageSecret.candidates(s.lines) { x.append(c.features); y.append(isSecret(c.text, s) ? 1 : 0) } }
            let pos = y.reduce(0, +), w = y.map { $0 > 0 ? min(Float(y.count) / pos / 3, 8) : 1 }
            print("images", train.count, "words", x.count, "secret words", Int(pos))
            let model = Boost.fit(x, y, weight: w, rounds: 160, depth: 5, rate: 0.12)
            // 기준은 학습에도 최종 시험에도 안 쓴 tune으로만 정한다.
            let scored = tune.map { s in (ImageSecret.seedPhrase(s.lines) ? 1 : ImageSecret.candidates(s.lines).map { Boost.score($0.features, model) }.max() ?? 0, !s.secrets.isEmpty) }
            var best: (Float, Float) = (0, 0.5)
            for t in stride(from: Float(0.2), through: 0.95, by: 0.01) {
                let hit = Float(scored.filter { $0.1 && $0.0 >= t }.count) / Float(scored.filter(\.1).count), wrong = Float(scored.filter { !$0.1 && $0.0 >= t }.count) / Float(scored.filter { !$0.1 }.count)
                if hit - 1.5 * wrong > best.0 { best = (hit - 1.5 * wrong, t) }
            }
            var s = "// training/train.sh가 만든다. 직접 고치지 않는다.\nenum SecretTrees {\n    static let base: Float = \(model.0)\n    static let threshold: Float = \(best.1)\n    /// 마디마다 특징 번호, 기준, 왼쪽, 오른쪽, 값\n    private static let raw = \"\"\"\n"
            for t in model.1 { s += t.map { "\($0.feature) \($0.cut) \($0.left) \($0.right) \($0.value)" }.joined(separator: ",") + "\n" }
            s += "\"\"\"\n    static let trees: [[ImageSecret.Node]] = raw.split(separator: \"\\n\").map { $0.split(separator: \",\").map { part in\n        let v = part.split(separator: \" \")\n        return ImageSecret.Node(feature: Int(v[0])!, cut: Float(v[1])!, left: Int(v[2])!, right: Int(v[3])!, value: Float(v[4])!)\n    } }\n}\n"
            try s.write(to: URL(fileURLWithPath: a[3]), atomically: true, encoding: .utf8)
            print("threshold", best.1)
        default:       // test <폴더> <이름…>
            for name in a[3...] {
                let set = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: dir.appendingPathComponent(name + ".json")))
                var by: [String: (Int, Int)] = [:], miss: [String] = []
                for s in set {
                    let v = ImageSecret.likely(s.lines), want = !s.secrets.isEmpty
                    by[s.kind, default: (0, 0)].1 += 1; if v == want { by[s.kind]!.0 += 1 } else if miss.count < 14 {
                        let top = ImageSecret.candidates(s.lines).max { ImageSecret.score($0.features) < ImageSecret.score($1.features) }
                        miss.append("  \(s.kind) top=\(top?.text ?? "-") \(top.map { ImageSecret.score($0.features) } ?? 0) truth=\(s.secrets.first ?? "-") lines=\(s.lines.map(\.text).prefix(6))") }
                }
                let yes = set.filter { !$0.secrets.isEmpty }, no = set.filter { $0.secrets.isEmpty }
                print("== \(name): found \(yes.filter { ImageSecret.likely($0.lines) }.count)/\(yes.count), wrongly hidden \(no.filter { ImageSecret.likely($0.lines) }.count)/\(no.count)")
                for (k, v) in by.sorted(by: { $0.key < $1.key }) { print("  \(k) \(v.0)/\(v.1)") }
                miss.forEach { print($0) }
            }
        }
    }
}
