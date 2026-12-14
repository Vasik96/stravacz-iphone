#if DEBUG
import Foundation

/// An in-process stand-in for app.strava.cz, used by the tests and screenshots (`-demo`). It keeps
/// saved and staged orders apart like the real server, so the save-and-verify flow is exercised.
final class DemoServer: URLProtocol {
    nonisolated(unsafe) static var enabled = ProcessInfo.processInfo.arguments.contains("-demo")

    nonisolated(unsafe) static var saved: Set<Int> = []
    nonisolated(unsafe) static var staged: [Int: Bool] = [:]
    nonisolated(unsafe) static var requests: [String] = []
    /// Failure injection for tests.
    nonisolated(unsafe) static var rejectSave = false
    nonisolated(unsafe) static var ignoreSave = false

    static func prepareIfRequested() {
        guard enabled else { return }
        reset()
        if ProcessInfo.processInfo.arguments.contains("-reset") {
            CredentialStore.clear()
            OrderStateStore.clear()
            UserDefaults.standard.removeObject(forKey: "theme")
        }
    }

    static func reset() {
        saved = Set(weekdays().indices.map { mealId($0, 1) })
        staged = [:]
        requests = []
        rejectSave = false
        ignoreSave = false
    }

    /// Two working weeks starting with the current one.
    static func weekdays() -> [LocalDay] {
        let monday = LocalDay.today.weekStart
        return [0, 1, 2, 3, 4, 7, 8, 9, 10, 11].map { monday.adding(days: $0) }
    }

    static func mealId(_ dayIndex: Int, _ variant: Int) -> Int { 100 + dayIndex * 10 + variant }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let path = request.url!.path
        let body = (try? JSONSerialization.jsonObject(with: bodyData())) as? JSONObject ?? [:]
        Self.requests.append(path)
        let data = try! JSONSerialization.data(withJSONObject: Self.answer(path, body), options: .fragmentsAllowed)
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func bodyData() -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }

    private static func answer(_ path: String, _ body: JSONObject) -> Any {
        switch path {
        case "/api/login":
            return ["sid": "demo", "s5url": "https://demo.invalid", "uzivatel": [
                "jmeno": "Jan Novák", "konto": "572.00", "mena": "Kč", "nazevJidelny": "Školní jídelna",
            ]]
        case "/api/objednavky":
            return menu()
        case "/api/pridejJidloS5":
            staged[Int(body.str("veta"))!] = body.str("pocet") == "1"
            return ["state": "success"]
        case "/api/saveOrders":
            if rejectSave { return ["state": "error", "number": 1, "message": "Nedostatek kreditu"] }
            if !ignoreSave {
                for (id, ordered) in staged { if ordered { saved.insert(id) } else { saved.remove(id) } }
                staged = [:]
            }
            return ["konto": "528.00"]
        case "/api/nactiVlastnostiPA":
            if body["resetTables"] as? Bool == true { staged = [:] }
            return ["id": "demo-user", "mena": "Kč", "vs": "1234567", "jmeno": "Jan Novák", "trida": "2.A"]
        case "/api/vydej":
            let today = LocalDay.today
            let names = ["Svíčková na smetaně, houskový knedlík", "Kuřecí rizoto se sýrem", "Smažený sýr, brambory", "Boloňské špagety"]
            return (1...14).map { offset -> JSONObject in
                let date = today.adding(days: -offset * 3)
                return ["datum": String(format: "%02d.%02d.%04d", date.day, date.month, date.year),
                        "cas": offset == 4 ? "" : "12:\(10 + offset)", "vydano": offset == 4 ? 0 : offset == 2 ? 11 : 1,
                        "nazev": names[offset % names.count], "druh": "Oběd \(1 + offset % 2)", "pocet": "1"]
            }
        case "/api/jidelnaS5":
            return ["KontaktNazevJidelny": "Školní jídelna Ukázková", "KontaktAdresa": "Školní 12", "KontaktPSC": "400 01",
                    "KontaktMesto": "Ústí nad Labem", "KontaktEMail": "jidelna@example.cz", "KontaktTelefon": "123 456 789",
                    "KontaktCisloUctu": "123456789", "KontaktSmerovyKodBanky": "0100"]
        case "/api/s4Polozky":
            return ["v_url": ["example.cz"], "verze": ["5.16"], "gpssirka": ["50.66"], "gpsdelka": ["14.04"]]
        case "/api/platby":
            return ["KontoAktualni": [["$": ["Cislo": "1", "Popis": "Stravné", "Konto": "1012.00"]]],
                    "KontoBudouci": [["$": ["Cislo": "1", "Popis": "Stravné", "Konto": "-440.00"]]]]
        case "/api/historieKlienta":
            let month = body.str("datum").replacingOccurrences(of: "-", with: "")
            return ["HistorieKlienta": [
                "Nastaveni": [["$": ["MinDatum": "20260901", "MaxDatum": "20270630", "DatumOd": month]]],
                "Konta": [["Konto": [[
                    "Stav": [["$": ["PocatecniZustatek": "440.00", "KoncovyZustatek": "1012.00", "PredpisyCelkem": "-1628.00", "PlatbyCelkem": "2200.00"]]],
                    "Platby": [["Platba": [["$": ["Datum": month, "Popis": "Běžný účet", "Castka": "2200.00"]]]]],
                    "Objednavky": [["Objednavka": [["$": ["Popis": "Oběd 1", "Pocet": "37", "CastkaMJ": "44.00", "Castka": "-1628.00"]]]]],
                ]]]],
            ]]
        case "/api/messagesGetList":
            return ["state": "success", "values": ["Zprava": [] as [Any]]]
        default:
            return ["state": "success"]
        }
    }

    private static func menu() -> JSONObject {
        let soups = ["Hovězí vývar s nudlemi", "Bramboračka", "Čočková polévka", "Kulajda", "Zeleninová polévka"]
        let mains = ["Svíčková na smetaně, houskový knedlík", "Kuřecí řízek, bramborová kaše", "Boloňské špagety se sýrem",
                     "Vepřový guláš, houskový knedlík", "Rybí filé na másle, brambory"]
        let others = ["Zeleninové rizoto se sýrem", "Lívance s borůvkami a tvarohem", "Caesar salát s kuřecím masem",
                      "Halušky s brynzou a slaninou", "Kynuté knedlíky s jahodami"]
        let today = LocalDay.today
        var table: [JSONObject] = []
        for (index, date) in weekdays().enumerated() {
            let holiday = index == 7
            let closed = date <= today
            let deadline = date.adding(days: -1)
            func row(_ variant: Int, _ kind: String, _ label: String, _ name: String) -> JSONObject {
                let id = mealId(index, variant)
                let ordered = staged[id] ?? saved.contains(id)
                return [
                    "datum": String(format: "%02d.%02d.%04d", date.day, date.month, date.year),
                    "veta": "\(id)", "druh": kind, "druh_popis": label, "nazev": name,
                    "cena": variant == 0 ? "" : "44.00", "pocet": ordered && !holiday ? 1 : 0,
                    "casKonec": String(format: "%02d.%02d.%04d 14:00", deadline.day, deadline.month, deadline.year),
                    "omezeniObj": ["den": holiday ? "VP" : "", "obj": closed ? "C" : "", "zm": closed ? "C" : ""],
                ]
            }
            if holiday {
                table.append(row(1, "O1", "Oběd 1", "Státní svátek"))
                table.append(row(2, "O2", "Oběd 2", "nevaří se - Den obnovy samostatného českého státu"))
            } else {
                table.append(row(0, "PO", "Polévka", soups[index % 5]))
                table.append(row(1, "O1", "Oběd 1", mains[index % 5]))
                table.append(row(2, "O2", "Oběd 2", others[index % 5]))
            }
        }
        return ["table0": table]
    }
}
#endif
