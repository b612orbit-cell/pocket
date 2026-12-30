import AppKit
import UserNotifications

// MARK: - 새 버전 알림

/// 켠 사람에게만 새 버전이 나왔다고 알려 준다. 꺼져 있으면 인터넷에 접속하지 않고, 켜져 있어도 내려받거나 설치하지 않는다.
/// 앱에서 인터넷을 쓰는 곳은 이 파일뿐이다.
@MainActor final class Updates: NSObject, ObservableObject {
    /// 공개 저장소. 옮기면 여기만 바꾼다.
    nonisolated static let repo = "b612orbit-cell/pocket"
    nonisolated static let page = URL(string: "https://github.com/\(repo)/releases/latest")!

    @Published private(set) var on: Bool
    /// 지금 쓰는 것보다 새로운 버전. 없으면 nil.
    @Published private(set) var newer: String?
    /// 시스템 설정에서 Pocket의 알림이 막혀 있는지.
    @Published private(set) var blocked = false

    private let store: UserDefaults
    private let current: String
    private let fetch: () async throws -> String?
    private let alerts: Alerts
    private let clock: () -> Date
    private var timer: Timer?
    private var work: Task<Void, Never>?

    init(store: UserDefaults = .standard,
         current: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0",
         alerts: Alerts? = nil, clock: @escaping () -> Date = { Date() },
         fetch: @escaping () async throws -> String? = { try await Updates.latest() }) {
        self.store = store; self.current = current; self.alerts = alerts ?? SystemAlerts(); self.clock = clock; self.fetch = fetch
        on = store.bool(forKey: "updateAlerts")
        super.init()
        if on { newer = Self.newer(store.string(forKey: "latestVersion"), than: current) }
    }

    /// 앱이 켜질 때 한 번 부른다. 꺼져 있으면 알림을 눌렀을 때 받을 준비만 한다.
    func start() {
        alerts.prepare()
        if on { watch() }
    }
    func turn(_ value: Bool) {
        guard value != on else { return }
        on = value
        store.set(value, forKey: "updateAlerts")
        if value {
            Task { blocked = !(await alerts.ask()) }
            watch()
        } else {
            timer?.invalidate(); timer = nil
            work?.cancel(); work = nil
            newer = nil; blocked = false
            store.removeObject(forKey: "latestVersion"); store.removeObject(forKey: "updateChecked")
            alerts.clear()
        }
    }
    /// 설정을 열 때 알림이 막혀 있는지 다시 본다.
    func refresh() async { if on { let b = await alerts.blocked(); if on, blocked != b { blocked = b } } }

    /// 30분마다 때가 됐는지만 본다. 실제로 묻는 것은 하루에 한 번이고, 인터넷이 끊겨 있었으면 다음 차례에 다시 묻는다.
    private func watch() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1800, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkIfDue() } }
        t.tolerance = 300
        RunLoop.main.add(t, forMode: .common); timer = t
        checkIfDue()
    }
    func checkIfDue() {
        guard on, work == nil else { return }
        // 시계를 뒤로 돌렸으면 마지막으로 본 때가 앞날일 수 있다.
        if let last = store.object(forKey: "updateChecked") as? Date, (0..<86_400).contains(clock().timeIntervalSince(last)) { return }
        work = Task {
            let answer = try? await fetch()
            // 묻는 사이에 껐으면 아무것도 남기지 않는다.
            guard !Task.isCancelled else { return }
            work = nil
            guard let tag = answer else { return }
            store.set(clock(), forKey: "updateChecked")
            guard let version = Self.clean(tag) else { return }
            store.set(version, forKey: "latestVersion")
            newer = Self.newer(version, than: current)
            // 같은 버전은 한 번만 알린다.
            guard let v = newer, store.string(forKey: "updateTold") != v else { return }
            if await alerts.show(v), on { store.set(v, forKey: "updateTold") }
        }
    }

    // MARK: 버전

    /// "v1.2"나 "1.2.0"처럼 숫자로 된 것만 받는다. 다른 글자가 섞이면 버린다.
    nonisolated static func clean(_ tag: String?) -> String? {
        guard let tag, tag.range(of: #"\A[vV]?[0-9]{1,4}(\.[0-9]{1,4}){0,3}\z"#, options: .regularExpression) != nil else { return nil }
        return String(tag.drop { $0 == "v" || $0 == "V" })
    }
    nonisolated static func newer(_ tag: String?, than current: String) -> String? {
        guard let v = clean(tag), let c = clean(current) else { return nil }
        let a = v.split(separator: ".").map { Int($0)! }, b = c.split(separator: ".").map { Int($0)! }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y ? v : nil }
        }
        return nil
    }

    // MARK: 묻기

    /// GitHub에 가장 새로운 버전을 묻는다. 쿠키도 캐시도 쓰지 않고, 앱 이름 말고는 아무것도 밝히지 않는다.
    /// 인터넷이 안 되면 오류를 던지고, 대답은 왔지만 버전이 없으면 빈 글자를 돌려준다.
    nonisolated static func latest(from url: URL = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!) async throws -> String? {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil; c.urlCache = nil; c.urlCredentialStorage = nil; c.httpShouldSetCookies = false
        c.timeoutIntervalForRequest = 20; c.timeoutIntervalForResource = 30
        c.httpAdditionalHeaders = ["User-Agent": "Pocket", "Accept": "application/vnd.github+json", "Accept-Language": "en"]
        let session = URLSession(configuration: c, delegate: StayPut(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(from: url)
        struct Release: Decodable { let tag_name: String }
        guard (response as? HTTPURLResponse)?.statusCode == 200, let r = try? JSONDecoder().decode(Release.self, from: data) else { return "" }
        return r.tag_name
    }
}

/// 다른 곳으로 넘기려 하면 따라가지 않는다.
private final class StayPut: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let u = request.url
        completionHandler(u?.scheme == "https" && u?.host == "api.github.com" ? request : nil)
    }
}

// MARK: - 알림

/// 알림을 띄우는 일. 시험할 때는 가짜로 바꾼다.
@MainActor protocol Alerts {
    func prepare()
    func ask() async -> Bool
    func blocked() async -> Bool
    func show(_ version: String) async -> Bool
    func clear()
}

@MainActor final class SystemAlerts: NSObject, Alerts, UNUserNotificationCenterDelegate {
    private static let id = "new-version"
    /// 앱 꾸러미 밖에서 부르면 멈추므로 확인하고 쓴다.
    private var center: UNUserNotificationCenter? { Bundle.main.bundleURL.pathExtension == "app" ? .current() : nil }

    func prepare() { center?.delegate = self }
    func ask() async -> Bool { (try? await center?.requestAuthorization(options: [.alert])) ?? false }
    func blocked() async -> Bool { await center?.notificationSettings().authorizationStatus == .denied }
    func show(_ version: String) async -> Bool {
        guard let center, await ask() else { return false }
        let c = UNMutableNotificationContent()
        c.title = L("Pocket \(version) is out")
        c.body = L("Click to see it on GitHub.")
        return (try? await center.add(UNNotificationRequest(identifier: Self.id, content: c, trigger: nil))) != nil
    }
    func clear() { center?.removeDeliveredNotifications(withIdentifiers: [Self.id]) }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list] }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        guard r.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        await MainActor.run { _ = NSWorkspace.shared.open(Updates.page) }
    }
}
