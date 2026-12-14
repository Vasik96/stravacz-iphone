import XCTest
@testable import Stravacz

/// Ported from the Android tests. Shapes captured from a live account (Strava 5.16), anonymized.
final class HolidaysTests: XCTestCase {
    func testTwoMealsHolidayAsOnTheWeb() {
        let names = ["Státní svátek", "nevaří se - Den obnovy samostatného českého státu"]
        XCTAssertTrue(isDayOff(dayCode: "VP", mainMealNames: names))
        XCTAssertTrue(isDayOff(dayCode: "", mainMealNames: names))
        XCTAssertEqual(holidayLines(names), ["Státní svátek", "Den obnovy samostatného českého státu"])
    }

    func testSingleMealWithHolidayName() {
        let names = ["nevaří se - svátek Den vzniku samostatného československého státu"]
        XCTAssertTrue(isDayOff(dayCode: "", mainMealNames: names))
        XCTAssertEqual(holidayLines(names), ["Svátek Den vzniku samostatného československého státu"])
    }

    func testSeparatorsAndRepeats() {
        XCTAssertEqual(holidayLines(["Nevaří se: vánoční prázdniny", "NEVAŘÍ SE – Vánoční prázdniny"]), ["Vánoční prázdniny"])
        XCTAssertEqual(holidayLines(["zavřeno - kvůli opravě"]), ["Kvůli opravě"])
    }

    func testSlovakCanteens() {
        let names = ["Štátny sviatok", "nevarí sa - Deň Ústavy Slovenskej republiky"]
        XCTAssertTrue(isDayOff(dayCode: "", mainMealNames: names))
        XCTAssertEqual(holidayLines(names), ["Štátny sviatok", "Deň Ústavy Slovenskej republiky"])
        XCTAssertTrue(holidayLines(["Nevarí sa", "Obed 2"]).isEmpty)
        XCTAssertFalse(isDayOff(dayCode: "", mainMealNames: ["Bryndzové halušky", "nevarí sa"]))
    }

    func testNormalDaysStayNormal() {
        XCTAssertFalse(isDayOff(dayCode: "", mainMealNames: ["Svíčková na smetaně, knedlík", "nevaří se"]))
        XCTAssertFalse(isDayOff(dayCode: "", mainMealNames: ["Sváteční řízek, bramborový salát"]))
        XCTAssertFalse(isDayOff(dayCode: "", mainMealNames: []))
    }
}

final class InfoParsingTests: XCTestCase {
    private func json(_ text: String) -> JSONObject {
        try! JSONSerialization.jsonObject(with: Data(text.utf8)) as! JSONObject
    }

    func testDates() {
        XCTAssertEqual(LocalDay(strava: "09.12.2026")?.description, "2026-12-09")
        XCTAssertEqual(LocalDay(strava: "9-1-2027")?.description, "2027-01-09")
        XCTAssertNil(LocalDay(strava: "31.02.2026"))
        XCTAssertNotNil(parseDeadline("08.12.2026 14:00"))
        XCTAssertNotNil(parseDeadline("2026-12-08T14:00:00"))
        XCTAssertNil(parseDeadline(""))
    }

    func testIssuedMealsAreParsedNewestFirst() {
        let meals = parseIssued(json(#"""
        {"_array":[
          {"datum":"09.12.2026","cas":"12:28","vydano":1,"nazev":"Rizoto","druh":"Oběd 2","pocet":"1"},
          {"datum":"10.12.2026","cas":"14:19","vydano":1,"nazev":"Sekaná","druh":"Oběd 1","pocet":"1"},
          {"datum":"20.11.2026","cas":"13:27","vydano":11,"nazev":"Řízek","druh":"Oběd 1","pocet":"1"},
          {"datum":"19.11.2026","cas":"","vydano":0,"nazev":"Guláš","druh":"Oběd 1","pocet":"1"}
        ]}
        """#))
        XCTAssertEqual(meals.map(\.name), ["Sekaná", "Rizoto", "Řízek", "Guláš"])
        XCTAssertTrue(meals[2].byName)
        XCTAssertFalse(meals[0].byName)
        XCTAssertFalse(meals[3].issued)
    }

    func testAccountJoinsCurrentAndFutureBalances() {
        let account = parseAccount(
            json(#"{"mena":"Kč","vs":"1234","id":"login","jmeno":"Jan Novák"}"#),
            json(#"{"KontoAktualni":[{"$":{"Cislo":"1","Popis":"Stravné","Konto":"572.00"}}],"KontoBudouci":[{"$":{"Cislo":"1","Konto":"-440.00"}}]}"#)
        )
        XCTAssertEqual(account.balances[0].current, 572)
        XCTAssertEqual(account.balances[0].afterOrders, 132)
        XCTAssertEqual(account.userId, "login")
    }

    func testEmptyElementsGiveNothing() {
        let statement = parseStatement(json(#"""
        {"HistorieKlienta":{"Nastaveni":[{"$":{"DatumOd":"20261201"}}],
         "Konta":[{"Konto":[{"Stav":[{"$":{"PocatecniZustatek":"968.00"}}],"Platby":[""],"Objednavky":[""]}]}]}}
        """#), .now)
        XCTAssertEqual(statement.opening, 968)
        XCTAssertNil(statement.closing)
        XCTAssertTrue(statement.payments.isEmpty)
        XCTAssertTrue(statement.orders.isEmpty)
    }

    func testMessages() {
        XCTAssertTrue(parseMessages(json(#"{"values":{"Zprava":[]}}"#)).isEmpty)
        let one = parseMessages(json(#"{"values":{"Zprava":[{"Predmet":"Uzavřeno","Text":"Jídelna nevaří","Precteno":"0"}]}}"#))
        XCTAssertEqual(one.first?.title, "Uzavřeno")
        XCTAssertEqual(one.first?.unread, true)
    }
}
