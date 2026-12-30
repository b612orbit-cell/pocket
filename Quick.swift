import Foundation

/// 복사한 글이 계산식, 숫자 열, 색, 야드파운드 단위일 때의 답. 애매하면 답하지 않는다.
struct QuickAnswer: Equatable {
    struct RGBA: Equatable { var r = 0.0, g = 0.0, b = 0.0, a = 1.0 }
    /// 목록에 보일 말과 붙여넣을 말.
    let shown: String
    let paste: String
    var color: RGBA?

    static func of(_ text: String) -> QuickAnswer? {
        guard text.utf8.count <= 20_000 else { return nil }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.contains(where: \.isNewline) { return sum(t) }
        guard !t.isEmpty, t.count <= 120 else { return nil }
        return color(t) ?? unit(t) ?? math(t)
    }

    // MARK: 계산

    private static func math(_ t: String) -> QuickAnswer? {
        var parser = Parser(t)
        guard let value = parser.run() else { return nil }
        return number(value, lead: "=")
    }
    /// 표에서 복사한 숫자 열의 합. 0으로 시작하거나 너무 긴 건 번호일 수 있어 더하지 않는다.
    private static func sum(_ t: String) -> QuickAnswer? {
        var total = Decimal(0), count = 0
        for line in t.split(whereSeparator: \.isNewline) {
            let s = line.trimmingCharacters(in: .whitespaces)
            if s.isEmpty { continue }
            let minus = s.hasPrefix("-") || s.hasPrefix("−")
            guard let n = plain(minus ? String(s.dropFirst()) : s), s.filter(\.isNumber).count <= 12 else { return nil }
            total += minus ? -n : n; count += 1
        }
        return count > 1 ? number(total, lead: L("Sum")) : nil
    }
    private static func number(_ value: Decimal, lead: String) -> QuickAnswer? {
        guard !value.isNaN, abs(value) < Decimal(sign: .plus, exponent: 24, significand: 1) else { return nil }
        let short = rounded(value, 10)
        guard short != 0 || value == 0 else { return nil }
        // 목록에는 짧게 보이고, 붙여넣을 때는 더 자세히.
        let seen = abs(short) >= 1 ? rounded(short, 4) : short
        return QuickAnswer(shown: "\(seen == value ? lead : lead == "=" ? "≈" : lead + " ≈") \(grouped(seen))", paste: "\(short)")
    }
    static func rounded(_ value: Decimal, _ places: Int) -> Decimal {
        var v = value, out = Decimal()
        NSDecimalRound(&out, &v, places, .plain)
        return out
    }
    private static func grouped(_ value: Decimal) -> String {
        let parts = "\(abs(value))".split(separator: ".")
        var whole = "", digits = Array(parts[0])
        while digits.count > 3 { whole = "," + String(digits.suffix(3)) + whole; digits.removeLast(3) }
        return (value < 0 ? "−" : "") + String(digits) + whole + (parts.count > 1 ? "." + parts[1] : "")
    }
    /// 0으로 시작하는 번호나 자리가 안 맞는 쉼표는 숫자로 보지 않는다.
    static func plain(_ s: String) -> Decimal? {
        guard s.count <= 30, s.wholeMatch(of: #/(0|[1-9][0-9]*|[1-9][0-9]{0,2}(,[0-9]{3})+)?(\.[0-9]+)?/#) != nil, s.contains(where: \.isNumber) else { return nil }
        return Decimal(string: s.replacingOccurrences(of: ",", with: ""), locale: Locale(identifier: "en_US_POSIX"))
    }

    /// 사칙연산, 거듭제곱, 괄호, 퍼센트만 안다. 100 + 10%는 계산기처럼 110이다.
    struct Parser {
        private enum Token: Equatable { case number(Decimal), op(Character) }
        private struct Value { var n: Decimal; var percent = false }
        private var tokens: [Token] = [], i = 0, terms = 0, ops = Set<Character>(), loose = false, ok = true

        init(_ text: String) {
            var s = text.lowercased().replacingOccurrences(of: "%\\s+of\\s+", with: "% * ", options: .regularExpression)
            for (a, b) in ["×": "*", "÷": "/", "−": "-", "–": "-"] { s = s.replacingOccurrences(of: a, with: b) }
            if s.hasSuffix("=") { s.removeLast() }
            // 날짜와 시간 범위처럼 보이는 것
            if s.range(of: #"^\s*\d{4}\s*([-/])\s*\d{1,2}\s*\1\s*\d{1,2}\s*$"#, options: .regularExpression) != nil { ok = false; return }
            let c = Array(s)
            var k = 0
            while k < c.count {
                if c[k] == " " || c[k] == "\t" { k += 1; continue }
                if c[k].isASCII, c[k].isNumber || c[k] == "." {
                    var e = k
                    while e < c.count, c[e].isASCII, c[e].isNumber || c[e] == "." || c[e] == "," { e += 1 }
                    guard let n = QuickAnswer.plain(String(c[k..<e])) else { ok = false; return }
                    tokens.append(.number(n)); k = e
                } else if "+-*/^()%".contains(c[k]) {
                    if "-/".contains(c[k]), k > 0, c[k - 1] == " ", k + 1 < c.count, c[k + 1] == " " { loose = true }
                    tokens.append(.op(c[k])); k += 1
                } else { ok = false; return }
            }
        }
        mutating func run() -> Decimal? {
            guard ok, let v = add(), i == tokens.count, !ops.isEmpty, !v.n.isNaN else { return nil }
            // 띄어 쓰지 않은 -나 /만 있으면 전화번호, 날짜, 분수일 수 있다.
            if ops.isSubset(of: ["-", "/"]), !loose { return nil }
            // 9 - 17이나 3 / 10은 범위나 쪽수일 때가 많다.
            if terms == 1, ops == ["-"] && v.n < 0 || ops == ["/"] && abs(v.n) < 1 { return nil }
            return v.n
        }
        private mutating func take(_ set: String) -> Character? {
            guard i < tokens.count, case .op(let c) = tokens[i], set.contains(c) else { return nil }
            i += 1
            return c
        }
        private mutating func add() -> Value? {
            guard var a = multiply() else { return nil }
            while let o = take("+-") {
                guard let b = multiply() else { return nil }
                ops.insert(o); terms += 1
                let by = b.percent && !a.percent ? a.n * b.n : b.n
                a = Value(n: o == "+" ? a.n + by : a.n - by)
            }
            return a
        }
        private mutating func multiply() -> Value? {
            guard var a = sign() else { return nil }
            while let o = take("*/") {
                guard let b = sign(), o == "*" || b.n != 0 else { return nil }
                ops.insert(o); terms += 1
                a = Value(n: o == "*" ? a.n * b.n : a.n / b.n)
            }
            return a
        }
        private mutating func sign() -> Value? {
            if let o = take("+-") {
                guard var v = sign() else { return nil }
                if o == "-" { v.n = -v.n }
                return v
            }
            guard let base = atom() else { return nil }
            guard take("^") != nil else { return base }
            guard let e = sign(), e.n == QuickAnswer.rounded(e.n, 0), abs(e.n) <= 64 else { return nil }
            ops.insert("^"); terms += 1
            let k = NSDecimalNumber(decimal: abs(e.n)).intValue, p = (0..<k).reduce(Decimal(1)) { x, _ in x * base.n }
            guard e.n < 0 else { return Value(n: p) }
            return p == 0 || p.isNaN ? nil : Value(n: 1 / p)
        }
        private mutating func atom() -> Value? {
            var v: Value
            if i < tokens.count, case .number(let n) = tokens[i] { v = Value(n: n); i += 1 }
            else if take("(") != nil { guard let inner = add(), take(")") != nil else { return nil }; v = Value(n: inner.n) }
            else { return nil }
            if take("%") != nil { v = Value(n: v.n / 100, percent: true) }
            return v
        }
    }

    // MARK: 색

    private static func color(_ text: String) -> QuickAnswer? {
        let t = (text.hasSuffix(";") ? String(text.dropLast()) : text).lowercased()
        if let m = t.wholeMatch(of: #/#([0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})/#) {
            var hex = String(m.1)
            if hex.count == 3 {
                guard !hex.allSatisfy(\.isNumber) else { return nil }   // #123은 글 번호일 때가 많다
                hex = hex.map { "\($0)\($0)" }.joined()
            }
            let v = stride(from: 0, to: hex.count, by: 2).map { k -> Int in
                let a = hex.index(hex.startIndex, offsetBy: k); return Int(hex[a..<hex.index(a, offsetBy: 2)], radix: 16)!
            }
            let c = RGBA(r: Double(v[0]) / 255, g: Double(v[1]) / 255, b: Double(v[2]) / 255, a: v.count > 3 ? Double(v[3]) / 255 : 1)
            let s = v.count > 3 ? "rgba(\(v[0]), \(v[1]), \(v[2]), \(trim(c.a, 2)))" : "rgb(\(v[0]), \(v[1]), \(v[2]))"
            return QuickAnswer(shown: s, paste: s, color: c)
        }
        guard let m = t.wholeMatch(of: #/(rgb|hsl)a?\(\s*([0-9.]+)(?:deg)?[\s,]+([0-9.]+)(%?)[\s,]+([0-9.]+)(%?)(?:\s*[,\/]\s*([0-9.]+)(%?))?\s*\)/#),
              let x = Double(m.2), let y = Double(m.3), let z = Double(m.5) else { return nil }
        var c = RGBA()
        if let raw = m.7 {
            guard let a = Double(raw) else { return nil }
            c.a = m.8 == "%" ? a / 100 : a
        }
        if m.1 == "rgb" {
            guard m.4.isEmpty, m.6.isEmpty else { return nil }
            c.r = x / 255; c.g = y / 255; c.b = z / 255
        } else {
            guard m.4 == "%", m.6 == "%", x <= 360, y <= 100, z <= 100 else { return nil }
            func f(_ n: Double) -> Double {
                let k = (n + x / 30).truncatingRemainder(dividingBy: 12), s = y / 100, l = z / 100
                return l - s * min(l, 1 - l) * max(-1, min(k - 3, 9 - k, 1))
            }
            c.r = f(0); c.g = f(8); c.b = f(4)
        }
        guard [c.r, c.g, c.b, c.a].allSatisfy({ (-0.0001...1.0001).contains($0) }) else { return nil }
        let hex = "#" + ([c.r, c.g, c.b] + (c.a < 1 ? [c.a] : [])).map { String(format: "%02X", Int((max(0, min(1, $0)) * 255).rounded())) }.joined()
        return QuickAnswer(shown: hex, paste: hex, color: c)
    }

    // MARK: 단위 (미터법으로만)

    private static let units: [(names: Set<String>, per: Double, to: String)] = [
        (["mi", "mile", "miles"], 1.609344, "km"), (["ft", "foot", "feet"], 0.3048, "m"), (["in", "inch", "inches"], 2.54, "cm"), (["yd", "yard", "yards"], 0.9144, "m"),
        (["lb", "lbs", "pound", "pounds"], 0.45359237, "kg"), (["oz", "ounce", "ounces"], 28.349523125, "g"), (["mph"], 1.609344, "km/h"), (["gal", "gallon", "gallons"], 3.785411784, "L")]

    private static func unit(_ text: String) -> QuickAnswer? {
        let t = text.lowercased().replacingOccurrences(of: "−", with: "-")
        if let m = t.wholeMatch(of: #/([1-9]) ?(?:'|′|’|ft|feet) ?([0-9]|1[01]) ?(?:"|″|”|in|inches)/#), let ft = Double(m.1), let inch = Double(m.2) {
            return metric((ft * 12 + inch) * 2.54, "cm")
        }
        guard let m = t.wholeMatch(of: #/(-?)([0-9][0-9,]*(?:\.[0-9]+)?) ?(°f|℉|degrees fahrenheit|fahrenheit|[a-z]+)/#), let n = plain(String(m.2)) else { return nil }
        let v = NSDecimalNumber(decimal: n).doubleValue * (m.1.isEmpty ? 1 : -1), name = String(m.3)
        if ["°f", "℉", "fahrenheit", "degrees fahrenheit"].contains(name) { return v < -459.67 ? nil : metric((v - 32) * 5 / 9, "°C") }
        guard v > 0, let u = units.first(where: { $0.names.contains(name) }) else { return nil }
        return metric(v * u.per, u.to)
    }
    private static func metric(_ v: Double, _ to: String) -> QuickAnswer? {
        let places = to == "°C" || abs(v) >= 100 ? 1 : abs(v) >= 1 ? 2 : 3, s = trim(v, places)
        guard abs(v) < 1e12, to == "°C" || s != "0", let d = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return QuickAnswer(shown: "\(abs(Double(s)! - v) < 1e-9 ? "=" : "≈") \(grouped(d)) \(to)", paste: "\(s) \(to)")
    }
    private static func trim(_ v: Double, _ places: Int) -> String {
        var s = String(format: "%.\(places)f", v)
        while s.contains("."), s.last == "0" || s.last == "." { let dot = s.last == "."; s.removeLast(); if dot { break } }
        return s == "-0" ? "0" : s
    }
}
