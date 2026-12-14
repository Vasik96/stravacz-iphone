import Foundation

struct StravaUser {
    var username: String
    var fullName: String?
    var email: String?
    var balance: Double?
    var currency: String
    var canteenName: String?
    var canteenNumber: String
}

enum MealType { case soup, main, unknown }

struct Allergen { let code: String; let name: String }

struct StravaMeal {
    let id: Int
    let date: LocalDay
    let type: MealType
    let typeLabel: String
    let variant: String
    let name: String
    var description: String?
    var price: Double?
    let ordered: Bool
    let canOrder: Bool
    let canCancel: Bool
    var orderRestriction = ""
    var cancelRestriction = ""
    var deadline: Date?
    var allergens: [Allergen] = []
}

struct ApiMenuDay {
    let date: LocalDay
    let meals: [StravaMeal]
    let noSchool: Bool
    let autoOrdered: Bool
    var statusCode = ""
}

/// One row of `vydej`: a meal that was (or was not) picked up in the canteen.
struct IssuedMeal {
    let date: LocalDay
    /// Pick-up time as the canteen sends it, e.g. "12:28".
    let time: String
    /// Meal type label, e.g. "Oběd 1".
    let type: String
    let name: String
    let count: String
    let issued: Bool
    /// Handed out by name (without the card): `vydano` 11.
    var byName = false
}

struct CanteenInfo {
    let name, street, zip, city, email, phone, web, bankAccount: String
    let latitude: Double?
    let longitude: Double?
    let version: String
}

/// `afterOrders`: what is left once the ordered meals are charged (the balance the menu shows).
struct AccountBalance {
    let name: String
    let current: Double?
    let afterOrders: Double?
}

struct AccountInfo {
    let balances: [AccountBalance]
    let currency, variableSymbol, userId, fullName, className, email: String
}

struct StatementPayment {
    let date: LocalDay?
    let description: String
    let amount: Double?
}

struct StatementOrder {
    let description: String
    let count: String
    let unitPrice: Double?
    let total: Double?
}

/// `historieKlienta` for one month and one account.
struct Statement {
    let month: YearMonth
    /// Months the canteen lets you browse.
    let firstMonth: YearMonth?
    let lastMonth: YearMonth?
    let opening, closing, charges, paymentsTotal: Double?
    let payments: [StatementPayment]
    let orders: [StatementOrder]
}

struct CanteenMessage {
    let title, text, date: String
    let unread: Bool
}

struct StravaError: LocalizedError {
    let message: String
    var apiCode: Int?
    var errorDescription: String? { message }
}
