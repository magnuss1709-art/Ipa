import Foundation
import EventKit
import UserNotifications

extension Notification.Name {
    static let openedFromReminder = Notification.Name("dk.malerfirma.kundenotat.openedFromReminder")
}

final class ReminderManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderManager()

    /// Sættes til true, når brugeren åbner appen ved at trykke på en notifikation.
    var openedFromReminder = false

    private lazy var eventStore = EKEventStore()

    func configure() {
        UNUserNotificationCenter.current().delegate = self
    }

    /// Kort titel: "Følg op på Gorm Lynge (Kærvej 4)".
    static func title(name: String, address: String) -> String {
        let who = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if who.isEmpty { return place.isEmpty ? "Følg op på kunde" : "Følg op på \(place)" }
        if place.isEmpty || Matching.normalize(who) == Matching.normalize(place) { return "Følg op på \(who)" }
        return "Følg op på \(who) (\(place))"
    }

    // MARK: - Samlet indgang

    /// Opretter opfølgningen i iPhones Påmindelser-app. nil, hvis det mislykkedes.
    func createFollowUp(title: String, notes: String, date: Date) async -> String? {
        await addToReminders(title: title, notes: notes, due: date)
    }

    // MARK: - Påmindelser-appen (EventKit)

    private func addToReminders(title: String, notes: String, due: Date) async -> String? {
        let granted = (try? await eventStore.requestFullAccessToReminders()) ?? false

        guard granted,
              let calendar = eventStore.defaultCalendarForNewReminders()
                ?? eventStore.calendars(for: .reminder).first(where: \.allowsContentModifications)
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

    // MARK: - Gamle notifikationer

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
