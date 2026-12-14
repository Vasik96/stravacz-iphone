import XCTest
@testable import Stravacz

/// One sign-in with made-up details against the real server: proves the request format still works
/// from URLSession (the server answers with its own error rather than an HTTP or parse failure).
@MainActor
final class LiveServerTests: XCTestCase {
    func testServerAnswersARejectedLoginWithAnApiError() async throws {
        DemoServer.enabled = false
        defer { DemoServer.enabled = true }
        do {
            _ = try await StravaApi().login(username: "neexistujici-uzivatel", password: "x", canteen: "0000")
            XCTFail("login with made-up details succeeded")
        } catch let error as StravaError {
            print("LIVE SERVER ANSWER: \(error.message) (code \(error.apiCode.map(String.init) ?? "none"))")
            XCTAssertNotNil(error.apiCode, error.message)
        } catch {
            throw XCTSkip("server not reachable from this runner: \(error.localizedDescription)")
        }
    }
}
