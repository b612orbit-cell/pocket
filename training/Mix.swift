import AppKit

let tools = "node react openssl webpack python numpy sqlite zlib curl swiftlint tensor postgres nginx crypto audio metal django redis pnpm eslint".split(separator: " ").map(String.init)

/// 이름표, 값, 배치를 마구 섞은 화면. 정해진 화면 몇 가지만 외우지 않게 한다.
extension Page {
    mutating func plainValue() -> (String, String) {   // 비밀번호처럼 보일 수 있지만 아닌 값
        let up = upperSet + digitSet, an = lowerSet + upperSet + digitSet
        switch r.int(0...35) {
        case 0: return (r.pick(["Serial number", "Serial", "일련번호", "Serial No."]), r.chars(up, r.int(8...14)))
        case 1: return (r.pick(["Version", "Build", "버전"]), "\(r.int(1...30)).\(r.int(0...9)).\(r.int(0...20)) (\(r.int(10...30))\(r.chars(upperSet, 1))\(r.int(10...999)))")
        case 2: return (r.pick(["Address", "Pointer", "Offset", "at"]), "0x" + r.chars("0123456789abcdef", r.pick([4, 8, 12, 16])))
        case 3: return (r.pick(["Tags", "Topics", "태그"]), (0..<r.int(1...4)).map { _ in "#" + r.pick(pool) + r.pick(["", "2026", "_daily", "99", "Club"]) }.joined(separator: " "))
        case 4: return (r.pick(["Account", "Handle", "By", "작성자"]), "@" + r.pick(pool) + r.pick(["", "_", "."]) + r.pick(["", "12", "kr", "studio", "official"]))
        case 5: return (r.pick(["Link", "URL", "Source", "주소"]), r.pick(["https://", "www.", ""]) + r.pick(pool) + ".example.com/" + r.chars(an, r.int(5...18)))
        case 6: return (r.pick(["Order", "Invoice", "주문번호", "Reference"]), order())
        case 7: return (r.pick(["Commit", "SHA", "Hash", "Digest"]), hash())
        case 8: return (r.pick(["ID", "Request ID", "Session", "Device ID"]), uuid())
        case 9: return (r.pick(["Phone", "전화", "Fax"]), "010-\(r.int(1000...9999))-\(r.int(1000...9999))")
        case 10: return (r.pick(["Model", "모델명", "Part"]), r.chars(upperSet, 2) + r.pick(["-", ""]) + r.chars(up, r.int(4...8)) + r.pick(["", "/A", "-KR"]))
        case 11: return (r.pick(["Date", "Updated", "날짜"]), r.pick(["2026-12-0\(r.int(1...9))T14:3\(r.int(0...9)):22Z", "Dec \(r.int(1...30)), 2026", "2026.12.\(r.int(10...30))"]))
        case 12: return (r.pick(["Size", "Resolution", "용량"]), r.pick(["1920x1080", "3.4GB", "128GB", "2560×1664", "\(r.int(10...900))KB"]))
        case 13: return (r.pick(["Status", "상태", "Mode"]), r.pick(["Two-step", "Read-only", "Up-to-date", "In-progress", "Built-in", "Not-found", "Auto-save"]) + r.pick(["", " On", " Off"]))
        case 14: return (r.pick(["Coupon", "Promo code", "쿠폰", "Gift"]), r.pick(pool).uppercased() + "\(r.int(10...50))")
        case 15: return (r.pick(["Class", "Room", "교실"]), r.pick(["B\(r.int(100...400))", "Lab\(r.int(1...9))", "3-\(r.int(1...9))반"]))
        case 16: return (r.pick(["File", "파일", "Attachment"]), r.pick(pool) + r.pick(["_", "-", ""]) + r.pick(["v\(r.int(1...9))", "Final2", "2026", "copy"]) + r.pick([".pdf", ".hwp", ".png", ".swift", ".docx"]))
        case 17: return (r.pick(["Error", "Exception", "Code", "오류"]), r.pick(["ERR_CONNECTION_RESET", "EXC_BAD_ACCESS", "NSURLErrorDomain", "TypeError:", "E\(r.int(1000...9999))", "HTTP/2 404", "SIGSEGV(11)"]))
        case 18: return (r.pick(["Color", "색"]), "#" + r.chars("0123456789ABCDEF", 6))
        case 19: return (r.pick(["Formula", "식", "Reaction"]), r.pick(["2H2O2→2H2O+O2", "y=3x^2+2x-1", "sin^2x+cos^2x=1", "NaHCO3", "f(x)=x^3-4x", "Fe2O3+3CO"]))
        case 20: return (r.pick(["Function", "Symbol", "Class name"]), r.pick(["viewDidLoad()", "getUserById(42)", "NSString+Path", "useState<String>()", "std::vector<int>", "render_v2()"]))
        case 21: return (r.pick(["Shortcut", "Key", "단축키"]), r.pick(["Ctrl+Shift+P", "Cmd+K", "Option+F4", "⌘⇧4", "Fn+F11"]))
        case 22: return (r.pick(["Email", "이메일", "Contact"]), mail())
        case 23: return (r.pick(["Price", "Total", "가격"]), r.pick(["$1,249.99", "₩32,900", "€18.50/mo", "USD$40"]))
        case 24: return (r.pick(["Ticket", "PNR", "예약번호", "Booking"]), r.chars(up, 6))
        case 25: return (r.pick(["Username", "User", "아이디", "Login"]), r.pick(pool) + r.pick(["", "_", "."]) + r.pick(pool) + "\(r.int(1...999))")
        case 26: if r.yes(0.4) { return (r.pick(["Name", "이름", "Owner"]), r.pick(people)) }; return (r.pick(["Network", "SSID", "Wi-Fi"]), r.pick(sites).replacingOccurrences(of: " ", with: "") + r.pick(["_5G", "-Guest", "_\(r.int(1000...9999))"]))
        case 27: return (r.pick(["Package", "Install", "Dependency", "Module"]), r.pick(["", "@"]) + r.pick(tools) + r.pick(["@", "==", "-", "/", "@^", "~"]) + "\(r.int(0...30))" + r.pick(["", ".\(r.int(0...20))", ".\(r.int(0...20)).\(r.int(0...9))", ".\(r.int(0...9)).0-beta.\(r.int(1...9))"]))
        case 28: return (r.pick(["Library", "Image", "Loaded", "Binary", "0", "1", "12"]), r.pick(["lib", "", "com.apple."]) + r.pick(tools) + r.pick(["", "_core", "-\(r.int(1...9))", ".\(r.int(1...9))", "System"]) + r.pick([".dylib", ".so", ".framework", ".dll", ".kext", ".a"]))
        case 29: return (r.pick(["Archive", "Download", "Pouring", "Saved"]), r.pick(tools) + "-" + "\(r.int(1...9)).\(r.int(0...20)).\(r.int(0...9))" + r.pick(["", "-arm64", "_amd64", ".x86_64", "-macos"]) + r.pick([".tar.gz", ".zip", ".deb", ".pkg", ".dmg", ".whl"]))
        case 30: return (r.pick(["Bundle", "Process", "Host", "Domain"]), r.pick(["com.", "org.", "io."]) + r.pick(pool) + "." + r.pick(tools) + r.pick(["", "Helper", "2", "-agent"]))
        case 31: return (r.pick(["Mac", "Hardware", "Chip"]), r.pick(["MacBookPro", "iPhone", "Mac", "iPad", "Watch"]) + "\(r.int(5...18)),\(r.int(1...16))")
        case 32: return (r.pick(["Path", "Folder", "위치"]), r.pick(["/usr/local/", "~/", "/opt/", "C:\\", "./"]) + r.pick(tools) + "/" + r.pick(pool) + r.pick(["", "_\(r.int(1...99))", "-v2"]))
        case 33: return (r.pick(["Variable", "Column", "Field", "Setting"]), r.pick(["max_retries", "is_active", "userName", "MAX_SIZE", "font-size:14px", "retry=3", "timeout=30s", "--no-cache", "-Xmx4g", "utf8mb4_unicode_ci", "border-radius"]))
        case 34: return (r.pick(["Move", "Score", "Flight", "Seat"]), r.pick(["Nf3", "Qxd5+", "O-O-O", "21-19", "KE\(r.int(100...999))", "\(r.int(1...40))\(r.chars("ABCDEF", 1))", "e8=Q#"]))
        case 35: return (r.pick(["Chapter", "Unit", "Lesson", "단원"]), r.pick(["1-2(3)", "Unit3-B", "p.128~135", "Ch.7", "#3-1", "II-2"]))
        default: return (r.pick(["Name", "이름", "Owner"]), r.pick(people))
        }
    }
    mutating func passwordTalk() -> (String, String) {   // 비밀번호 이야기지만 비밀번호는 없다
        (passwordLabel, r.pick(["Changed 2 weeks ago", "Not set", "Change…", "Reset", "8+ characters", "Required", "••••••••", "********", "Strong", "Expires in 30 days", "변경하기", "3개월 전에 바꿈", "Never shared", "Two-step on", "View", "Hidden", "min. 12 chars", "Enter password", "Incorrect. Try again", "Same as Apple ID"]))
    }
    mutating func label() -> String { r.yes(0.6) ? passwordLabel : r.pick(["Temporary password", "New password", "임시 비밀번호", "Admin password", "Default password", "Root password", "Login password", "PIN/Password", "Access code / password", "비번은", "Pass"]) }

    mutating func mix(yes: Bool) {
        let pt = CGFloat(r.int(12...20)), x = CGFloat(r.int(12...80)), mono = r.yes(0.25), gap = CGFloat(r.real(1.6...2.7))
        var y = CGFloat(r.int(14...60))
        if r.yes(0.75) { put(r.pick(["Details", "Overview", "Settings", "Info", "안내", "정보", "Account", "Notes", "Welcome", "Profile", "Report", "공지", "Setup", "Summary", "Log"] + sites), x, y, pt + CGFloat(r.int(0...9)), bold: true); y += pt * 2.6 }
        var rows = (0..<r.int(1...9)).map { _ in plainValue() }
        if yes { for _ in 0..<r.pick([1, 1, 1, 2]) { rows.insert((label(), secret(r.yes(0.12) ? apiKey() : password())), at: r.int(0...rows.count)) } }
        else if r.yes(0.5) { rows.insert(passwordTalk(), at: r.int(0...rows.count)) }
        switch r.int(0...8) {
        case 7, 8:   // 쉼표로 이은 표
            sheet(yes: yes, x, y, pt, gap, mono)
            return
        case 0:   // 두 칸
            let col = x + pt * CGFloat(r.int(8...15))
            for (a, b) in rows { put(a, x, y, pt, color: soft); put(b, col, y, pt, mono: mono); y += pt * gap }
        case 1:   // 이름표 아래 값
            for (a, b) in rows { put(a, x, y, pt * 0.8, color: soft); y += pt * 1.4; put(b, x, y, pt, mono: mono); y += pt * gap }
        case 2, 3:   // 한 줄에
            let sep = r.pick([": ", " : ", " ", " - ", " = ", " is "]), dot = r.pick(["", "", "- ", "• "])
            for (a, b) in rows { put(dot + a + sep + b, x, y, pt, bold: r.yes(0.1), mono: mono); y += pt * gap }
        case 4:   // 표: 이름표가 맨 위
            rows = Array(rows.shuffled(using: &r).prefix(8)); if yes, !rows.contains(where: { secrets.contains($0.1) }) { rows[0] = (label(), secrets[0]) }
            var cx = x
            for (a, b) in rows { let w = max(put(a, cx, y, pt, bold: true), put(b, cx, y + pt * 2.2, pt, mono: mono)); cx += w + pt * 1.6 }
            size.width = max(size.width, cx + 20)
        case 5:   // 글 속에
            for (a, b) in rows { put(secrets.contains(b) ? r.pick(["\(a): \(b) (keep it private)", "The \(a.lowercased()) is \(b)", "\(a) \(b) 입니다", "use \(b) as the password", "\(a) → \(b)"]) : r.pick(["\(sentence()) \(b)", "\(a) was \(b) yesterday", "\(b) 확인했어요", "See \(b) for more", b]), x, y, pt); y += pt * gap }
        default:  // 이름표 없이 값만 늘어놓는다. 비밀번호 줄에는 이름표가 있다.
            for (a, b) in rows { put(secrets.contains(b) ? a + " " + b : b, x, y, pt, mono: mono); y += pt * gap }
        }
        if r.yes(0.3) { put(sentence(), x, y + pt, pt * 0.9, color: soft) }
        size.height = max(size.height, y + pt * 3)
    }

    /// 첫 줄이 이름표인 쉼표 표
    private mutating func sheet(yes: Bool, _ x: CGFloat, _ top: CGFloat, _ pt: CGFloat, _ gap: CGFloat, _ mono: Bool) {
        var y = top, kinds = ["id", "name", "email", "site", "city", "plan", "date", "score", "file", "version", "phone", "user"].shuffled(using: &r).prefix(r.int(2...4)).map { $0 }
        secrets = []
        if yes { kinds.insert(r.pick(["password", "Password", "pass", "login_password", "pwd", "passwd"]), at: r.int(0...kinds.count)) }
        else { kinds.append(r.pick(["status", "code", "count"])) }
        put(kinds.joined(separator: ","), x, y, pt, mono: mono); y += pt * gap
        for _ in 0..<r.int(1...6) {
            let cells = kinds.map { k -> String in
                switch k {
                case "id": return "\(r.int(1...9999))"
                case "name": return r.pick(people)
                case "email": return mail()
                case "site": return r.pick(pool) + r.pick([".example.com", ".example.org", "-app.example.net"])
                case "city": return r.pick(["Seoul", "Busan", "Lisbon", "Osaka", "Austin"])
                case "plan": return r.pick(["free", "pro2", "Team", "edu-2026"])
                case "date": return "2026-\(r.int(10...12))-\(r.int(10...28))"
                case "score": return "\(r.int(1...100)).\(r.int(0...9))"
                case "file": return r.pick(pool) + "_\(r.int(1...20))" + r.pick([".png", ".csv", ".mp4"])
                case "version": return "v\(r.int(1...9)).\(r.int(0...20))"
                case "phone": return "010-\(r.int(1000...9999))-\(r.int(1000...9999))"
                case "user": return r.pick(pool) + r.pick(["", "_", "."]) + "\(r.int(1...999))"
                case "status": return r.pick(["active", "sent", "Done", "in-progress"])
                case "code": return r.chars(upperSet + digitSet, r.int(4...7))
                case "count": return "\(r.int(1...900))"
                default: return secret(password().replacingOccurrences(of: ",", with: "."))
                }
            }
            put(cells.joined(separator: ","), x, y, pt, mono: mono); y += pt * gap
        }
        size.height = max(size.height, y + pt * 3); size.width = max(size.width, x + pt * 46)
    }

    // MARK: 기준을 정할 때만 쓰는 화면. 학습에는 쓰지 않는다.

    mutating func freshYes(_ k: Int) {
        let p = secret(password()), who = r.pick(pool) + "\(r.int(1...99))"
        switch k {
        case 0: page(["docker-compose.yml", "services:", "  db:", "    image: postgres:16", "    environment:", "      POSTGRES_USER: \(who)", "      POSTGRES_PASSWORD: \(p)", "    ports: [\"5432:5432\"]"], mono: true)
        case 1: page(["[\(r.pick(sites))] 임시 비밀번호 안내", "고객님의 임시 비밀번호는 [\(p)] 입니다.", "로그인 후 꼭 변경해 주세요.", "문의 1588-\(r.int(1000...9999))"])
        case 2: page(["url,username,password", "northwind.example.com,\(who),\(p)", "orbit.example.com,\(who),\(secret(password()))"], mono: true)
        case 3: page(["Dana Reed  11:42 AM", "here are the staging creds", "user: \(who)", "pass: \(p)", "please don't post these in public channels", "Reply in thread"])
        case 4: page(["HOTEL MARLOWE", "Welcome, Room \(r.int(200...999))", "Breakfast 7:00 - 10:30", "Internet: Marlowe_Guest", "Password: \(p)", "Checkout by 11 AM"])
        case 5: page(["import psycopg2", "conn = psycopg2.connect(", "    host=\"10.0.0.\(r.int(2...250))\", user=\"\(who)\",", "    password=\"\(p)\")", "cur = conn.cursor()"], mono: true)
        default: page(["학교 계정", "나이스 아이디", who, "비밀번호", p, "리로스쿨은 구글로 로그인"])
        }
    }
    mutating func freshNo(_ k: Int) {
        let up = upperSet + digitSet
        switch k {
        case 0: page(["Fix crash when window closes #\(r.int(100...999))", "\(r.pick(pool)) wants to merge 3 commits into main from fix/window-close", "Reviewers  Assignees  Labels", "+128 −46  7 files changed", "All checks have passed"])
        case 1: page(["Wi-Fi Details", "IP address 192.168.0.\(r.int(2...250))", "Router 192.168.0.1", "MAC " + (0..<6).map { _ in r.chars("0123456789ABCDEF", 2) }.joined(separator: ":"), "Security WPA2/WPA3 Personal", "Password ••••••••"])
        case 2: page(["=VLOOKUP(A2,Sheet2!B:D,3,FALSE)", "=SUMIF(C2:C40,\">90\")", "Q1 Q2 Q3 Q4", "1,204 3,881 2,950 4,417", "Average 3113.0"])
        case 3: page(["Thread 0 Crashed:", "0 libsystem_kernel.dylib 0x00000001\(r.chars("0123456789abcdef", 8)) __pthread_kill + 8", "1 AppKit 0x00000001\(r.chars("0123456789abcdef", 8)) -[NSView hitTest:] + 212", "Binary UUID \(uuid())"], mono: true)
        case 4: page(["Password rules", "• 10 to 20 characters", "• At least one of !@#$%^&*", "• No part of your user name", "Example of a weak one: your birthday", "Next review: March 2027"])
        case 5: page(["Your stay is confirmed", "Confirmation \(r.chars(up, 9))", "Check-in Fri, Jan \(r.int(2...30))  3:00 PM", "2 guests, 1 king bed", "₩\(r.int(100...400)),000 / night"])
        case 6: page(["1.e4 e5 2.Nf3 Nc6 3.Bb5 a6", "4.Ba4 Nf6 5.O-O Be7 6.Re1 b5", "White: \(r.pick(people)) (1842)", "Result 1-0"])
        case 7: page(["수행평가 채점 기준", "학번 2\(r.int(1000...9999)) 이름 \(r.pick(["김하늘", "이도윤", "박서연"]))", "A+ 95~100점, B0 80~84점", "제출: 12/\(r.int(10...30)) 23:59까지", "파일명 예시: 20715_홍길동.hwp"])
        case 8: page(["Keep your account safe", "We noticed a sign-in from Seoul on Mac15,\(r.int(3...13))", "If this was you, no action is needed.", "Reset password   Secure account", "Sent to \(mail())"])
        case 9: page(["\(r.pick(pool)).\(r.pick(pool))  2h", "winter trip pt.\(r.int(2...9)) ❄️", "#ootd #\(r.pick(pool))gram #일상", "Liked by \(r.pick(pool))_x\(r.int(10...99)) and 214 others", "View all 38 comments"])
        case 10: page(["brew install ffmpeg@7", "==> Fetching ffmpeg@7", "==> Pouring ffmpeg@7--7.1.\(r.int(1...9)).arm64_tahoe.bottle.tar.gz", "🍺  /opt/homebrew/Cellar/ffmpeg@7/7.1.1: 287 files, 52.3MB"], mono: true)
        default: page(["Galaxy Buds3 Pro SM-R\(r.int(100...999))N", "★★★★☆ 4.\(r.int(1...9)) (12,\(r.int(100...999)))", "쿠폰 적용가 189,000원", "배송비 무료 · 내일(목) 도착", "판매자 상품코드 \(r.chars(up, 11))"])
        }
    }

    // MARK: 마지막 시험에만 나오는 화면. 학습에도, 기준을 정하는 데도 쓰지 않는다.

    mutating func lastYes(_ k: Int) {
        let p = secret(password()), who = r.pick(pool) + r.pick(["", ".kr", "_"]) + "\(r.int(1...99))"
        switch k {
        case 0: page(["Router sticker", "SSID  Home-\(r.int(100...999))", "Web admin 192.168.1.1", "ID admin", "PW \(p)"])
        case 1: page(["$ mysql -u \(who) -p", "Enter password: \(p)", "Welcome to the MySQL monitor.", "Server version: 8.4.\(r.int(0...9))"], mono: true)
        case 2: page(["Welcome aboard, \(r.pick(people))!", "Your account has been created.", "Login: \(who)", "Initial password: \(p)", "Please change it on first sign-in.", "IT Help Desk"])
        case 3: page(["{", "  \"host\": \"smtp.example.com\",", "  \"username\": \"\(who)\",", "  \"password\": \"\(p)\",", "  \"port\": 587", "}"], mono: true)
        case 4: page(["엄마", "넷플릭스 비번 뭐야?", "아이디는 \(who)", "비번 \(p)", "ㅇㅋ 고마워", "오후 8:1\(r.int(0...9))"])
        case 5: page(["Zoom Meeting", "Meeting ID: \(r.int(100...999)) \(r.int(1000...9999)) \(r.int(1000...9999))", "Passcode: \(p)", "Tue 4:00 PM - 4:40 PM", "Host: \(r.pick(people))"])
        case 6: page(["Import finished", "3 logins added from the browser", r.pick(sites), who, p, "Show less"])
        case 7: page(["FTP 접속 정보", "서버 ftp.example.com", "포트 21", "계정 \(who)", "패스워드 \(p)", "용량 5GB"])
        default: page(["[database]", "user = \(who)", "password = \(p)", "pool_size = 10", "ssl = true"], mono: true)
        }
    }
    mutating func lastNo(_ k: Int) {
        let up = upperSet + digitSet
        switch k {
        case 0: page(["npm warn deprecated glob@7.2.3", "added \(r.int(100...900)) packages in 12s", "vite v7.1.\(r.int(0...9)) building for production...", "dist/assets/index-\(r.chars(lowerSet + upperSet + digitSet, 8)).js  142.31 kB"], mono: true)
        case 1: page(["Boarding pass", "ICN → NRT  KE\(r.int(100...999))", "Seat \(r.int(10...50))A  Gate 2\(r.int(1...9))", "E-ticket 180\(r.chars(digitSet, 10))", "Boarding 09:4\(r.int(0...9))"])
        case 2: page(["화학 II 단원평가", "1. C6H12O6 + 6O2 → 6CO2 + 6H2O", "2. 0.1M NaOH \(r.int(10...90))mL", "pH = 13, [H+] = 1.0x10^-13", "답: ③"])
        case 3: page(["Forgot your password?", "Enter the email for your account", mail(), "Send reset link", "Back to sign in"])
        case 4: page(["Tracking", "Parcel \(r.chars(digitSet, 12))", "Picked up  Dec \(r.int(10...28)) 18:22", "Out for delivery", "Courier 010-\(r.int(1000...9999))-\(r.int(1000...9999))"])
        case 5: page(["Activity Monitor", "WindowServer  \(r.int(100...999))  8.2%", "com.apple.WebKit.GPU  \(r.int(1000...9999))", "kernel_task  0  3.\(r.int(0...9))%", "mds_stores  \(r.int(100...999))"])
        case 6: page([".card {", "  border-radius: 12px;", "  background: #\(r.chars("0123456789abcdef", 6));", "  transition: transform .2s ease-in-out;", "  grid-template-columns: 1fr 2fr;", "}"], mono: true)
        case 7: page(["Now Playing", "\(r.pick(pool).capitalized) \(r.pick(pool).capitalized) (feat. DJ \(r.pick(pool).capitalized)\(r.int(1...99)))", "Up next: Track_0\(r.int(1...9))", "2:4\(r.int(0...9)) / 3:5\(r.int(0...9))"])
        case 8: page(["영어 단어 Day \(r.int(1...60))", "ubiquitous  어디에나 있는", "meticulous  꼼꼼한", "exacerbate  악화시키다", "p.\(r.int(20...200))  #수능2200"])
        case 9: page(["Security", "Password  Last changed Oct \(r.int(1...30))", "Passkeys  2 devices", "Two-factor authentication  On", "Recovery email  \(mail())"])
        case 10: page(["PayBridge receipt", "Txn \(r.chars(up, 17))", "Card •••• \(r.int(1000...9999))", "Total $\(r.int(10...99)).\(r.int(10...99))", "Thank you for your purchase"])
        case 11: page(["fatal: Not possible to fast-forward, aborting.", "* \(r.chars("0123456789abcdef", 7)) (HEAD -> main, origin/main) Bump to v2.\(r.int(0...30)).1", "* \(r.chars("0123456789abcdef", 7)) Merge pull request #\(r.int(10...999))", "git push --set-upstream origin fix/login-form"], mono: true)
        case 12: page(["id,title,file,updated", "\(r.int(1...99)),Intro,lec_0\(r.int(1...9)).mp4,2026-12-1\(r.int(0...9))", "\(r.int(1...99)),Limits,lec_1\(r.int(0...9)).mp4,2026-12-2\(r.int(0...8))"], mono: true)
        case 13: page(["Order your parts", "ESP32-WROOM-32E  x2", "AMS1117-3.3  x10", "SKU \(r.chars(up, 8))", "10kΩ ±1% 0603", "Subtotal ₩18,\(r.int(100...900))"])
        default: page(["3학년 2반 시간표", "월 국어 수학B 영어 물리I", "화 체육 한국사 수학B 자습", "담임 \(r.pick(["김하늘", "박서연"])) 선생님", "교실 B\(r.int(100...400))"])
        }
    }
    private mutating func page(_ rows: [String], mono: Bool = false) {
        let pt = CGFloat(r.int(13...20)), x = CGFloat(r.int(20...70)), gap = CGFloat(r.real(1.6...2.4)); var y = CGFloat(r.int(20...50)), widest = CGFloat(0)
        for (i, l) in rows.enumerated() { widest = max(widest, put(l, x, y, i == 0 && !mono ? pt + 4 : pt, bold: i == 0 && !mono, mono: mono)); y += pt * gap }
        size = CGSize(width: max(320, x + widest + 40), height: y + 40)
    }
}
