import Foundation
import CoreGraphics

/// 이미지에 비밀번호가 보이는지 어림한다. 글자는 Vision이 읽고, 낱말마다 비밀번호 같은지를 작은 결정 나무 묶음이 매긴다.
/// 나무는 training/의 가짜 이미지로만 학습했다. 전부 이 맥 안에서 돈다.
enum ImageSecret {
    struct Candidate {
        let text: String; var features: [Float]
        /// 몇째 줄의 몇째 글자에서 시작하는지. 덮을 자리를 찾을 때 쓴다.
        var line = 0, start = 0
    }
    struct Node { let feature: Int; let cut: Float; let left: Int; let right: Int; let value: Float }

    static func score(_ lines: [TextReader.Line]) -> Float {
        seedPhrase(lines) ? 1 : candidates(lines).map { score($0.features) }.max() ?? 0
    }
    static func score(_ f: [Float]) -> Float {
        var sum = SecretTrees.base
        for tree in SecretTrees.trees {
            var i = 0
            while tree[i].feature >= 0 { i = f[tree[i].feature] <= tree[i].cut ? tree[i].left : tree[i].right }
            sum += tree[i].value
        }
        return 1 / (1 + exp(-sum))
    }
    static func likely(_ lines: [TextReader.Line]) -> Bool { score(lines) >= SecretTrees.threshold }

    /// 지갑의 복구 문구: 짧은 소문자 낱말 12개나 24개. 번호가 1부터 이어지거나, 이름표 아래에 낱말만 이어질 때만 본다.
    static func seedPhrase(_ lines: [TextReader.Line]) -> Bool {
        // 복구 문구에는 쓰이지 않는 흔한 낱말. 이게 끼면 보통 글이다.
        let common: Set<String> = ["the", "and", "are", "was", "for", "with", "your", "from", "have", "has", "our", "were", "been", "its", "not", "please"]
        func word(_ t: Substring) -> Bool { (3...8).contains(t.count) && t.allSatisfy { $0.isASCII && $0.isLowercase } && !common.contains(String(t)) }
        func number(_ t: Substring) -> Int? { Int(t.trimmingCharacters(in: CharacterSet(charactersIn: ".):#"))).flatMap { (1...24).contains($0) ? $0 : nil } }
        let title = lines.contains { has($0.text.lowercased(), seedWords) }
        var numbers: Set<Int> = [], run = 0, longest = 0, words = 0, alone: [(CGRect, Int)] = [], bare: [CGRect] = []
        for line in lines.prefix(400) {
            // "1.apple"처럼 붙어 읽힌 것도 나눈다.
            let parts = line.text.replacingOccurrences(of: #"\b(\d{1,2})[.):]\s*(?=[a-z])"#, with: "$1 ", options: .regularExpression).split(whereSeparator: \.isWhitespace)
            words += parts.count
            let pure = parts.allSatisfy { word($0) || number($0) != nil }
            guard pure else { run = 0; continue }
            for (k, p) in parts.enumerated() {
                if word(p) { run += 1; longest = max(longest, run) }
                if let n = number(p) { if k + 1 < parts.count { if word(parts[k + 1]) { numbers.insert(n) } } else if parts.count == 1 { alone.append((line.box, n)) } }
            }
            if parts.count == 1, word(parts[0]) { bare.append(line.box) }
        }
        // 번호와 낱말이 따로 읽혔을 때: 바로 오른쪽 낱말과 짝짓는다.
        for (box, n) in alone where bare.contains(where: { abs($0.midY - box.midY) < box.height * 0.7 && $0.minX >= box.maxX - 0.005 && $0.minX - box.maxX < 0.06 }) { numbers.insert(n) }
        let row = numbers.filter { $0 <= 12 }.count
        return row >= 10 || title && (row >= 6 || longest >= 10) || longest >= 12 && longest * 10 >= words * 7
    }

    // MARK: 이름표

    private static let passwordWords = ["password", "passwd", "passcode", "passphrase", "비밀번호", "비번", "패스워드", "암호", "pwd", "contraseña", "パスワード", "バスワード", "密码",
                                        "contrasena", "密碼", "口令", "暗証番号", "senha", "palavra-passe", "passwort", "kennwort", "mot de passe", "parola d'ordine", "parola d’ordine", "пароль", "kata sandi"]
    private static let keyWords = ["api key", "api_key", "apikey", "api-key", "secret", "access token", "access_token", "auth_token", "token", "private key", "private_key", "access key", "access_key", "credential", "시크릿", "토큰", "비밀 키", "비밀키",
                                   "密钥", "密鑰", "金鑰", "令牌", "トークン", "シークレット", "токен", "секретный ключ", "clave secreta", "chave secreta", "clé secrète", "chiave segreta", "kunci rahasia", "geheimer schlüssel"]
    private static let codeWords = ["recovery code", "backup code", "recovery key", "복구 코드", "백업 코드", "복구 키", "복구코드", "백업코드", "one-time codes",
                                    "恢复代码", "恢复码", "备用验证码", "復原碼", "備用碼", "リカバリーコード", "バックアップコード", "código de recupera", "code de récupération", "code de secours", "wiederherstellungscode", "codice di recupero", "код восстановления", "резервный код", "kode pemulihan"]
    private static let seedWords = ["seed phrase", "recovery phrase", "secret phrase", "복구 문구", "시드 문구", "니모닉", "mnemonic"]
    private static let harmless = ["order", "tracking", "commit", "serial", "version", "build", "model", "invoice", "ticket", "coupon", "promo", "sku", "item", "reference", "booking", "flight",
                                   "주문", "운송장", "송장", "버전", "일련번호", "모델", "쿠폰", "예약", "상품", "품번", "접수", "학번", "email", "e-mail", "이메일", "username", "user name", "아이디", "hash", "sha", "isbn", "doi", "id",
                                   "用户名", "用戶名", "使用者名稱", "帐号", "帳號", "ユーザー名", "usuario", "usuário", "identifiant", "nom d'utilisateur", "benutzername", "nome utente", "nama pengguna", "имя пользователя", "логин",
                                   "邮箱", "郵箱", "郵件", "メール", "correo", "почта", "订单", "訂單", "单号", "單號", "注文", "追跡", "pedido", "seguimiento", "rastreamento", "numéro de commande", "suivi", "bestellnummer", "sendungsnummer", "numero ordine", "tracciamento", "заказ", "отслежив", "pesanan", "nomor resi",
                                   "版本", "バージョン", "versión", "versão", "версия", "序列号", "序號", "シリアル", "número de serie", "número de série", "numéro de série", "seriennummer", "серийный", "nomor seri", "型号", "型號", "型番"]

    private static func has(_ s: String, _ words: [String]) -> Bool { words.contains { s.contains($0) } }
    /// 짧은 이름표는 낱말로 딱 떨어질 때만 본다.
    private static func short(_ s: String, _ words: Set<String>) -> Bool {
        s.split { !$0.isLetter }.contains { words.contains(String($0)) }
    }
    static func passwordLabel(_ s: String) -> Bool { has(s, passwordWords) || short(s, ["pw", "pass", "pin", "clave", "mdp"]) }
    static func keyLabel(_ s: String) -> Bool { has(s, keyWords) }
    private static func harmlessLabel(_ s: String) -> Bool {
        harmless.contains { $0.count > 3 || !$0.allSatisfy(\.isASCII) ? s.contains($0) : false } || short(s, ["id", "sha", "sku", "doi"])
    }

    // MARK: 후보와 특징

    static let names = ["length", "digits", "uppers", "lowers", "symbols", "switches", "vowels", "digitsOnly", "hexOnly", "address", "masked", "placeholder", "prefix", "wordlike", "groups",
                        "linePassword", "lineKey", "lineHarmless", "lineGap", "linePunct", "leftPassword", "leftKey", "leftHarmless", "abovePassword", "aboveKey", "aboveHarmless", "aboveGap", "headPassword",
                        "codes", "twins", "seed", "numbered", "alone", "lineWords", "lineCount", "anyPassword", "codeLine", "textLooksLike", "sentence", "quoted", "assigned", "tag", "pointer", "joined", "file", "package", "column"]

    static func candidates(_ lines: [TextReader.Line]) -> [Candidate] {
        let lines = Array(lines.prefix(400))
        let lower = lines.map { $0.text.lowercased() }
        let anyPassword: Float = lower.contains(where: passwordLabel) ? 1 : 0
        let anyCodes = lower.contains { has($0, codeWords) }
        let allWords = lines.flatMap { $0.text.split(whereSeparator: \.isWhitespace) }
        var shapes: [String: Int] = [:]
        for w in allWords { shapes[shape(w), default: 0] += 1 }

        // 쉼표로 이은 표의 이름표 줄
        let heads: [(Int, [String])] = lines.indices.compactMap { i in
            let c = Array(lower[i]), f = commas(c).map { String(c[$0.0..<$0.1]) }
            return f.count > 2 && f.allSatisfy { $0.count < 24 } && f.contains { passwordLabel($0) || keyLabel($0) } && !c.contains(where: \.isNumber) ? (i, f) : nil
        }
        // 이름표가 있는 줄만 추려 둔다.
        let labels = lines.indices.filter { passwordLabel(lower[$0]) || keyLabel(lower[$0]) || harmlessLabel(lower[$0]) }
        var out: [Candidate] = []
        for (i, line) in lines.enumerated() {
            let text = line.text, chars = Array(text)
            guard !chars.isEmpty else { continue }
            var pieces: [(Int, Int)] = [], start = 0
            for k in 0...chars.count where k == chars.count || chars[k].isWhitespace {
                if k > start { pieces += apart(chars, start, k) }
                start = k + 1
            }
            // KEY=값, "key": "값"처럼 붙어 있으면 값만 떼어 본다.
            var spans: [(Int, Int)] = [], columns: [Int: Float] = [:]
            // 쉼표로 이은 표: 위에 이름표 줄이 있으면 칸을 맞춰 본다.
            let fields = commas(chars), header = fields.count > 2 ? heads.last { $0.0 < i && $0.1.count == fields.count }?.1 : nil
            if let header {
                pieces = fields
                for (k, f) in fields.enumerated() { columns[f.0] = passwordLabel(header[k]) || keyLabel(header[k]) ? 1 : -1 }
            } else {
                pieces = pieces.flatMap { p -> [(Int, Int)] in
                    let c = commas(Array(chars[p.0..<p.1])); return c.count > 2 ? c.map { ($0.0 + p.0, $0.1 + p.0) } : [p]
                }
            }
            for (a, b) in pieces {
                let part = chars[a..<b]
                if let cut = part.firstIndex(where: { $0 == "=" || $0 == ":" || $0 == "：" }), cut > a, cut + 1 < b, chars[cut + 1] != "/", chars[cut + 1] != "=" {
                    spans.append((cut + 1, b))
                    if a > 0 { spans.append((a, b)) }   // 비밀번호 안에 = 가 들어 있을 수도 있다
                } else if let q = part.firstIndex(where: { "\"“'".contains($0) }), q > a, q + 1 < b { spans.append((q + 1, b)) } else { spans.append((a, b)) }
            }
            // 글자를 읽으며 비밀번호가 둘로 쪼개졌을 때: 이름표 뒤에 남은 조각을 붙여서도 본다.
            if let colon = chars.firstIndex(where: { ":=：".contains($0) }), colon + 1 < chars.count {
                let rest = pieces.filter { $0.0 > colon }
                if rest.count == 2 || rest.count == 3 { spans.append((rest[0].0, chars.count)) }
            }
            for (a, b) in spans {
                let raw = String(chars[a..<b].filter { !$0.isWhitespace })
                let t = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\"'`“”‘’,;<>()[]{}|"))
                guard t.count >= 4, t.count <= 200, t.unicodeScalars.contains(where: { $0.isASCII && CharacterSet.alphanumerics.contains($0) || "•●*·∙".unicodeScalars.contains($0) }) else { continue }
                guard !t.unicodeScalars.contains(where: { (0xAC00...0xD7A3).contains($0.value) || Glyphs.isHan($0) }) else { continue }
                let box = CGRect(x: line.box.minX + line.box.width * CGFloat(a) / CGFloat(chars.count), y: line.box.minY,
                                 width: line.box.width * CGFloat(b - a) / CGFloat(chars.count), height: line.box.height)
                var f = shapeFeatures(t)
                // 같은 줄에서 앞에 있는 말
                let before = String(chars[..<a]).lowercased(), tail = before.trimmingCharacters(in: .whitespaces)
                let near = String(before.suffix(36))
                f += [flag(passwordLabel(near)), flag(keyLabel(near)), flag(harmlessLabel(near)), Float(min(before.split(separator: " ").count, 12)),
                      flag(tail.hasSuffix(":") || tail.hasSuffix("=") || tail.hasSuffix("："))]
                // 왼쪽 칸과 바로 위
                var left: (CGFloat, Int)?, above: (CGFloat, Int)?, head = false
                for j in labels where j != i {
                    let l = lines[j].box, h = max(box.height, l.height, 0.0001)
                    if abs(l.midY - box.midY) < h * 0.7, l.maxX <= box.minX + 0.01 {
                        let d = box.minX - l.maxX
                        if left == nil || d < left!.0 { left = (d, j) }
                    }
                    let d = (l.minY - box.maxY) / h
                    if d > -0.4, l.minX < box.maxX, l.maxX > box.minX - 0.02 {
                        if d < 4.5, above == nil || d < above!.0 { above = (d, j) }
                        if lines[j].text.count < 24, passwordLabel(lower[j]) { head = true }
                    }
                }
                f += [flag(left.map { passwordLabel(lower[$0.1]) && lines[$0.1].text.count < 40 } ?? false), flag(left.map { keyLabel(lower[$0.1]) && lines[$0.1].text.count < 40 } ?? false),
                      flag(left.map { harmlessLabel(lower[$0.1]) } ?? false)]
                f += [flag(above.map { passwordLabel(lower[$0.1]) && lines[$0.1].text.count < 40 } ?? false), flag(above.map { keyLabel(lower[$0.1]) && lines[$0.1].text.count < 40 } ?? false),
                      flag(above.map { harmlessLabel(lower[$0.1]) } ?? false), above.map { Float($0.0) } ?? 9, flag(head)]
                let words = pieces.count
                f += [flag(anyCodes), Float(min(shapes[shape(Substring(t))] ?? 0, 30)), 0, 0, flag(allWords.count <= 3), Float(min(words, 20)), Float(min(lines.count, 60)), anyPassword,
                      flag(text.contains("(") && text.contains(")") || text.contains("{") || text.hasSuffix(";") || text.contains("=>")), flag(Secret.looksLike(t)),
                      flag(words >= 5 && !text.contains("=")), flag(raw.first.map { "\"'`“".contains($0) } ?? false), flag(a > 0 && "=:：".contains(chars[a - 1])),
                      flag(raw.range(of: #"^[#@][\p{L}0-9_.]+$"#, options: .regularExpression) != nil), flag(t.range(of: #"^0x[0-9A-Fa-f]+$"#, options: .regularExpression) != nil),
                      flag(t.contains("-") && t.allSatisfy { $0.isLetter || $0 == "-" }),
                      flag(t.range(of: #"^[A-Za-z0-9_+./~-]*[A-Za-z0-9_+]\.[a-z][a-z0-9]{0,8}$"#, options: .regularExpression) != nil),
                      flag(t.range(of: #"^@?[a-z0-9_./-]+(@|==|-|/)[v^~]?[0-9]+(\.[0-9a-z]+)*([-_.][A-Za-z0-9_.]+)?$"#, options: .regularExpression) != nil), columns[a] ?? 0]
                out.append(Candidate(text: t, features: f, line: i, start: a))
            }
        }
        return out
    }

    /// 중국어와 일본어는 띄어 쓰지 않아 "密码Kx7…"처럼 붙어 읽힌다. 한자나 가나 바로 뒤에 영문이나 숫자가 네 글자 넘게 이어지면 거기서 나눈다.
    private static func apart(_ c: [Character], _ from: Int, _ to: Int) -> [(Int, Int)] {
        func han(_ x: Character) -> Bool { x.unicodeScalars.contains(where: Glyphs.isHan) }
        var out: [(Int, Int)] = [], start = from
        for k in from..<to where k > start {
            let run = c[k..<to].prefix { $0.isASCII }.count
            if han(c[k - 1]), run >= 4 { out.append((start, k)); start = k }
            else if c[k - 1].isASCII, han(c[k]), k - start >= 4 { out.append((start, k)); start = k }
        }
        out.append((start, to))
        return out
    }
    private static func commas(_ c: [Character]) -> [(Int, Int)] {
        var out: [(Int, Int)] = [], start = 0
        for k in 0...c.count where k == c.count || c[k] == "," { if k > start { out.append((start, k)) }; start = k + 1 }
        return out
    }
    private static func flag(_ b: Bool) -> Float { b ? 1 : 0 }
    private static func shape(_ w: Substring) -> String {
        String(w.prefix(24).map { $0.isNumber || $0.isLetter ? "x" : $0 })
    }
    private static let prefixes = ["sk-", "sk_", "pk_", "rk_", "ghp_", "gho_", "github_pat", "glpat-", "akia", "asia", "aiza", "xoxb-", "xoxp-", "eyj", "ya29", "npm_", "sbp_", "whsec_", "hf_"]

    private static func shapeFeatures(_ t: String) -> [Float] {
        let c = Array(t), low = t.lowercased(), n = Float(c.count)
        func kind(_ x: Character) -> Int { x.isNumber ? 0 : x.isUppercase ? 1 : x.isLetter ? 2 : 3 }
        var switches: Float = 0
        for i in c.indices.dropFirst() where kind(c[i]) != kind(c[i - 1]) { switches += 1 }
        let digits = Float(c.filter(\.isNumber).count), uppers = Float(c.filter(\.isUppercase).count), lowers = Float(c.filter(\.isLowercase).count)
        let letters = uppers + lowers, vowels = Float(low.filter { "aeiou".contains($0) }.count)
        let masked = c.filter { "•●*·∙○".contains($0) }.count * 2 >= c.count
        let domain = low.range(of: #"[a-z0-9-]\.(com|net|org|io|dev|kr|co|app|js|ts|py|swift|html|css|json|png|jpg|pdf|txt|md|env|sh)\b"#, options: .regularExpression) != nil
        let address: Float = t.contains("://") || low.hasPrefix("www.") || t.contains("@") && domain ? 2 : domain || t.hasPrefix("/") || t.contains("~/") ? 1 : 0
        let holder = has(low, ["your", "example", "xxxx", "changeme", "placeholder", "process.env", "env.", "getenv", "input", "null", "none", "undefined", "required", "string", "optional", "hidden", "****", "...", "…"])
        let uuid = t.range(of: #"^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-"#, options: .regularExpression) != nil
        let hexOnly = uuid || c.count >= 6 && c.allSatisfy { $0.isHexDigit } && digits > 0 && letters > 0
        let wordlike = digits == 0 && (uppers == 0 || uppers == 1 && c[0].isUppercase || lowers == 0) && letters >= n - 1
        return [min(n, 80), digits / n, uppers / n, lowers / n, (n - digits - letters) / n, min(switches, 30) / n, letters > 0 ? vowels / letters : 0,
                flag(c.allSatisfy { $0.isNumber || "-., /:".contains($0) }), flag(hexOnly), address, flag(masked), flag(holder), flag(prefixes.contains { low.hasPrefix($0) }), flag(wordlike),
                Float(min(t.split(separator: "-").count, 8))]
    }
}
