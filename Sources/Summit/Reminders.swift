import Foundation
import SummitCore
import UserNotifications

/// macOS notifications for tax returns: a week before and on the day, at 9:00.
enum Reminders {
    static let prefix = "summit.tax."

    /// Notifications need a real app bundle (not `swift run`).
    static var available: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app") }

    static func requestPermission() async -> Bool {
        guard available else { return false }
        return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func status() async -> UNAuthorizationStatus {
        guard available else { return .denied }
        return await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func reschedule(db: AppDatabase, enabled: Bool) {
        guard available else { return }
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
            guard enabled, let filed = try? db.filedReturns() else { return }
            let today = Dates.today()
            for d in TaxDeadlines.all(today: today, filed: filed) where !d.isFiled && d.due >= today {
                let what = d.kind == .vat ? "File and pay VAT for \(d.period) in Mijn Belastingdienst Zakelijk."
                                          : "File your income tax return for \(d.period)."
                schedule(center, id: "\(prefix)\(d.id).week", on: Day.add(days: -7, to: d.due), today: today,
                         title: "\(d.title) due in a week", body: what + " Deadline: \(d.due).")
                schedule(center, id: "\(prefix)\(d.id).day", on: d.due, today: today,
                         title: "\(d.title) is due today", body: what + " Mark it as filed in Summit's Business tab.")
            }
        }
    }

    private static func schedule(_ center: UNUserNotificationCenter, id: String, on day: String, today: String, title: String, body: String) {
        guard day >= today, let date = Day.date(day) else { return }
        var c = Calendar(identifier: .gregorian).dateComponents(in: TimeZone(identifier: "Europe/Amsterdam")!, from: date)
        c.hour = 9; c.minute = 0; c.second = 0
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(year: c.year, month: c.month, day: c.day, hour: 9, minute: 0),
                                                    repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    static func sendTest() {
        guard available else { return }
        let content = UNMutableNotificationContent()
        content.title = "Summit reminders are on"
        content.body = "You'll get a note a week before each VAT and income tax deadline, and on the day."
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "\(prefix)test", content: content,
                                  trigger: UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)))
    }
}
