import Foundation

// Read-only endpoints behind the Issued and Info tabs. Response shapes were captured from a live
// account (Strava 5.16). The XML-backed ones (platby, historieKlienta) wrap attributes in "$"
// objects and every child element in an array, and an empty element comes back as [""].

private let issuedByName = 11

extension StravaApi {
    func fetchIssued() async throws -> [IssuedMeal] {
        var payload = try authenticatedPayload()
        payload["s5url"] = s5url!
        let response = try await post("/api/vydej", payload)
        try checkApiError(response)
        return parseIssued(response)
    }

    /// Contact details: `jidelnaS5` (from the canteen's own service) completed by the public `s4Polozky`.
    func fetchCanteen() async throws -> CanteenInfo {
        _ = try authenticatedPayload()
        let number = canteenNumber!
        let s5Body: JSONObject = ["cislo": number, "url": s5url!, "lang": "CZ", "ignoreCert": "false"]
        let s4Body: JSONObject = [
            "cislo": number, "lang": "CZ",
            "polozky": "V_NAZEV,V_ULICE,V_MESTO,V_PSC,V_TELEFON,V_UCET,V_EMAIL,V_URL,VERZE,GPSDELKA,GPSSIRKA",
        ]
        let s5 = try await post("/api/jidelnaS5", s5Body)
        try checkApiError(s5)
        let s4 = (try? await post("/api/s4Polozky", s4Body, allowUnauthenticated: true)) ?? [:]
        return parseCanteen(s5, s4)
    }

    /// Balances (`platby`) and account details (`nactiVlastnostiPA` without `resetTables`, which only
    /// reads the account properties and leaves the order tables alone).
    func fetchAccount() async throws -> AccountInfo {
        let props = try await sessionLock.withLock {
            var body = try authenticatedPayload()
            body["url"] = s5url!
            body["getText"] = true
            body["checkVersion"] = true
            body["resetTables"] = false
            body["frontendFunction"] = "refreshInformations"
            let response = try await post("/api/nactiVlastnostiPA", body)
            try checkApiError(response)
            return response
        }
        userId = props.str("id").nonBlank ?? userId
        var body = try authenticatedPayload()
        body["url"] = s5url!
        let payments = try await post("/api/platby", body)
        try checkApiError(payments)
        return parseAccount(props, payments)
    }

    func fetchStatement(_ month: YearMonth) async throws -> Statement {
        var body = try authenticatedPayload()
        body["url"] = s5url!
        body["datum"] = month.firstDay.description
        let response = try await post("/api/historieKlienta", body)
        try checkApiError(response)
        return parseStatement(response, month)
    }

    /// Messages from the canteen (`messagesGetList`). This endpoint takes the login id instead of the
    /// session. No account we could test had a message, so the fields of one are read leniently.
    func fetchMessages() async throws -> [CanteenMessage] {
        var id = userId
        if id == nil { id = try await fetchAccount().userId }
        _ = try authenticatedPayload()
        let response = try await post("/api/messagesGetList", [
            "sid": "", "idO": "", "idJ": canteenNumber!, "idU": id ?? "", "typZpravy": "",
        ])
        try checkApiError(response)
        return parseMessages(response)
    }
}

func parseIssued(_ response: JSONObject) -> [IssuedMeal] {
    response.objects(StravaApi.arrayKey)
        .compactMap { row in
            guard let date = LocalDay(strava: row.str("datum")) else { return nil }
            return IssuedMeal(
                date: date,
                time: row.str("cas"),
                type: row.str("druh"),
                name: row.str("nazev"),
                count: row.str("pocet").nonBlank ?? "1",
                issued: row.int("vydano") > 0,
                byName: row.int("vydano") == issuedByName
            )
        }
        .enumerated()
        // Newest first; rows of the same day keep the server's order.
        .sorted { $0.element.date != $1.element.date ? $0.element.date > $1.element.date : $0.offset < $1.offset }
        .map(\.element)
}

func parseCanteen(_ a: JSONObject, _ b: JSONObject) -> CanteenInfo {
    func first(_ key: String) -> String {
        let value = jsonString(b.arr(key).first)
        return value == "null" ? "" : value
    }
    func pick(_ own: String, _ publicKey: String) -> String { a.str(own).nonBlank ?? first(publicKey) }
    let account = a.str("KontaktCisloUctu")
    let bank = a.str("KontaktSmerovyKodBanky")
    let bankAccount = !account.isBlank && !bank.isBlank ? "\(account)/\(bank)" : (account.nonBlank ?? first("v_ucet"))
    return CanteenInfo(
        name: pick("KontaktNazevJidelny", "v_nazev"),
        street: pick("KontaktAdresa", "v_ulice"),
        zip: pick("KontaktPSC", "v_psc"),
        city: pick("KontaktMesto", "v_mesto"),
        email: pick("KontaktEMail", "v_email"),
        phone: a.str("KontaktTelefon").nonBlank ?? a.str("KontaktMobil").nonBlank ?? first("v_telefon"),
        web: pick("KontaktWww", "v_url"),
        bankAccount: bankAccount,
        latitude: Double(first("gpssirka")),
        longitude: Double(first("gpsdelka")),
        version: first("verze")
    )
}

func parseAccount(_ props: JSONObject, _ payments: JSONObject) -> AccountInfo {
    let future = Dictionary(payments.attrs("KontoBudouci").map { ($0.str("Cislo"), $0) }, uniquingKeysWith: { _, b in b })
    return AccountInfo(
        balances: payments.attrs("KontoAktualni").map { konto in
            let current = konto.str("Konto").money
            // KontoBudouci is what the ordered, not yet charged meals will cost (negative).
            let upcoming = future[konto.str("Cislo")]?.str("Konto").money
            var after: Double?
            if let current, let upcoming { after = current + upcoming }
            return AccountBalance(name: konto.str("Popis"), current: current, afterOrders: after)
        },
        currency: props.str("mena").nonBlank ?? "Kč",
        variableSymbol: props.str("vs").nonBlank ?? props.str("evCislo"),
        userId: props.str("id"),
        fullName: props.str("jmeno"),
        className: props.str("trida"),
        email: props.str("email")
    )
}

func parseStatement(_ response: JSONObject, _ month: YearMonth) -> Statement {
    let history = response.obj("HistorieKlienta") ?? [:]
    let settings = history.attrs("Nastaveni").first ?? [:]
    let konto = history.objects("Konta").first?.objects("Konto").first ?? [:]
    let state = konto.attrs("Stav").first ?? [:]
    func monthOf(_ key: String) -> YearMonth? { LocalDay(compact: settings.str(key)).map(YearMonth.init) }
    return Statement(
        month: monthOf("DatumOd") ?? month,
        firstMonth: monthOf("MinDatum"),
        lastMonth: monthOf("MaxDatum"),
        opening: state.str("PocatecniZustatek").money,
        closing: state.str("KoncovyZustatek").money,
        charges: state.str("PredpisyCelkem").money,
        paymentsTotal: state.str("PlatbyCelkem").money,
        payments: konto.objects("Platby").flatMap { $0.attrs("Platba") }.map {
            StatementPayment(date: LocalDay(compact: $0.str("Datum")), description: $0.str("Popis"), amount: $0.str("Castka").money)
        },
        orders: konto.objects("Objednavky").flatMap { $0.attrs("Objednavka") }.map {
            StatementOrder(description: $0.str("Popis"), count: $0.str("Pocet"), unitPrice: $0.str("CastkaMJ").money, total: $0.str("Castka").money)
        }
    )
}

func parseMessages(_ response: JSONObject) -> [CanteenMessage] {
    let list = response.obj("values")?["Zprava"]
    let items: [JSONObject] = (list as? [Any])?.compactMap { $0 as? JSONObject } ?? (list as? JSONObject).map { [$0] } ?? []
    return items.map { raw in
        let item = raw.obj("$") ?? raw
        func pick(_ names: String...) -> String {
            for name in names {
                guard let key = item.keys.sorted().first(where: { $0.lowercased().contains(name) }) else { continue }
                if let value = item.str(key).nonBlank { return value }
            }
            return ""
        }
        let read = pick("precten", "read")
        return CanteenMessage(
            title: pick("predmet", "nadpis", "titul", "subject", "title"),
            text: pick("text", "obsah", "zprava", "body", "message"),
            date: pick("datum", "cas", "date", "time"),
            unread: read == "0" || read.lowercased() == "false"
        )
    }
}
