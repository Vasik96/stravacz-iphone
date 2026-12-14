import Foundation

/// UI-friendly models; API models stay in Models.swift.
struct MealOption: Identifiable, Hashable {
    let id: String
    var name: String
    var variant: String
    var typeKey: String
    var price: Double?
    var ordered = false
    var canOrder = true
    var canCancel = true
    var isSoup = false
    var restriction = ""
}

struct MenuDay: Identifiable {
    let date: LocalDay
    var deadline: Date?
    var meals: [MealOption]
    var noSchool = false

    var id: String { date.description }

    /// Non-soup meals grouped by type, in the order they appear.
    var groups: [(type: String, meals: [MealOption])] {
        var order: [String] = []
        var byType: [String: [MealOption]] = [:]
        for meal in meals where !meal.isSoup {
            if byType[meal.typeKey] == nil { order.append(meal.typeKey) }
            byType[meal.typeKey, default: []].append(meal)
        }
        return order.map { ($0, byType[$0]!) }
    }
}

/// The selection per `date|type` slot: the meal id, or "" when nothing is ordered.
func selectionState(_ menu: [MenuDay]) -> [String: String] {
    var state: [String: String] = [:]
    for day in menu {
        for (type, meals) in day.groups {
            state["\(day.date)|\(type)"] = meals.first(where: \.ordered)?.id ?? ""
        }
    }
    return state
}

@MainActor
final class StravaRepository {
    private let api = StravaApi()

    var isLoggedIn: Bool { api.isLoggedIn }
    var balance: Double? { api.user?.balance }
    var currency: String { api.user?.currency ?? "Kč" }
    var userName: String? { api.user?.fullName?.nonBlank ?? api.user?.username.nonBlank }

    func login(_ credentials: Credentials) async throws {
        try await api.login(username: credentials.username, password: credentials.password, canteen: credentials.canteen)
    }

    /// `fresh` re-reads the saved state from the server (slower); see `StravaApi.fetchMenu`.
    func fetchMenu(fresh: Bool = false) async throws -> [MenuDay] {
        try await api.fetchMenu(fresh: fresh).map(toMenuDay)
    }

    /// Saves every changed selection in one transaction: old meals are cancelled and new ones ordered
    /// with a single `saveOrders`, then the saved state is read back from the server and checked.
    /// Returns that verified menu.
    func saveOrders(original: [String: String], selected: [String: String]) async throws -> [MenuDay] {
        let changes = Set(selected.keys).union(original.keys)
            .filter { (selected[$0] ?? "") != (original[$0] ?? "") }
            .sorted()
        let cancel = changes.compactMap { original[$0]?.nonBlank }
        let order = changes.compactMap { selected[$0]?.nonBlank }
        // key = "date|typeKey"; each id must still be that day's meal of that type.
        var expectedKey: [Int: String] = [:]
        for key in changes {
            for id in [original[key], selected[key]].compactMap({ $0.flatMap(Int.init) }) { expectedKey[id] = key }
        }
        let verified = try await api.applyChanges(cancelIds: cancel.compactMap { Int($0) }, orderIds: order.compactMap { Int($0) }) { meals in
            for (id, key) in expectedKey {
                let meal = meals[id]!
                if "\(meal.date)|\(typeKey(meal))" != key { throw StravaError(message: L("err_menu_changed")) }
            }
        }
        return verified.map(toMenuDay)
    }

    private func typeKey(_ meal: StravaMeal) -> String {
        switch meal.type {
        case .main: return "Jídlo"
        case .soup: return "Polévka"
        case .unknown: return meal.typeLabel.nonBlank ?? "Jídlo"
        }
    }

    private func toMenuDay(_ day: ApiMenuDay) -> MenuDay {
        let meals = day.meals.map { meal in
            MealOption(
                id: String(meal.id),
                name: meal.name,
                variant: meal.variant.nonBlank ?? meal.typeLabel.nonBlank ?? "Jídlo",
                typeKey: typeKey(meal),
                price: meal.price,
                ordered: meal.ordered,
                canOrder: meal.canOrder,
                canCancel: meal.canCancel,
                isSoup: meal.type == .soup || meal.typeLabel.matches("polév|polev|poliev"),
                restriction: meal.ordered ? meal.cancelRestriction : meal.orderRestriction
            )
        }
        let deadline = day.meals.filter { $0.type != .soup }.compactMap(\.deadline).min()
            ?? day.meals.compactMap(\.deadline).min()
        return MenuDay(date: day.date, deadline: deadline, meals: meals, noSchool: day.noSchool)
    }

    func fetchIssued() async throws -> [IssuedMeal] { try await api.fetchIssued() }
    func fetchCanteen() async throws -> CanteenInfo { try await api.fetchCanteen() }
    func fetchAccount() async throws -> AccountInfo { try await api.fetchAccount() }
    func fetchStatement(_ month: YearMonth) async throws -> Statement { try await api.fetchStatement(month) }
    func fetchMessages() async throws -> [CanteenMessage] { try await api.fetchMessages() }
    func logout() async { await api.logout() }
}
