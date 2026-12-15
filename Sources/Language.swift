import Foundation

/// Resolve once per launch, including a macOS per-app language override.
/// Keep protocol identifiers and user-authored titles out of localization.
enum Language {
    static func chinese(_ tag:String) -> Bool {
        tag.lowercased().split(whereSeparator: { $0=="-" || $0=="_" }).first == "zh"
    }
    static let isChinese:Bool = {
        #if NOTCH_FIXTURES
        if let choice=ProcessInfo.processInfo.environment["NOTCH_FIXTURE_LANGUAGE"] {
            return chinese(choice)
        }
        #endif
        let selected=UserDefaults.standard.stringArray(forKey:"AppleLanguages")?.first
        return chinese(selected ?? Locale.preferredLanguages.first ?? "en")
    }()
    static let locale = Locale(identifier:isChinese ? "zh_CN":"en_US")
    static let datePattern = isChinese ? "M月d日 HH:mm":"MMM d, HH:mm"
    static let separator = isChinese ? "，":", "
}

@inline(__always)
func tr(_ chinese:@autoclosure ()->String,_ english:@autoclosure ()->String)->String {
    Language.isChinese ? chinese():english()
}
