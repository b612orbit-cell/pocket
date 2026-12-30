import AppKit
import WidgetKit

/// 앱이 위젯에 알려 주는 것은 Keep Awake 상태와 고른 언어뿐이다. 복사한 내용은 절대 넣지 않는다.
struct AwakeState: Equatable {
    var on = false
    var until: Date?

    /// Info.plist에 적힌 공유 자리. 시험용 빌드에는 없으므로 아무것도 쓰지 않는다.
    static var box: UserDefaults? {
        (Bundle.main.object(forInfoDictionaryKey: "PocketGroup") as? String).flatMap { UserDefaults(suiteName: $0) }
    }
    func save() {
        guard let box = Self.box else { return }
        box.set(on, forKey: "awake"); box.set(until, forKey: "until"); box.set(Int(getpid()), forKey: "pid")
        WidgetCenter.shared.reloadAllTimelines()
    }
    /// 위젯도 같은 언어로 나오게 한다.
    static func share(language: String?) {
        guard let box, box.string(forKey: "language") != language else { return }
        box.set(language, forKey: "language")
        WidgetCenter.shared.reloadAllTimelines()
    }
    static func read(at now: Date = Date()) -> AwakeState {
        guard let box, box.bool(forKey: "awake") else { return AwakeState() }
        // 앱이 갑자기 꺼졌으면 Mac은 이미 깨어 있지 않다.
        guard NSRunningApplication(processIdentifier: pid_t(box.integer(forKey: "pid"))) != nil else { return AwakeState() }
        let until = box.object(forKey: "until") as? Date
        if let until, until <= now { return AwakeState() }
        return AwakeState(on: true, until: until)
    }
}

/// 위젯을 눌렀을 때 앱이 할 일.
enum WidgetAction: String {
    case open, grab, hour, twoHours = "two-hours", off
    static let scheme = "local-pocket"
    var url: URL { URL(string: "\(Self.scheme)://\(rawValue)")! }
    init?(_ url: URL) {
        guard url.scheme == Self.scheme, let a = WidgetAction(rawValue: url.host() ?? "") else { return nil }
        self = a
    }
}
