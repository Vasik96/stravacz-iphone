import BackgroundTasks
import UserNotifications

enum Notifications {
    private static let remindedKey = "reminded_dates"
    /// Calls into the notification service are synchronous XPC in places and can stall for minutes,
    /// which would freeze the app on the main thread. They all go through this queue, in order.
    private static let queue = DispatchQueue(label: "notifications", qos: .utility)

    private static func withCenter(_ work: @escaping @Sendable (UNUserNotificationCenter) -> Void) {
        queue.async { work(.current()) }
    }

    /// Waits until everything requested so far has been handed to the system.
    static func flush() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async { done.resume() }
        }
    }

    static func requestPermission() {
        withCenter { $0.requestAuthorization(options: [.alert, .sound]) { _, _ in } }
    }

    static func describe(_ change: ExternalChange) -> String {
        let text = String(change.key.prefix { $0 != "|" })
        let day = LocalDay(iso: text).map { formatted($0.date, "format_day_notification") } ?? text
        return L(change.meal == nil ? "external_cancel" : "external_change", day)
    }

    static func sendExternalChanges(_ lines: [String]) {
        add("order-changes", title: L("menu_changed_title"), body: lines.joinToString())
    }

    /// Reminds about a day 24 hours before its order deadline if no meal is ordered for it. iOS can
    /// schedule this ahead of time, so it does not depend on a background refresh at that moment;
    /// every menu load replaces the schedule.
    static func scheduleDeadlineReminders(_ menu: [MenuDay], now: Date = Date()) {
        var reminded = UserDefaults.standard.dictionary(forKey: remindedKey) as? [String: Date] ?? [:]
        // Forget past days, and schedules that have not fired yet (they are replaced below).
        reminded = reminded.filter { LocalDay(iso: $0.key).map { $0 >= .today } == true && $0.value <= now }
        let identifiers = menu.map { "deadline-\($0.id)" }
        withCenter { $0.removePendingNotificationRequests(withIdentifiers: identifiers) }

        for day in menu {
            let main = day.meals.filter { !$0.isSoup }
            guard let deadline = day.deadline, deadline > now, !day.noSchool, !main.isEmpty,
                  !main.contains(where: \.ordered), main.contains(where: \.canOrder),
                  reminded[day.id] == nil else { continue }
            let fire = max(deadline.addingTimeInterval(-24 * 3600), now.addingTimeInterval(5))
            let line = L("deadline_line", formatted(day.date.date, "format_day_notification"), formatted(deadline, "format_weekday_time"))
            let components = gregorian.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
            add("deadline-\(day.id)", title: L("no_lunch_title"), body: line,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
            reminded[day.id] = fire
        }
        UserDefaults.standard.set(reminded, forKey: remindedKey)
    }

    static func clearAll() {
        withCenter { $0.removeAllPendingNotificationRequests() }
        UserDefaults.standard.removeObject(forKey: remindedKey)
    }

    private static func add(_ id: String, title: String, body: String, trigger: UNNotificationTrigger? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        withCenter { $0.add(request) }
    }
}

private extension Array where Element == String {
    func joinToString() -> String { joined(separator: "\n") }
}

/// Checks for changes made outside the app. iOS decides when (and whether) this runs.
enum BackgroundCheck {
    static let identifier = "com.vasik96.nonweb.stravacz.ordercheck"

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    @MainActor
    static func run() async {
        schedule()
        guard let credentials = CredentialStore.load() else { return }
        let repository = StravaRepository()
        do {
            try await repository.login(credentials)
            let menu = try await repository.fetchMenu()
            try await OrderStateStore.lock.withLock {
                let previous = OrderStateStore.load()
                if !previous.isEmpty {
                    let changes = try await confirmedExternalChanges(previous: previous, menu: menu) {
                        try await repository.fetchMenu(fresh: true)
                    }
                    if !changes.isEmpty { Notifications.sendExternalChanges(changes.map(Notifications.describe)) }
                }
                OrderStateStore.save(orderSnapshot(menu))
            }
            Notifications.scheduleDeadlineReminders(menu)
            // Stay alive until the system has them.
            await Notifications.flush()
        } catch {
            // The next scheduled refresh tries again.
        }
    }
}
