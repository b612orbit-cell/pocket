import Foundation

/// 화면에 보이는 글자. 번역은 languages 폴더에 있고, 없으면 영어 그대로 나온다.
func L(_ text: String.LocalizationValue) -> String { String(localized: text) }
/// 알림에 넣을 만큼만 남긴 한 줄.
func short(_ text: String, _ limit: Int) -> String { text.prefix(limit).replacingOccurrences(of: "\n", with: " ") + (text.count > limit ? "…" : "") }
