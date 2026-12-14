import XCTest
@testable import Stravacz

@MainActor
final class ChangeDetectionTests: XCTestCase {
    private let today = LocalDay(year: 2026, month: 12, day: 4)!

    private func day(_ date: LocalDay, _ ordered: Int?, _ idBase: Int, _ names: [String] = ["Svíčková", "Rizoto"]) -> MenuDay {
        var meals = [MealOption(id: "\(idBase)0", name: "Polévka", variant: "Polévka", typeKey: "Polévka", isSoup: true)]
        meals += names.enumerated().map { i, name in
            MealOption(id: "\(idBase + i + 1)", name: name, variant: "Oběd \(i + 1)", typeKey: "Jídlo", ordered: ordered == i + 1)
        }
        return MenuDay(date: date, deadline: nil, meals: meals)
    }

    private func changes(_ before: [MenuDay], _ after: [MenuDay]) -> [ExternalChange] {
        detectExternalChanges(previous: orderSnapshot(before), current: orderSnapshot(after), menu: after, today: today)
    }

    func testRenumberedIdsAreNotAChange() {
        let before = (0...5).map { day(today.adding(days: $0), 1, 100 + $0 * 10) }
        let after = (0...5).map { day(today.adding(days: $0), 1, 900 + $0 * 10) }
        XCTAssertTrue(changes(before, after).isEmpty)
    }

    func testPastDaysAndNewWeeksAreNotAChange() {
        let before = (-3...1).map { day(today.adding(days: $0), 1, 100) }
        let after = (0...8).map { day(today.adding(days: $0), $0 < 2 ? 1 : nil, 500) }
        XCTAssertTrue(changes(before, after).isEmpty)
    }

    func testRealSwitchAndCancelAreDetected() {
        XCTAssertEqual(changes([day(today, 1, 100)], [day(today, 2, 700)]).map(\.key), ["\(today)|Jídlo"])
        XCTAssertEqual(changes([day(today, 1, 100)], [day(today, nil, 100)]), [ExternalChange(key: "\(today)|Jídlo", meal: nil)])
    }

    func testAutoOrderOnEmptyDayIsNotReported() {
        XCTAssertTrue(changes([day(today, nil, 100)], [day(today, 1, 900)]).isEmpty)
    }

    func testOrderedMealMissingFromMenuIsNotACancel() {
        var omitted = day(today, nil, 100)
        omitted.meals.removeAll { $0.variant == "Oběd 1" }
        XCTAssertTrue(changes([day(today, 1, 100)], [omitted]).isEmpty)
    }

    func testGlitchIsNotConfirmed() async {
        let good = [day(today, 1, 100)]
        let result = await confirmedExternalChanges(previous: orderSnapshot(good), menu: [day(today, nil, 100)], today: today) { good }
        XCTAssertTrue(result.isEmpty)
    }
}
