import XCTest
@testable import Stravacz

/// The whole client against the in-process demo server: login, staging, saving and verification.
@MainActor
final class OrderingTests: XCTestCase {
    private var repository: StravaRepository!
    private var menu: [MenuDay] = []
    /// A day that can still be changed: the Tuesday of next week.
    private let index = 6

    override func setUp() async throws {
        DemoServer.enabled = true
        DemoServer.reset()
        repository = StravaRepository()
        try await repository.login(Credentials(username: "demo", password: "demo", canteen: "0000"))
        menu = try await repository.fetchMenu()
    }

    private var day: MenuDay { menu.first { $0.date == DemoServer.weekdays()[index] }! }
    private var key: String { "\(day.date)|Jídlo" }
    private var first: Int { DemoServer.mealId(index, 1) }
    private var second: Int { DemoServer.mealId(index, 2) }

    private func save(_ id: String) async throws -> [MenuDay] {
        var selected = selectionState(menu)
        selected[key] = id
        return try await repository.saveOrders(original: selectionState(menu), selected: selected)
    }

    func testMenuParsing() {
        XCTAssertEqual(menu.count, 10)
        XCTAssertEqual(selectionState(menu)[key], String(first))
        XCTAssertTrue(menu[7].noSchool)
        XCTAssertNotNil(day.deadline)
        XCTAssertEqual(repository.balance, 572)
    }

    func testSwapCancelsFirstAndVerifies() async throws {
        DemoServer.requests = []
        let result = try await save(String(second))
        XCTAssertTrue(DemoServer.saved.contains(second))
        XCTAssertFalse(DemoServer.saved.contains(first))
        XCTAssertEqual(selectionState(result)[key], String(second))
        XCTAssertEqual(repository.balance, 528)
        XCTAssertEqual(DemoServer.requests, [
            "/api/objednavky", "/api/pridejJidloS5", "/api/pridejJidloS5", "/api/saveOrders",
            "/api/nactiVlastnostiPA", "/api/objednavky",
        ])
    }

    func testCancel() async throws {
        _ = try await save("")
        XCTAssertFalse(DemoServer.saved.contains(first))
    }

    func testRejectedSaveLeavesNothingStaged() async {
        DemoServer.rejectSave = true
        await assertThrows { _ = try await self.save(String(self.second)) }
        XCTAssertTrue(DemoServer.staged.isEmpty)
        XCTAssertTrue(DemoServer.saved.contains(first))
    }

    func testUnsavedChangeIsNotReportedAsSaved() async {
        DemoServer.ignoreSave = true
        await assertThrows { _ = try await self.save(String(self.second)) }
    }

    func testClosedDayIsRejectedBeforeSendingAnything() async {
        DemoServer.requests = []
        let closed = menu[0]
        var selected = selectionState(menu)
        selected["\(closed.date)|Jídlo"] = ""
        await assertThrows { _ = try await self.repository.saveOrders(original: selectionState(self.menu), selected: selected) }
        XCTAssertFalse(DemoServer.requests.contains("/api/pridejJidloS5"))
    }

    func testInfoEndpoints() async throws {
        let issued = try await repository.fetchIssued()
        XCTAssertEqual(issued.count, 14)
        let account = try await repository.fetchAccount()
        XCTAssertEqual(account.balances.first?.afterOrders, 572)
        let canteen = try await repository.fetchCanteen()
        XCTAssertEqual(canteen.bankAccount, "123456789/0100")
        let statement = try await repository.fetchStatement(.now)
        XCTAssertEqual(statement.payments.count, 1)
        let messages = try await repository.fetchMessages()
        XCTAssertTrue(messages.isEmpty)
    }

    private func assertThrows(_ body: () async throws -> Void, file: StaticString = #filePath, line: UInt = #line) async {
        do {
            try await body()
            XCTFail("expected an error", file: file, line: line)
        } catch {
            XCTAssertTrue(error is StravaError, "\(error)", file: file, line: line)
        }
    }
}
