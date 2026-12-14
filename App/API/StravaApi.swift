import Foundation

/// Client for the unofficial Strava.cz JSON API.
/// API behavior is undocumented and may change; do not log credentials, SID, or raw responses.
@MainActor
final class StravaApi {
    nonisolated static let arrayKey = "_array"

    private let baseURL = "https://app.strava.cz"
    private let timeout: TimeInterval = 30
    private let session: URLSession

    /// Serializes requests that touch the session's staged order state.
    let sessionLock = AsyncLock()

    private(set) var canteenNumber: String?
    private var sid: String?
    private(set) var s5url: String?
    /// Login id (`nactiVlastnostiPA.id`), needed by the messages endpoints.
    var userId: String?
    private(set) var user: StravaUser?

    var isLoggedIn: Bool { !(sid ?? "").isBlank && !(s5url ?? "").isBlank }

    init() {
        // Ephemeral: the session cookie set at login lives only in memory, one jar per client.
        let configuration = URLSessionConfiguration.ephemeral
        #if DEBUG
        if DemoServer.enabled { configuration.protocolClasses = [DemoServer.self] }
        #endif
        session = URLSession(configuration: configuration)
    }

    /// Language of the server's own messages. Read per request, so it follows the app language.
    private var language: String {
        switch appLanguage {
        case "cs": return "CZ"
        case "sk": return "SK"
        default: return "EN"
        }
    }

    @discardableResult
    func login(username: String, password: String, canteen: String) async throws -> StravaUser {
        if username.isBlank { throw StravaError(message: L("err_enter_username")) }
        if password.isBlank { throw StravaError(message: L("err_enter_password")) }
        if canteen.isBlank { throw StravaError(message: L("err_enter_canteen")) }

        let response = try await post("/api/login", [
            "cislo": canteen.trimmed,
            "jmeno": username.trimmed,
            "heslo": password,
            "zustatPrihlasen": true,
            "environment": "W",
            "lang": language,
        ], allowUnauthenticated: true)
        try checkApiError(response)

        guard let newSid = response.str("sid").nonBlank else { throw StravaError(message: L("err_no_sid")) }
        guard let newS5Url = response.str("s5url").nonBlank else { throw StravaError(message: L("err_no_s5url")) }
        let account = response.obj("uzivatel") ?? [:]

        canteenNumber = canteen.trimmed
        sid = newSid
        s5url = newS5Url
        let parsed = StravaUser(
            username: username.trimmed,
            fullName: account.str("jmeno").nonBlank,
            email: account.str("email").nonBlank,
            balance: account.str("konto").money,
            currency: account.str("mena").nonBlank ?? "Kč",
            canteenName: account.str("nazevJidelny").nonBlank,
            canteenNumber: canteen.trimmed
        )
        user = parsed
        return parsed
    }

    private func readMenu() async throws -> [ApiMenuDay] {
        var payload = try authenticatedPayload()
        payload["s5url"] = s5url!
        payload["konto"] = 0
        payload["podminka"] = ""
        let response = try await post("/api/objednavky", payload)
        try checkApiError(response)
        return parseMenu(response)
    }

    /// Reads the menu. Each session keeps its own server-side copy of the order tables, so without
    /// `fresh` a read only sees what this session last loaded (at login or the last reset) plus its
    /// own staged changes. With `fresh` the session is reset first, so the read shows what is
    /// actually saved on the server right now, including changes made on the web or by the canteen.
    func fetchMenu(fresh: Bool = false) async throws -> [ApiMenuDay] {
        if fresh { try await resetSession() }
        return try await readMenu()
    }

    /// Cancels `cancelIds` and orders `orderIds` as one transaction (one `saveOrders`), then proves
    /// the result: the session is reset, which drops anything unsaved, and the menu is read back. A
    /// plain read in the same session would also show staged-but-unsaved changes, so it proves
    /// nothing. `check` can reject the request against the current menu before anything is sent.
    /// Returns the verified menu.
    func applyChanges(
        cancelIds: [Int],
        orderIds: [Int],
        check: ([Int: StravaMeal]) throws -> Void = { _ in }
    ) async throws -> [ApiMenuDay] {
        try await sessionLock.withLock {
            _ = try authenticatedPayload()
            if cancelIds.contains(where: orderIds.contains) { throw StravaError(message: L("err_same_meal")) }
            var wanted: [Int: Bool] = [:]
            var ids: [Int] = []
            for (list, ordered) in [(cancelIds, false), (orderIds, true)] {
                for id in list where wanted[id] == nil {
                    wanted[id] = ordered
                    ids.append(id)
                }
            }

            let currentMenu = try await readMenu()
            if ids.isEmpty { return currentMenu }
            let allMeals = Dictionary(currentMenu.flatMap(\.meals).map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
            let missing = ids.filter { allMeals[$0] == nil }
            if !missing.isEmpty {
                throw StravaError(message: L("err_meal_gone", missing.map(String.init).joined(separator: ", ")))
            }
            try check(allMeals)

            // Cancel before ordering, so a swap never needs the money for both meals at once.
            let toChange: [(meal: StravaMeal, ordered: Bool)] = ids
                .compactMap { id in
                    let meal = allMeals[id]!
                    return meal.ordered == wanted[id]! ? nil : (meal, wanted[id]!)
                }
            // `ids` lists the cancellations first, so the order is already right.
            if toChange.isEmpty { return currentMenu }

            // Fail before sending anything if the current menu says the action is not allowed.
            if let (meal, ordered) = toChange.first(where: { $0.ordered ? !$0.meal.canOrder : !$0.meal.canCancel }) {
                let reason = ordered ? meal.orderRestriction : meal.cancelRestriction
                let why = reason.nonBlank ?? L("err_canteen_disallows")
                throw StravaError(message: L(ordered ? "err_cannot_order" : "err_cannot_cancel", meal.name, why))
            }

            do {
                for (meal, ordered) in toChange {
                    var stage = try authenticatedPayload()
                    stage["url"] = s5url!
                    stage["veta"] = String(meal.id)
                    stage["pocet"] = ordered ? "1" : "0"
                    try checkApiError(try await post("/api/pridejJidloS5", stage))
                }

                var save = try authenticatedPayload()
                save["url"] = s5url!
                save["xml"] = NSNull()
                let response = try await post("/api/saveOrders", save)
                try checkApiError(response)
                if let balance = response.str("konto").money { user?.balance = balance }
            } catch {
                // Discard provisional changes so they can't be saved later by accident.
                try? await resetSession()
                if error is StravaError { throw error }
                throw StravaError(message: L("err_order_failed", error.localizedDescription))
            }

            do {
                let verifiedMenu = try await fetchMenu(fresh: true)
                let verified = Dictionary(verifiedMenu.flatMap(\.meals).map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
                let notSaved = toChange.filter { verified[$0.meal.id]?.ordered != $0.ordered }
                if !notSaved.isEmpty {
                    throw StravaError(message: L("err_not_confirmed", notSaved.map(\.meal.name).joined(separator: ", ")))
                }
                return verifiedMenu
            } catch {
                if error is StravaError { throw error }
                throw StravaError(message: L("err_not_verified", error.localizedDescription))
            }
        }
    }

    /// Drops staged changes and reloads this session's tables from the server (`nactiVlastnostiPA`).
    private func resetSession() async throws {
        var payload = try authenticatedPayload()
        payload["url"] = s5url!
        payload["getText"] = true
        payload["checkVersion"] = true
        payload["resetTables"] = true
        payload["frontendFunction"] = "refreshInformations"
        try checkApiError(try await post("/api/nactiVlastnostiPA", payload))
    }

    func logout() async {
        if isLoggedIn, var payload = try? authenticatedPayload() {
            payload["url"] = s5url!
            _ = try? await post("/api/logOut", payload)
        }
        sid = nil
        s5url = nil
        canteenNumber = nil
        userId = nil
        user = nil
        session.configuration.httpCookieStorage?.removeCookies(since: .distantPast)
    }

    func authenticatedPayload() throws -> JSONObject {
        guard isLoggedIn, let canteen = canteenNumber, !canteen.isBlank else {
            throw StravaError(message: L("err_not_logged_in"))
        }
        return ["cislo": canteen, "sid": sid!, "lang": language, "ignoreCert": "false"]
    }

    func post(_ path: String, _ body: JSONObject, allowUnauthenticated: Bool = false) async throws -> JSONObject {
        if !allowUnauthenticated { _ = try authenticatedPayload() }
        var request = URLRequest(url: URL(string: baseURL + path)!, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let headers = [
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/138.0.0.0 Safari/537.36",
            "Accept": "*/*",
            "Accept-Language": "en-US,en;q=0.9,cs;q=0.8",
            "Origin": baseURL,
            "Referer": baseURL + "/en/prihlasit-se?jidelna",
            "sec-fetch-dest": "empty",
            "sec-fetch-mode": "cors",
            "sec-fetch-site": "same-origin",
            "Content-Type": "text/plain;charset=UTF-8",
        ]
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .timedOut {
            throw StravaError(message: L("err_timeout", Int(timeout), path))
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let text = String(decoding: data, as: UTF8.self).trimmed

        if text.isEmpty {
            if !(200..<300).contains(status) { throw StravaError(message: L("err_http", status)) }
            // Some endpoints may return a bare JSON literal (e.g. logout).
            return ["_httpStatus": status]
        }
        var parsed: JSONObject
        switch text {
        case "true": parsed = ["_bareJson": true]
        case "false": parsed = ["_bareJson": false]
        default:
            let json = try? JSONSerialization.jsonObject(with: Data(text.utf8))
            if let array = json as? [Any] {
                parsed = [Self.arrayKey: array]
            } else if let object = json as? JSONObject {
                parsed = object
            } else {
                throw StravaError(message: L("err_invalid_json", path, status))
            }
        }
        if !(200..<300).contains(status) && parsed["state"] == nil {
            throw StravaError(message: L("err_http", status))
        }
        parsed["_httpStatus"] = status
        return parsed
    }

    func checkApiError(_ json: JSONObject) throws {
        if json.str("state").lowercased() == "error" {
            throw StravaError(message: json.str("message").nonBlank ?? L("err_rejected"), apiCode: json.int("number", -1))
        }
        let status = json.int("_httpStatus", 200)
        if !(200..<300).contains(status) { throw StravaError(message: L("err_http", status)) }
    }

    func parseMenu(_ root: JSONObject) -> [ApiMenuDay] {
        var rowsByDay: [LocalDay: [JSONObject]] = [:]
        let tables = root.keys.filter { $0.hasPrefix("table") }
            .sorted { (Int($0.dropFirst(5)) ?? .max) < (Int($1.dropFirst(5)) ?? .max) }
        for key in tables {
            for row in root.objects(key) {
                guard let date = LocalDay(strava: row.str("datum")) else { continue }
                rowsByDay[date, default: []].append(row)
            }
        }
        return rowsByDay.keys.sorted().map { date in
            let rows = rowsByDay[date]!
            let meals = rows.compactMap(parseMeal)
            let dayCode = rows.first?.obj("omezeniObj")?.str("den") ?? ""
            return ApiMenuDay(
                date: date,
                meals: meals,
                noSchool: isDayOff(dayCode: dayCode, mainMealNames: meals.filter { $0.type != .soup }.map(\.name)),
                autoOrdered: dayCode != "T",
                statusCode: dayCode
            )
        }
    }

    private func parseMeal(_ row: JSONObject) -> StravaMeal? {
        guard let id = Int(row.str("veta")), let date = LocalDay(strava: row.str("datum")) else { return nil }
        let name = row.str("nazev").nonBlank ?? row.str("druh_popis")
        if name.isBlank { return nil }
        // Ignore unpublished slots where the canteen has not published a meal name yet.
        if name == row.str("druh_popis") && name.matches(#"^(oběd|obed|jídlo|jidlo|jedlo)\s*\d+$"#) { return nil }
        let restrictions = row.obj("omezeniObj") ?? [:]
        let orderRestriction = restrictions.str("obj")
        let cancelRestriction = restrictions.str("zm")
        let typeCode = row.str("druh").uppercased()
        let type: MealType = typeCode.hasPrefix("P") ? .soup : typeCode.hasPrefix("O") ? .main : .unknown
        let allergens = row.arr("alergeny").compactMap { $0 as? [Any] }.map {
            Allergen(code: $0.count > 0 ? jsonString($0[0]) : "", name: $0.count > 1 ? jsonString($0[1]) : "")
        }
        return StravaMeal(
            id: id,
            date: date,
            type: type,
            typeLabel: row.str("druh_popis"),
            variant: row.str("druh_popis"),
            name: name,
            description: row.str("delsiPopis").nonBlank,
            price: row.str("cena").money,
            ordered: row.int("pocet") > 0,
            canOrder: orderRestriction.isBlank,
            canCancel: cancelRestriction.isBlank,
            orderRestriction: restrictionText(orderRestriction),
            cancelRestriction: restrictionText(cancelRestriction),
            deadline: parseDeadline(row.str("casKonec")),
            allergens: allergens
        )
    }

    private func restrictionText(_ code: String) -> String {
        switch code {
        case "": return ""
        case "C": return L("restriction_closed")
        case "I": return L("restriction_not_alone")
        case "V": return L("restriction_no_cooking")
        default: return L("restriction_other", code)
        }
    }
}
