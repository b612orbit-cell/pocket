import AppKit

/// 비밀번호 찾기를 가르칠 가짜 화면. 모든 값은 난수로 지어낸 것이고 실제 이미지는 하나도 쓰지 않는다.
struct Rand: RandomNumberGenerator {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 ^ 0xD1B54A32D192ED03 }
    mutating func next() -> UInt64 { s = s &+ 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
    mutating func pick<T>(_ a: [T]) -> T { a[Int.random(in: 0..<a.count, using: &self)] }
    mutating func int(_ r: ClosedRange<Int>) -> Int { Int.random(in: r, using: &self) }
    mutating func real(_ r: ClosedRange<Double>) -> Double { Double.random(in: r, using: &self) }
    mutating func yes(_ p: Double = 0.5) -> Bool { real(0...1) < p }
    mutating func chars(_ set: String, _ n: Int) -> String { let a = Array(set); return String((0..<n).map { _ in a[int(0...(a.count - 1))] }) }
}

let lowerSet = "abcdefghijkmnpqrstuvwxyz", upperSet = "ABCDEFGHJKLMNPQRSTUVWXYZ", digitSet = "0123456789", symbolSet = "!@#$%^&*?+=_-"
let pool = "river window silent orange copper planet forest candle bridge velvet mountain coffee pocket winter dragon summer bottle garden rocket yellow marble shadow music tiger ocean basket silver cloud pepper lemon castle bamboo".split(separator: " ").map(String.init)
let seedPool = "abandon ability able about above absent absorb abstract absurd abuse access account across action actor adapt add adjust advice aerobic afford again age agent agree ahead alarm album alert alien almost alpha already amount anchor ancient anger angle animal ankle answer apple arch arena armor army arrow artist asset atom aunt autumn avocado bacon badge balance bamboo banana barrel basket beach beauty become begin".split(separator: " ").map(String.init)
let people = ["Dana Reed", "Alex Kim", "Jun Park", "Mia Chen", "김하늘", "이도윤", "박서연", "최지우"]
let sites = ["Northwind", "Bluebird", "Paperplane", "Lumen", "Orbit", "Cedar", "Maple Bank", "Studio 9"]

struct Page {
    var r: Rand
    var secrets: [String] = []
    var draws: [() -> Void] = []
    var size: CGSize
    let dark: Bool
    let held: Bool
    let fresh: Bool
    var family: String?
    init(_ seed: UInt64, held: Bool, fresh: Bool = false, last: Bool = false) {
        r = Rand(seed); self.held = held; self.fresh = fresh
        dark = r.yes(0.4)
        size = CGSize(width: r.int(440...1100), height: r.int(280...760))
        family = fresh ? r.pick(["Palatino", "Optima", "Hoefler Text", "American Typewriter", "Marker Felt", "Didot", "Charter"]) : held ? r.pick(["Times New Roman", "Avenir Next", "Futura", "Trebuchet MS", "Bradley Hand", "Gill Sans"])
                      : r.pick([nil, nil, nil, "Helvetica Neue", "Arial", "Georgia", "Verdana", "Avenir", "Noteworthy"])
        if last { family = r.pick([nil, "Baskerville", "Chalkboard SE", "Cochin", "Rockwell", "Apple SD Gothic Neo", "Copperplate", "Tahoma"]) }
        let bg = dark ? NSColor(white: r.real(0.06...0.2), alpha: 1) : NSColor(calibratedRed: r.real(0.92...1), green: r.real(0.92...1), blue: r.real(0.92...1), alpha: 1)
        let s = size
        draws.append { bg.setFill(); CGRect(origin: .zero, size: s).fill() }
    }
    var ink: NSColor { dark ? NSColor(white: 0.92, alpha: 1) : NSColor(white: 0.12, alpha: 1) }
    var soft: NSColor { dark ? NSColor(white: 0.65, alpha: 1) : NSColor(white: 0.42, alpha: 1) }

    func font(_ s: CGFloat, bold: Bool = false, mono: Bool = false) -> NSFont {
        if mono { return NSFont(name: fresh ? "PT Mono" : held ? "Monaco" : ["Menlo", "Courier New", "SFMono-Regular"][Int(size.width) % 3], size: s) ?? .monospacedSystemFont(ofSize: s, weight: .regular) }
        if let family, let f = NSFont(name: family, size: s) { return bold ? NSFontManager.shared.convert(f, toHaveTrait: .boldFontMask) : f }
        return .systemFont(ofSize: s, weight: bold ? .semibold : .regular)
    }
    /// 글을 쓰고 너비를 돌려준다. y는 위에서부터.
    @discardableResult
    mutating func put(_ s: String, _ x: CGFloat, _ y: CGFloat, _ pt: CGFloat = 15, bold: Bool = false, mono: Bool = false, color: NSColor? = nil) -> CGFloat {
        let a = NSAttributedString(string: s, attributes: [.font: font(pt, bold: bold, mono: mono), .foregroundColor: color ?? ink])
        draws.append { a.draw(at: CGPoint(x: x, y: y)) }
        return a.size().width
    }
    mutating func box(_ rect: CGRect, radius: CGFloat = 8, fill: NSColor? = nil, line: Bool = true) {
        let stroke = soft.withAlphaComponent(0.5)
        draws.append {
            let p = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
            if let fill { fill.setFill(); p.fill() }
            if line { stroke.setStroke(); p.stroke() }
        }
    }
    mutating func secret(_ s: String) -> String { secrets.append(s); return s }

    // MARK: 지어낸 값

    mutating func password() -> String {
        switch r.int(0...7) {
        case 0: return r.pick(pool).capitalized + r.chars(digitSet, r.int(2...4)) + r.chars("!@#$?*", 1)
        case 1: return r.chars(lowerSet, 6) + "-" + r.chars(lowerSet, 3) + r.chars(upperSet, 1) + r.chars(lowerSet, 2) + "-" + r.chars(lowerSet, 5) + r.chars(digitSet, 1)
        case 2: return r.pick(pool) + r.chars(digitSet, r.int(3...6))
        case 3: return r.pick(pool) + r.pick(["-", "_", "."]) + r.pick(pool) + r.pick(["-", "_", "."]) + r.pick(pool) + r.pick(["", "7", "42"])
        case 4: return r.pick(pool).replacingOccurrences(of: "a", with: "@").replacingOccurrences(of: "o", with: "0") + r.chars(digitSet, 2) + r.pick(["!", "#", "!!"])
        default: return r.chars(lowerSet + upperSet + digitSet + symbolSet, r.int(8...20))
        }
    }
    mutating func apiKey() -> String {
        let an = lowerSet + upperSet + digitSet
        switch r.int(0...7) {
        case 0: return "sk-proj-" + r.chars(an, r.int(24...40))
        case 1: return "ghp_" + r.chars(an, 36)
        case 2: return "AKIA" + r.chars(upperSet + digitSet, 16)
        case 3: return "AIza" + r.chars(an + "-_", 35)
        case 4: return "sk_live_" + r.chars(an, 24)
        case 5: return "eyJ" + r.chars(an, 30) + "." + r.chars(an, 20)
        case 6: return r.chars("0123456789abcdef", r.pick([32, 40]))
        default: return r.chars(an + "/+", r.int(28...44))
        }
    }
    mutating func mail() -> String { r.pick(pool) + r.pick(["", ".", "_"]) + r.pick(pool) + r.pick(["", "12", "99"]) + "@example.com" }
    mutating func hash() -> String { r.chars("0123456789abcdef", r.pick([7, 8, 12, 40])) }
    mutating func uuid() -> String { [8, 4, 4, 4, 12].map { r.chars("0123456789abcdef", $0) }.joined(separator: "-") }
    mutating func order() -> String { r.pick(["#", "", "ORD-", "KR", "PO"]) + r.chars(upperSet + digitSet, r.int(0...3)) + r.chars(digitSet, r.int(6...12)) }
    mutating func sentence() -> String {
        r.pick(["The meeting moved to Thursday at 3 pm.", "Please read chapter 4 before class.", "오늘 회의는 3시로 옮겼어요.", "숙제는 다음 주 월요일까지 내면 됩니다.", "Thanks for the notes, they helped a lot.",
                "We shipped version 2.4 this morning.", "점심 뭐 먹을래?", "Total: $42.90 for 3 items", "Let me know when you arrive.", "사진 12장 보냈어!", "Room B204 is booked until 5:30.", "내일 비 온대 우산 챙겨"])
    }
    var passwordLabel: String { mutating get { r.pick(["Password", "Password:", "password", "비밀번호", "비밀번호:", "PW", "pw:", "Passcode", "Pass:", "암호", "비번", "Passphrase", "Current password", "Wi-Fi Password", "PASSWORD"]) } }

    // MARK: 비밀번호가 보이는 화면

    mutating func form(shown: Bool) {
        let x = CGFloat(r.int(30...90)), wide = min(size.width - 2 * x, CGFloat(r.int(260...420))), pt = CGFloat(r.int(12...19))
        var y = CGFloat(r.int(24...60))
        put(r.pick(["Sign in", "Log in to \(r.pick(sites))", "로그인", "Create account", "Welcome back", "회원가입"]), x, y, pt + 9, bold: true); y += pt * 3
        let inside = r.yes(0.2)
        for (label, value) in [(r.pick(["Email", "Username", "이메일", "아이디", "ID"]), mail()), (passwordLabel, shown ? secret(password()) : r.pick(["••••••••••", "●●●●●●●●", "", "Password", "**********"]))] {
            if inside { box(CGRect(x: x, y: y, width: wide, height: pt * 3.4)); put(label, x + 12, y + 5, pt * 0.72, color: soft); put(value, x + 12, y + pt * 1.4, pt); y += pt * 4.4 }
            else { put(label, x, y, pt * 0.85, color: soft); y += pt * 1.5; box(CGRect(x: x, y: y, width: wide, height: pt * 2.3)); put(value, x + 10, y + pt * 0.45, pt); y += pt * 3.4 }
        }
        box(CGRect(x: x, y: y, width: wide, height: pt * 2.4), fill: .systemBlue, line: false)
        put(r.pick(["Continue", "Log in", "로그인", "Next"]), x + wide / 2 - 30, y + pt * 0.5, pt, color: .white)
        put(r.pick(["Forgot password?", "비밀번호를 잊으셨나요?", "Show password", "Use at least 8 characters"]), x, y + pt * 3, pt * 0.8, color: soft)
    }
    mutating func detail(shown: Bool) {
        let x = CGFloat(r.int(20...60)), pt = CGFloat(r.int(13...18)), col = x + CGFloat(r.int(130...230)); var y = CGFloat(r.int(20...50))
        put(r.pick(sites), x, y, pt + 8, bold: true); y += pt * 3
        let rows: [(String, String)] = [(r.pick(["User Name", "Username", "사용자 이름"]), mail()), (passwordLabel, shown ? secret(password()) : "••••••••••••"), (r.pick(["Website", "웹사이트"]), r.pick(sites).lowercased().replacingOccurrences(of: " ", with: "") + ".example.com"),
                                        (r.pick(["Notes", "메모"]), r.pick(["None", "Personal", "학교"])), (r.pick(["Last modified", "수정일"]), "2026. \(r.int(1...12)). \(r.int(1...28)).")]
        for (a, b) in rows { put(a, x, y, pt, color: soft); put(b, col, y, pt, mono: a == rows[1].0 && r.yes()); y += pt * CGFloat(r.real(1.9...2.6)) }
    }
    mutating func env(real: Bool) {
        let pt = CGFloat(r.int(11...16)), x = CGFloat(r.int(10...50)); var y = CGFloat(r.int(10...40)), n = 1
        let names = ["OPENAI_API_KEY", "DATABASE_PASSWORD", "AWS_SECRET_ACCESS_KEY", "GITHUB_TOKEN", "STRIPE_SECRET_KEY", "JWT_SECRET", "SUPABASE_SERVICE_KEY", "DB_PASS", "ADMIN_PASSWORD", "SLACK_TOKEN"]
        let plain = ["NODE_ENV=production", "PORT=3000", "HOST=localhost", "LOG_LEVEL=debug", "NEXT_PUBLIC_SITE_URL=https://example.com", "TZ=Asia/Seoul", "# local settings", "CACHE_TTL=3600", "REGION=ap-northeast-2"]
        var kinds = (0..<r.int(1...3)).map { _ in true } + (0..<r.int(2...7)).map { _ in false }
        kinds.shuffle(using: &r)
        for k in kinds {
            var line = r.pick(plain)
            if k { let name = r.pick(names); line = name + r.pick(["=", "=", " = ", "=\""]) + (real ? secret(name.contains("PASS") ? password() : apiKey()) : r.pick(["", "your-key-here", "xxxxxxxxxxxx", "<your_api_key>", "changeme", "process.env.\(name)", "********"])) }
            put("\(n)", x, y, pt, mono: true, color: soft); put(r.yes(0.2) && k ? "export " + line : line, x + pt * 2.4, y, pt, mono: true); y += pt * 1.7; n += 1
        }
    }
    mutating func memo(secretLine: Bool) {
        let pt = CGFloat(r.int(13...21)), x = CGFloat(r.int(20...70)); var y = CGFloat(r.int(20...50))
        var lines = (0..<r.int(1...5)).map { _ in (sentence()) }
        if secretLine { let p = secret(password()); lines.insert(r.pick(["pw: \(p)", "비번 \(p)", "비밀번호는 \(p)", "password is \(p)", "Password: \(p)", "wifi pw \(p)", "PW \(p)", "비번: \(p)", "pass = \(p)", "login \(mail()) / \(p)"]), at: r.int(0...lines.count)) }
        else if r.yes(0.6) { lines.insert(r.pick(["I forgot my password again lol", "비밀번호 바꿔야 해", "비번 까먹었어 ㅋㅋ", "Can you reset my password?", "Never share your password with anyone.", "Order \(order())", "commit \(hash())"]), at: r.int(0...lines.count)) }
        for l in lines { put(l, x, y, pt); y += pt * CGFloat(r.real(1.7...2.2)) }
    }
    mutating func wifi(shown: Bool) {
        let pt = CGFloat(r.int(15...26)), x = CGFloat(r.int(30...90)); var y = CGFloat(r.int(30...70))
        put(r.pick(["Wi-Fi", "Free Wi-Fi", "와이파이", "Guest network"]), x, y, pt + 10, bold: true); y += pt * 3
        put(r.pick(["Network", "SSID", "ID", "네트워크"]) + ": " + r.pick(sites) + r.pick(["_5G", "-Guest", "_2.4G"]), x, y, pt); y += pt * 2
        if shown { let p = secret(r.yes(0.4) ? r.chars(digitSet, r.int(8...10)) : password()); put(r.pick(["Password", "PW", "비밀번호", "Wi-Fi Key", "Pass"]) + r.pick([": ", "  ", " : "]) + p, x, y, pt) }
        else { put(r.pick(["No password needed", "Connected", "Ask staff for the password", "비밀번호 없음", "Signal: strong", "비밀번호는 카운터에 문의하세요"]), x, y, pt) }
    }
    mutating func recovery() {
        let pt = CGFloat(r.int(13...19)), x = CGFloat(r.int(30...70)); var y = CGFloat(r.int(20...50))
        put(r.pick(["Recovery codes", "Backup codes", "복구 코드", "백업 코드", "Your recovery codes"]), x, y, pt + 6, bold: true); y += pt * 2.2
        put(r.pick(["Keep these somewhere safe.", "각 코드는 한 번만 쓸 수 있어요.", "Each code can be used once."]), x, y, pt * 0.85, color: soft); y += pt * 2.2
        let style = r.int(0...2)
        for i in 0..<r.pick([8, 10]) {
            let c = secret(style == 0 ? r.chars("0123456789abcdef", 5) + "-" + r.chars("0123456789abcdef", 5) : style == 1 ? r.chars(digitSet, 4) + "-" + r.chars(digitSet, 4) : r.chars(lowerSet + digitSet, 10))
            put(c, x + CGFloat(i % 2) * pt * 13, y, pt, mono: true); if i % 2 == 1 { y += pt * 1.9 }
        }
    }
    mutating func seed() {
        let pt = CGFloat(r.int(13...18)), x = CGFloat(r.int(20...50)); var y = CGFloat(r.int(20...40))
        if r.yes(0.8) { put(r.pick(["Recovery phrase", "Your secret phrase", "복구 문구", "Seed phrase"]), x, y, pt + 6, bold: true); y += pt * 3 }
        let numbered = r.yes(0.8), n = r.pick([12, 24])
        for i in 0..<n { let w = r.pick(seedPool); put(numbered ? "\(i + 1). \(w)" : w, x + CGFloat(i % 3) * pt * 8.5, y, pt); if i % 3 == 2 { y += pt * 2 } }
        secrets.append("(seed phrase)")
    }
    mutating func bare() { let pt = CGFloat(r.int(15...30)); size = CGSize(width: 40 + pt * 14, height: pt * 3); put(secret(r.yes(0.75) ? r.chars(lowerSet + upperSet + digitSet + symbolSet, r.int(10...18)) : apiKey()).description, 20, pt * 0.8, pt, mono: r.yes()) }
    mutating func suggest() {
        let pt = CGFloat(r.int(13...18)), x = CGFloat(r.int(30...70)); let y = CGFloat(r.int(30...60))
        put(r.pick(["Use Strong Password?", "Generated password", "강력한 암호 제안", "Suggested password"]), x, y, pt + 5, bold: true)
        put(secret(password()), x, y + pt * 3, pt + 4, mono: r.yes())
        put(r.pick(["Copy", "Regenerate", "Use this password", "복사"]), x, y + pt * 6, pt, color: .systemBlue)
    }
    mutating func keyPage(real: Bool) {
        let pt = CGFloat(r.int(12...17)), x = CGFloat(r.int(30...60)); var y = CGFloat(r.int(20...50))
        put(r.pick(["API keys", "Create new secret key", "Access tokens", "API 키"]), x, y, pt + 8, bold: true); y += pt * 3
        put(r.pick(["Save this key somewhere safe. You won't see it again.", "Do not share your API key with others.", "이 키는 다시 볼 수 없어요."]), x, y, pt, color: soft); y += pt * 2.4
        put(r.pick(["Secret key", "API key", "Token", "Access token"]), x, y, pt * 0.9, color: soft); y += pt * 1.6
        box(CGRect(x: x, y: y, width: size.width - 2 * x, height: pt * 2.4)); put(real ? secret(apiKey()) : r.pick(["sk-...a9Xq", "••••••••••••", "sk-proj-****************", "ghp_…4f2a"]), x + 10, y + pt * 0.5, pt, mono: true); y += pt * 4
        put("Created \(r.pick(["Jan", "Mar", "Oct"])) \(r.int(1...28)), 2026", x, y, pt * 0.9, color: soft)
    }

    // MARK: 비밀번호가 없는 화면

    mutating func git() {
        let pt = CGFloat(r.int(11...16)); var y = CGFloat(14)
        for _ in 0..<r.int(3...12) { put("\(hash()) \(r.pick(["Fix login button", "Add tests", "Update README", "Hide password field", "Merge branch 'main'", "Rename token parser", "v1.\(r.int(0...9)).\(r.int(0...9))"]))", 14, y, pt, mono: true); y += pt * 1.7 }
    }
    mutating func code() {
        let pt = CGFloat(r.int(11...16)); var y = CGFloat(14)
        let all = ["const password = form.get('password')", "if (password.length < 8) return error", "let token = await getToken(user)", "func login(password: String) -> Bool {", "    return hash(password) == stored", "}", "import os", "api_key = os.environ[\"API_KEY\"]", "print(f\"Total {count}\")",
                   "const client = new Client({ apiKey: process.env.API_KEY })", "for i in range(10):", "    x = Math.max(a1, b2)", "<input type=\"password\" name=\"pw\" />", "npm install @types/node@20.11.5", "color: #5B3CC4;", "assert user.password is not None", "SELECT id, password_hash FROM users;", "background: rgba(20, 30, 40, 0.5);",
                   "error TS2345: Argument of type 'string'", "return res.status(401).json({ error: 'Wrong password' })", "id: \(uuid())", "sha256-\(hash())", "let request3 = URLRequest(url: apiURL2)"]
        for _ in 0..<r.int(4...14) { put(r.pick(all), 14 + CGFloat(r.pick([0, 0, 20])), y, pt, mono: true); y += pt * 1.7 }
    }
    mutating func receipt() {
        let pt = CGFloat(r.int(13...18)), x = CGFloat(r.int(20...60)); var y = CGFloat(r.int(20...50))
        put(r.pick(["Order confirmed", "주문 완료", "Receipt", "배송 조회"]), x, y, pt + 7, bold: true); y += pt * 3
        for (a, b) in [(r.pick(["Order number", "주문번호", "Tracking number", "운송장 번호", "Invoice", "Serial number", "Model"]), order()), (r.pick(["Item", "상품"]), r.pick(["USB-C Cable A2C-\(r.int(100...999))", "Notebook B5", "SM-G99\(r.int(0...9))N Case"])), (r.pick(["Total", "합계"]), r.pick(["$24.90", "₩18,000"])), (r.pick(["Date", "날짜"]), "2026-\(r.int(10...12))-\(r.int(10...28))"), (r.pick(["Coupon", "쿠폰"]), r.pick(["SAVE20", "WELCOME10", "FALL2026"]))] {
            put(a, x, y, pt, color: soft); put(b, x + pt * 11, y, pt); y += pt * 2.1
        }
    }
    mutating func article() {
        let pt = CGFloat(r.int(13...18)), x = CGFloat(r.int(20...60)); var y = CGFloat(r.int(20...50))
        let about = r.yes(0.6)
        put(about ? r.pick(["How to make a strong password", "비밀번호를 안전하게 만드는 법", "Change your password", "What is an API key?"]) : r.pick(["Photosynthesis", "조선의 과학", "Weekly update", "Release notes 3.2"]), x, y, pt + 8, bold: true); y += pt * 3
        let a = ["Use at least 12 characters with numbers and symbols.", "Do not reuse the same password on two sites.", "비밀번호는 8자 이상이어야 합니다.", "영문, 숫자, 특수문자를 섞어 주세요.", "A token expires after 30 days.", "Your password was changed on October 3.", "Click Reset password and check your email.", "Password must include 1 uppercase letter."]
        let b = ["Plants turn CO2 and H2O into sugar.", "장영실은 1434년에 자격루를 만들었다.", "Support for iOS 26 and macOS 26 was added.", "Meeting at 14:30 in Room 3B.", "See Figure 2a and Table 4.", "The iPhone17 case ships in 2-3 days."]
        for _ in 0..<r.int(3...9) { put(r.pick(about && r.yes(0.75) ? a : b), x, y, pt); y += pt * 1.9 }
    }
    mutating func table() {
        let pt = CGFloat(r.int(12...16)); var y = CGFloat(20)
        for (i, h) in [r.pick(["Name", "이름"]), r.pick(["ID", "Code", "학번", "SKU"]), r.pick(["Email", "Status", "상태"])].enumerated() { put(h, 20 + CGFloat(i) * pt * 11, y, pt, bold: true) }; y += pt * 2
        for _ in 0..<r.int(3...10) { put(r.pick(people), 20, y, pt); put(r.pick([order(), "AB-\(r.int(1000...9999))", "\(r.int(20200000...20269999))", "K\(r.int(10...99))x\(r.int(10...99))"]), 20 + pt * 11, y, pt); put(r.pick([mail(), "Done", "대기 중", "Active"]), 20 + pt * 22, y, pt); y += pt * 1.9 }
    }
    mutating func shapes() {
        for _ in 0..<r.int(5...40) {
            let c = NSColor(calibratedHue: r.real(0...1), saturation: r.real(0.2...0.9), brightness: r.real(0.3...1), alpha: 0.8), b = CGRect(x: r.real(0...Double(size.width)), y: r.real(0...Double(size.height)), width: r.real(20...300), height: r.real(20...300))
            draws.append { c.setFill(); NSBezierPath(ovalIn: b).fill() }
        }
        if r.yes(0.4) { put(sentence(), 40, 40, 24, bold: true) }
    }
    mutating func files() {
        let pt = CGFloat(r.int(12...16)); var y = CGFloat(16)
        for _ in 0..<r.int(4...13) { put(r.pick(["IMG_\(r.int(1000...9999)).HEIC", "Screenshot 2026-10-\(r.int(10...28)) at 3.14.\(r.int(10...59)) PM.png", "report_v\(r.int(1...9))-Final2.pdf", "https://example.com/watch?v=\(r.chars(lowerSet + upperSet + digitSet, 11))", "/Users/demo/Library/Caches/\(uuid())", "passwords-guide.pdf", "node_modules", "숙제\(r.int(1...9)).hwp", "docs.example.com/p/\(r.chars(lowerSet + digitSet, 16))"]), 16, y, pt); y += pt * 1.9 }
    }

    // MARK: 시험에만 나오는 화면 (학습 때 보여 주지 않는다)

    mutating func newYes(_ k: Int) {
        let pt = CGFloat(r.int(13...19)); var y = CGFloat(30)
        switch k {
        case 0:   // 임시 비밀번호 메일
            put("Your new account", 40, y, pt + 6, bold: true); y += pt * 3
            for l in ["Hi \(r.pick(people)),", "An account was made for you at \(r.pick(sites)).", "Your temporary password is \(secret(password()))", "You will be asked to change it when you first sign in."] { put(l, 40, y, pt); y += pt * 2 }
        case 1:   // 계정 표
            for (i, h) in ["Site", "Login", r.pick(["Password", "비밀번호"])].enumerated() { put(h, 20 + CGFloat(i) * pt * 12, y, pt, bold: true) }; y += pt * 2
            for _ in 0..<r.int(2...7) { put(r.pick(sites), 20, y, pt); put(r.pick(pool) + "\(r.int(1...99))", 20 + pt * 12, y, pt); put(secret(password()), 20 + pt * 24, y, pt); y += pt * 1.9 }
            size.width = max(size.width, 20 + pt * 38)
        case 2:   // 설정 파일
            for l in ["{", "  \"host\": \"db.example.com\",", "  \"user\": \"admin\",", "  \"password\": \"\(secret(password()))\",", "  \"port\": 5432", "}"] { put(l, 20, y, pt, mono: true); y += pt * 1.7 }
        case 3:   // 말풍선
            for (i, l) in [r.pick(["넷플 계정 뭐야?", "what's the wifi password?"]), r.pick(pool) + "12@example.com", r.pick(["비번은 ", "it's ", "pw "]) + secret(password()), r.pick(["ㄱㅅㄱㅅ", "thx!"])].enumerated() {
                let x: CGFloat = i % 3 == 0 ? 30 : size.width * 0.42; box(CGRect(x: x - 12, y: y - 6, width: pt * CGFloat(l.count) * 0.75 + 30, height: pt * 2.2), radius: 14); put(l, x, y, pt); y += pt * 3
            }
        case 4:   // 터미널
            for l in ["$ ssh admin@192.168.0.12", "$ curl -H \"Authorization: Bearer \(secret(apiKey()))\"", "HTTP/1.1 200 OK", "$ ls -la"] { put(l, 14, y, pt, mono: true); y += pt * 1.8 }; size.width = 1100
        default:  // 공유기 스티커
            for l in ["Wireless Router AX3000", "Model: RT-\(r.int(100...999))", "S/N: \(r.chars(upperSet + digitSet, 12))", "Default SSID: \(r.pick(sites))_\(r.chars(digitSet, 4))", "Default Password: \(secret(r.chars(lowerSet + digitSet, 10)))", "Login: http://192.168.0.1"] { put(l, 30, y, pt, bold: true); y += pt * 1.9 }
        }
    }
    mutating func newNo(_ k: Int) {
        let pt = CGFloat(r.int(13...19)); var y = CGFloat(30), rows: [String] = [], mono = false
        switch k {
        case 0: rows = ["BOARDING PASS", "\(r.pick(people)) KE\(r.int(100...999))", "ICN → NRT  Gate \(r.int(1...50))A", "Seat \(r.int(10...50))K  Booking ref \(r.chars(upperSet + digitSet, 6))", "E-ticket \(r.chars(digitSet, 13))"]
        case 1: rows = ["비밀번호 찾기", "가입한 이메일을 입력하세요", mail(), "인증 메일 보내기", "비밀번호가 기억나셨나요? 로그인"]
        case 2: rows = ["Traceback (most recent call last):", "  File \"app3.py\", line \(r.int(10...400)), in <module>", "ValueError: invalid literal for int()", "0x7ffee4b2a\(r.int(100...999))", "Process finished with exit code 1"]; mono = true
        case 3: rows = ["1교시  수학 II   3-2반", "2교시  영어     Lab4", "3교시  물리학   과학실B", "점심 12:30", "수행평가 D-7"]
        case 4: rows = ["Security settings", "Password", "Last changed 3 months ago", "Two-factor authentication  On", "Recovery codes  View", "Passkeys  2"]
        case 5: rows = ["About This Mac", "Chip  Apple M4", "Serial number  \(r.chars(upperSet + digitSet, 10))", "macOS  27.3.0 (26D\(r.int(10...99))a)", "Memory  16 GB"]
        case 6: rows = ["Unlisted video", "https://youtu.be/\(r.chars(lowerSet + upperSet + digitSet, 11))", "1.2M views  Dec 3, 2026", "@\(r.pick(pool))_official", "#shorts #study2026"]
        default: rows = ["ISBN 978-89-\(r.chars(digitSet, 4))-\(r.chars(digitSet, 3))-1", "doi:10.1038/s\(r.chars(digitSet, 5))-026-\(r.chars(digitSet, 5))-x", "Vol. 12, pp. 34-56", "C6H12O6 + 6O2 → 6CO2 + 6H2O", "청구기호 813.7-김\(r.int(10...99))ㅎ"]
        }
        for l in rows { put(l, 30, y, pt, mono: mono); y += pt * 2 }
    }

    // MARK: 그리기

    /// 화면을 그리고, 가끔 흐리게, 기울게, 작게 만든다.
    mutating func render() -> Data {
        let scale = r.pick([1.0, 1.0, 2.0, 2.0, 1.5, 0.85]), tilt = r.yes(0.15) ? r.real(-2.5...2.5) : 0
        let w = Int(size.width * scale), h = Int(size.height * scale)
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(CGColor(gray: dark ? 0.1 : 0.96, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: scale, y: -scale)
        c.rotate(by: tilt * .pi / 180)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        for d in draws { d() }
        NSGraphicsContext.restoreGraphicsState()
        let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
        return r.yes(0.3) ? rep.representation(using: .jpeg, properties: [.compressionFactor: r.real(0.35...0.8)])! : rep.representation(using: .png, properties: [:])!
    }
}

struct Sample: Codable { let id: Int; let kind: String; let secrets: [String]; var lines: [TextReader.Line] }

/// held: 학습에 없던 화면 모양과 글꼴
/// set: same와 mix는 학습용, new와 fresh는 기준을 정할 때, last는 마지막 시험에만 쓴다.
func make(_ id: Int, _ set: String) -> (String, Page) {
    if set == "wide" {   // last의 화면을 창처럼 늘어놓은 큰 화면. 마지막 시험에만 쓴다.
        var p = Page(UInt64(id) &+ 90_000_000, held: false, fresh: true, last: true)
        let yes = p.r.yes(), cols = p.r.int(2...3), rows = 2, spot = p.r.int(0...(cols * rows - 1)); var n = 500_000 + id * 100
        var x = CGFloat(0), y = CGFloat(0), tall = CGFloat(0), widest = CGFloat(0)
        for k in 0..<cols * rows {
            var child = make(n, "last").1; n += 1
            while child.secrets.isEmpty == (yes && k == spot) { child = make(n, "last").1; n += 1 }
            if k % cols == 0 { x = 0; y += tall; tall = 0 }
            let at = CGPoint(x: x, y: y), draws = child.draws
            p.draws.append {
                let t = NSAffineTransform(); t.translateX(by: at.x, yBy: at.y)
                NSGraphicsContext.saveGraphicsState(); t.concat(); draws.forEach { $0() }; NSGraphicsContext.restoreGraphicsState()
            }
            p.secrets += child.secrets; x += child.size.width; tall = max(tall, child.size.height); widest = max(widest, x)
        }
        p.size = CGSize(width: widest, height: y + tall)
        return ("wide-\(yes ? "yes" : "no")", p)
    }
    if set == "last" {
        var p = Page(UInt64(id) &+ 70_000_000, held: false, fresh: true, last: true)
        let yes = p.r.yes(), k = p.r.int(0...(yes ? 8 : 14))
        if yes { p.lastYes(k) } else { p.lastNo(k) }
        return ("last-\(yes ? "yes" : "no")-\(k)", p)
    }
    if set == "mix" || set == "fresh" {
        var p = Page(UInt64(id) &+ (set == "mix" ? 20_000_000 : 40_000_000), held: false, fresh: set == "fresh")
        let yes = p.r.yes()
        if set == "mix" { p.mix(yes: yes); return ("mix-\(yes ? "yes" : "no")", p) }
        let k = yes ? p.r.int(0...6) : p.r.int(0...11)
        if yes { p.freshYes(k) } else { p.freshNo(k) }
        return ("fresh-\(yes ? "yes" : "no")-\(k)", p)
    }
    let held = set == "new"
    var p = Page(UInt64(id) &+ (held ? 9_000_000 : 0), held: held)
    let positive = p.r.yes()
    if held {
        let k = positive ? p.r.int(0...5) : p.r.int(0...7)
        if positive { p.newYes(k) } else { p.newNo(k) }
        return ("new-\(positive ? "yes" : "no")-\(k)", p)
    }
    if positive {
        let k = p.r.pick(["form", "form", "detail", "env", "memo", "memo", "wifi", "recovery", "seed", "bare", "suggest", "keyPage"])
        switch k {
        case "form": p.form(shown: true)
        case "detail": p.detail(shown: true)
        case "env": p.env(real: true)
        case "memo": p.memo(secretLine: true)
        case "wifi": p.wifi(shown: true)
        case "recovery": p.recovery()
        case "seed": p.seed()
        case "bare": p.bare()
        case "suggest": p.suggest()
        default: p.keyPage(real: true)
        }
        return (k + "-yes", p)
    }
    let k = p.r.pick(["form", "detail", "env", "memo", "memo", "wifi", "keyPage", "git", "code", "code", "receipt", "article", "table", "shapes", "files"])
    switch k {
    case "form": p.form(shown: false)
    case "detail": p.detail(shown: false)
    case "env": p.env(real: false)
    case "memo": p.memo(secretLine: false)
    case "wifi": p.wifi(shown: false)
    case "keyPage": p.keyPage(real: false)
    case "git": p.git()
    case "code": p.code()
    case "receipt": p.receipt()
    case "article": p.article()
    case "table": p.table()
    case "shapes": p.shapes()
    default: p.files()
    }
    return (k + "-no", p)
}
