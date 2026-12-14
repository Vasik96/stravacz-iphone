import Foundation

/// The language the app is shown in (system or per-app setting): "cs", "sk" or "en".
var appLanguage: String { String((Bundle.main.preferredLocalizations.first ?? "en").prefix(2)) }

var appLocale: Locale {
    switch appLanguage {
    case "cs": return Locale(identifier: "cs_CZ")
    case "sk": return Locale(identifier: "sk_SK")
    default: return Locale(identifier: "en_US")
    }
}

func L(_ key: String, _ args: CVarArg...) -> String {
    let format = Bundle.main.localizedString(forKey: key, value: nil, table: nil)
    return args.isEmpty ? format : String(format: format, locale: appLocale, arguments: args)
}

/// Formats with the date pattern stored under `patternKey`, in the app's language.
func formatted(_ date: Date, _ patternKey: String) -> String {
    let formatter = DateFormatter()
    formatter.calendar = gregorian
    formatter.locale = appLocale
    formatter.dateFormat = L(patternKey)
    let text = formatter.string(from: date)
    return text.prefix(1).uppercased(with: appLocale) + text.dropFirst()
}

func money(_ value: Double, _ currency: String) -> String {
    L("price", String(format: "%.2f", locale: appLocale, value), currency)
}
