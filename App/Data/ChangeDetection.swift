import Foundation

/// A change made outside the app: `meal` is the current signature, nil when cancelled.
struct ExternalChange: Hashable {
    let key: String
    let meal: String?
}

private let separator: Character = "\u{1F}"

/// Returns slots (`date|type`) whose existing order was changed or cancelled outside the app.
///
/// Not reported:
/// - days that are past, dropped out of the menu, or newly appeared (new week published),
/// - a new order on a slot that had none: canteens auto-order the next week,
/// - a cancellation when the previously ordered meal is not offered anymore (server omitted it),
/// - a meal whose variant label *or* dish name stayed the same (only one of them was edited).
func detectExternalChanges(
    previous: [String: String],
    current: [String: String],
    menu: [MenuDay],
    today: LocalDay = .today
) -> [ExternalChange] {
    let comparable = Set(menu.filter { $0.date >= today && $0.meals.contains { !$0.isSoup } }.map(\.id))
    let offered = mealGroups(menu).mapValues { $0.map(\.signature) }

    return current.keys.sorted().compactMap { key in
        guard comparable.contains(String(key.prefix { $0 != "|" })),
              let before = previous[key], !before.isEmpty else { return nil }
        let now = current[key] ?? ""
        if !now.isEmpty { return sameMeal(before, now) ? nil : ExternalChange(key: key, meal: now) }
        return offered[key, default: []].contains { sameMeal(before, $0) } ? ExternalChange(key: key, meal: nil) : nil
    }
}

/// Snapshot of ordered meals keyed by `date|type`; value is `variant␟name` (normalized), never the
/// `veta` ID, because Strava.cz renumbers IDs. Empty when nothing is ordered. The variant part is left
/// empty when variant labels are not unique within the group, so it can't be used to tell meals apart.
func orderSnapshot(_ menu: [MenuDay]) -> [String: String] {
    mealGroups(menu).mapValues { meals in meals.first { $0.meal.ordered }?.signature ?? "" }
}

/// Two signatures denote the same meal if the (unique) variant label or the dish name matches.
func sameMeal(_ a: String, _ b: String) -> Bool {
    let x = a.split(separator: separator, maxSplits: 1, omittingEmptySubsequences: false)
    let y = b.split(separator: separator, maxSplits: 1, omittingEmptySubsequences: false)
    let nameX = x.count > 1 ? x[1] : ""
    let nameY = y.count > 1 ? y[1] : ""
    return (!x[0].isEmpty && x[0] == y[0]) || (!nameX.isEmpty && nameX == nameY)
}

/// Non-soup meals grouped by `date|type`, each paired with its signature.
private func mealGroups(_ menu: [MenuDay]) -> [String: [(meal: MealOption, signature: String)]] {
    var result: [String: [(meal: MealOption, signature: String)]] = [:]
    for day in menu {
        for (type, meals) in day.groups {
            let unique = Set(meals.map { normalize($0.variant) }).count == meals.count
            result["\(day.date)|\(type)"] = meals.map { meal in
                (meal, "\(unique ? normalize(meal.variant) : "")\(separator)\(normalize(meal.name))")
            }
        }
    }
    return result
}

private func normalize(_ text: String) -> String {
    text.trimmed.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).lowercased()
}

/// Detects external changes and confirms them with a second, independent fetch so a single
/// incomplete or glitched server response never produces a notification.
@MainActor
func confirmedExternalChanges(
    previous: [String: String],
    menu: [MenuDay],
    today: LocalDay = .today,
    refetch: () async throws -> [MenuDay]
) async rethrows -> [ExternalChange] {
    let first = detectExternalChanges(previous: previous, current: orderSnapshot(menu), menu: menu, today: today)
    if first.isEmpty { return first }
    let secondMenu = try await refetch()
    let second = Set(detectExternalChanges(previous: previous, current: orderSnapshot(secondMenu), menu: secondMenu, today: today))
    return first.filter(second.contains)
}
