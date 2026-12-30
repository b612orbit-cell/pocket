import SwiftUI
import os

/// 화면에 보이는 글자. 번역은 languages 폴더에 있고, 없으면 영어 그대로 나온다.
func L(_ text: String.LocalizationValue) -> String { let w = Words.now; return String(localized: text, bundle: w.bundle, locale: w.locale) }
/// 알림에 넣을 만큼만 남긴 한 줄.
func short(_ text: String, _ limit: Int) -> String { text.prefix(limit).replacingOccurrences(of: "\n", with: " ") + (text.count > limit ? "…" : "") }

/// 지금 쓰는 언어. 앱을 다시 켜지 않고 바꾼다. 다시 켜면 메모리에만 있는 복사 기록이 사라지기 때문이다.
struct Words: @unchecked Sendable {
    /// 직접 고른 언어. 없으면 Mac을 따른다.
    let choice: String?
    let bundle: Bundle
    let locale: Locale

    /// 저마다 그 언어로 적는다. 순서는 설정에 보이는 순서다.
    static let all = [("en", "English"), ("zh-Hans", "简体中文"), ("zh-Hant", "繁體中文"), ("es", "Español"), ("pt-BR", "Português (Brasil)"), ("ja", "日本語"),
                      ("id", "Bahasa Indonesia"), ("de", "Deutsch"), ("fr", "Français"), ("ru", "Русский"), ("it", "Italiano"), ("ko", "한국어")]

    init(_ choice: String?) {
        self.choice = choice
        let code = choice ?? Self.match(Self.macLanguages) ?? "en"
        bundle = Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
        // 언어만 바꾸고 지역과 12·24시간제는 Mac에서 쓰던 대로 둔다.
        var c = Locale.Components(locale: .current)
        let l = Locale.Language.Components(identifier: code)
        c.languageComponents.languageCode = l.languageCode; c.languageComponents.script = l.script
        c.hourCycle = Locale.current.hourCycle
        locale = Locale(components: c)
    }

    private static let state = OSAllocatedUnfairLock(uncheckedState: Words(saved))
    static var now: Words { state.withLockUnchecked { $0 } }
    /// 저장하지 않고 바꾼다.
    static func speak(_ choice: String?) { let w = Words(choice); state.withLockUnchecked { $0 = w } }
    /// 위젯은 앱과 따로 돌아서, 그릴 때마다 앱이 적어 둔 것을 다시 읽는다.
    static func reload() { speak(saved) }
    static func pick(_ choice: String?) {
        // 시스템 설정의 앱별 언어와 같은 자리라 두 곳이 늘 같고, macOS가 띄우는 창도 다음에 켤 때 따라온다.
        if let choice { UserDefaults.standard.set([choice], forKey: "AppleLanguages") } else { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
        speak(choice)
    }

    private static let isWidget = Bundle.main.bundleURL.pathExtension == "appex"
    private static var saved: String? {
        if isWidget { return AwakeState.box?.string(forKey: "language").flatMap { match([$0]) } }
        return (UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?["AppleLanguages"] as? [String]).flatMap(match)
    }
    private static var macLanguages: [String] {
        CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] ?? Locale.preferredLanguages
    }
    private static func match(_ wanted: [String]) -> String? { Bundle.preferredLocalizations(from: all.map(\.0), forPreferences: wanted).first }
}

extension View {
    /// 창의 맨 바깥에 붙인다. 안에 있는 글자가 모두 고른 언어로 나온다.
    func spoken() -> some View { environment(\.locale, Words.now.locale) }
}
extension Date {
    var clock: String { formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Words.now.locale)) }
}
