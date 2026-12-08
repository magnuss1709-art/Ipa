import Foundation
import EventKit
import UserNotifications

extension Notification.Name {
    static let openedFromReminder = Notification.Name("dk.malerfirma.kundenotat.openedFromReminder")
}

final class ReminderManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderManager()

    static let useRemindersKey = "useReminders"
    static let inFlightKey = "reminderRequestInFlight"
    static let noticeKey = "reminderCrashNotice"

    /// I LiveContainer-versionen er Påmindelser-appen slået fra som standard.
    static var defaultUseReminders: Bool {
        #if LIVECONTAINER
        return false
        #else
        return true
        #endif
    }

    /// Sættes til true, når brugeren åbner appen ved at trykke på en notifikation.
    var openedFromReminder = false

    private lazy var eventStore = EKEventStore()

    func configure() {
        UNUserNotificationCenter.current().delegate = self
        let d = UserDefaults.standard
        d.register(defaults: [Self.useRemindersKey: Self.defaultUseReminders])

        // Hvis appen døde midt i tilladelses-forespørgslen til Påmindelser, slå funktionen fra.
        if d.bool(forKey: Self.inFlightKey) {
            d.set(false, forKey: Self.inFlightKey)
            d.set(false, forKey: Self.useRemindersKey)
            d.set(true, forKey: Self.noticeKey)
        }
    }

    // MARK: - Samlet indgang

    /// Opretter opfølgningen i Påmindelser-appen. Falder tilbage til en notifikation.
    /// Returnerer id'et på påmindelsen, hvis den blev lagt i Påmindelser-appen.
    func createFollowUp(
        id: UUID,
        customerName: String,
        address: String,
        keywords: String,
        date: Date
    ) async -> String? {
        if UserDefaults.standard.bool(forKey: Self.useRemindersKey) {
            var notes = keywords
            if !address.isEmpty { notes += "\nAdresse: \(address)" }
            if let rid = await addToReminders(
                title: "Følg op: \(customerName)",
                notes: notes,
                due: date
            ) {
                return rid
            }
        }
        await schedule(id: id, customerName: customerName, keywords: keywords, date: date)
        return nil
    }

    // MARK: - Påmindelser-appen (EventKit)

    private func addToReminders(title: String, notes: String, due: Date) async -> String? {
        let d = UserDefaults.standard
        let status = EKEventStore.authorizationStatus(for: .reminder)

        if status == .notDetermined {
            d.set(true, forKey: Self.inFlightKey)
            d.synchronize()
        }
        let granted = (try? await eventStore.requestFullAccessToReminders()) ?? false
        d.set(false, forKey: Self.inFlightKey)

        guard granted,
              let calendar = eventStore.defaultCalendarForNewReminders()
        else { return nil }

        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = title
        reminder.notes = notes
        reminder.calendar = calendar
        reminder.dueDateComponents = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: due
        )
        reminder.addAlarm(EKAlarm(absoluteDate: due))

        do {
            try eventStore.save(reminder, commit: true)
            return reminder.calendarItemIdentifier
        } catch {
            return nil
        }
    }

    func setReminderCompleted(id: String, completed: Bool) {
        guard let reminder = eventStore.calendarItem(withIdentifier: id) as? EKReminder else { return }
        reminder.isCompleted = completed
        try? eventStore.save(reminder, commit: true)
    }

    func deleteReminder(id: String) {
        guard let reminder = eventStore.calendarItem(withIdentifier: id) as? EKReminder else { return }
        try? eventStore.remove(reminder, commit: true)
    }

    // MARK: - Notifikation (reserve)

    func schedule(id: UUID, customerName: String, keywords: String, date: Date) async {
        guard date > Date() else { return }
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])

        let content = UNMutableNotificationContent()
        content.title = "Følg op: \(customerName)"
        content.body = keywords
        content.sound = .default

        let comps = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: date
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let request = UNNotificationRequest(
            identifier: id.uuidString,
            content: content,
            trigger: trigger
        )
        try? await center.add(request)
    }

    func cancel(ids: [UUID]) {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: ids.map(\.uuidString))
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        openedFromReminder = true
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .openedFromReminder, object: nil)
        }
        completionHandler()
    }
}
