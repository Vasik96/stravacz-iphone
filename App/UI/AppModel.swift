import SwiftUI

/// State of one piece of data loaded on demand.
struct Load<Value> {
    var value: Value?
    var error: String?
    var isLoading = false

    var isIdle: Bool { value == nil && error == nil && !isLoading }
}

@MainActor
@Observable
final class AppModel {
    var loggedIn = false
    var loading = true
    /// Signing in with the remembered details at launch.
    var restoring = true

    var username = ""
    var password = ""
    var canteen = ""
    var rememberLogin = true

    var userName: String?
    var days: [MenuDay] = []
    var balance: Double?
    var currency = "Kč"
    /// Slot (`date|type`) → meal id, "" when nothing is selected.
    var selected: [String: String] = [:]
    private(set) var original: [String: String] = [:]
    var dirty: Bool { selected != original }

    var error: String?
    var message: String?

    var issued = Load<[IssuedMeal]>()
    var canteenInfo = Load<CanteenInfo>()
    var account = Load<AccountInfo>()
    var statementMonth = YearMonth.now
    var statement = Load<Statement>()
    var messages = Load<[CanteenMessage]>()

    private var repository = StravaRepository()
    private var started = false
    private var backgroundedAt: Date?

    func start() async {
        if started { return }
        started = true
        defer { restoring = false }
        #if DEBUG
        if !DemoServer.enabled { Notifications.requestPermission() }
        #else
        Notifications.requestPermission()
        #endif

        guard let saved = CredentialStore.load() else {
            loading = false
            return
        }
        username = saved.username
        password = saved.password
        canteen = saved.canteen
        do {
            try await repository.login(saved)
            userName = repository.userName
            loggedIn = true
            await refreshMenu()
        } catch {
            // Forget the login only when the server rejects it, not when the phone is offline.
            if (error as? StravaError)?.apiCode != nil { CredentialStore.clear() }
            self.error = error.localizedDescription
            loading = false
        }
    }

    func login() async {
        loading = true
        error = nil
        let credentials = Credentials(username: username.trimmed, password: password, canteen: canteen.trimmed)
        do {
            try await repository.login(credentials)
            userName = repository.userName
            loggedIn = true
            if rememberLogin { CredentialStore.save(credentials) } else { CredentialStore.clear() }
            await refreshMenu()
        } catch {
            self.error = error.localizedDescription
            loading = false
        }
    }

    /// `fresh` is for manual refresh: right after login the session already holds the saved state.
    func refreshMenu(fresh: Bool = false) async {
        loading = true
        error = nil
        defer { loading = false }
        do {
            let result = try await repository.fetchMenu(fresh: fresh)
            show(result)

            try await OrderStateStore.lock.withLock {
                let previous = OrderStateStore.load()
                if !previous.isEmpty {
                    let changes = try await confirmedExternalChanges(previous: previous, menu: result) {
                        try await repository.fetchMenu(fresh: true)
                    }
                    if !changes.isEmpty {
                        let lines = changes.map(Notifications.describe)
                        message = L("menu_changed_message", lines.joined(separator: "\n"))
                        Notifications.sendExternalChanges(lines)
                    }
                }
                OrderStateStore.save(orderSnapshot(result))
            }
            Notifications.scheduleDeadlineReminders(result)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func show(_ menu: [MenuDay]) {
        days = menu
        original = selectionState(menu)
        selected = original
        balance = repository.balance
        currency = repository.currency
        userName = repository.userName
    }

    func discard() { selected = original }

    func saveChanges() async {
        loading = true
        error = nil
        defer { loading = false }
        do {
            // Locked so the background check can't report our own save as an external change.
            let refreshed = try await OrderStateStore.lock.withLock {
                let menu = try await repository.saveOrders(original: original, selected: selected)
                OrderStateStore.save(orderSnapshot(menu))
                return menu
            }
            show(refreshed)
            message = L("changes_saved")
            Notifications.scheduleDeadlineReminders(refreshed)
            // Balance and statement changed with the order.
            if !account.isIdle { Task { await loadInfo() } }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func signOut() async {
        loading = true
        await repository.logout()
        repository = StravaRepository()
        CredentialStore.clear()
        OrderStateStore.clear()
        Notifications.clearAll()
        loggedIn = false
        userName = nil
        days = []
        selected = [:]
        original = [:]
        balance = nil
        password = ""
        error = nil
        message = nil
        issued = Load()
        canteenInfo = Load()
        account = Load()
        statement = Load()
        statementMonth = .now
        messages = Load()
        loading = false
    }

    /// iOS keeps the app suspended for long stretches, by which time the server session may be gone.
    func scenePhaseChanged(_ phase: ScenePhase) async {
        if phase == .background {
            backgroundedAt = Date()
            if loggedIn { BackgroundCheck.schedule() }
        } else if phase == .active, loggedIn, !loading, !dirty,
                  let since = backgroundedAt, Date().timeIntervalSince(since) > 5 * 60 {
            backgroundedAt = nil
            loading = true
            do {
                try await repository.login(Credentials(username: username.trimmed, password: password, canteen: canteen.trimmed))
                await refreshMenu()
            } catch {
                self.error = error.localizedDescription
                loading = false
            }
        }
    }

    // MARK: Issued and Info tabs

    private func load<T>(_ path: ReferenceWritableKeyPath<AppModel, Load<T>>, _ fetch: () async throws -> T) async {
        self[keyPath: path].isLoading = true
        do {
            let value = try await fetch()
            self[keyPath: path] = Load(value: value)
        } catch {
            self[keyPath: path].isLoading = false
            self[keyPath: path].error = error.localizedDescription
        }
    }

    func loadIssued() async {
        await load(\.issued) { try await repository.fetchIssued() }
    }

    func loadStatement(_ month: YearMonth) async {
        statementMonth = month
        statement.isLoading = true
        do {
            let value = try await repository.fetchStatement(month)
            // Ignore an answer for a month the user already left.
            if statementMonth == month { statement = Load(value: value) }
        } catch {
            if statementMonth == month { statement = Load(error: error.localizedDescription) }
        }
    }

    func loadInfo() async {
        await load(\.canteenInfo) { try await repository.fetchCanteen() }
        await load(\.account) { try await repository.fetchAccount() }
        await loadStatement(statementMonth)
        // Messages need the login id that the account details carry.
        await load(\.messages) { try await repository.fetchMessages() }
    }
}

/// Runs a load to the end even if SwiftUI cancels the `.task` or `.refreshable` that started it
/// (switching tabs, the list changing), which would otherwise show up as a failed request.
@MainActor
func uncancelled(_ work: @escaping @MainActor () async -> Void) async {
    await Task { await work() }.value
}
