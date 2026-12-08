import Foundation

@MainActor
final class CustomerStore: ObservableObject {
    @Published private(set) var customers: [Customer] = []

    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("kunder.json")
    }()

    init() {
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let list = try? decoder.decode([Customer].self, from: data) {
            customers = list
        }
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(customers) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private static func normalize(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    func match(name: String, address: String) -> Customer? {
        let a = Self.normalize(address)
        if !a.isEmpty, let hit = customers.first(where: { Self.normalize($0.address) == a }) {
            return hit
        }
        let n = Self.normalize(name)
        if !n.isEmpty, let hit = customers.first(where: { Self.normalize($0.name) == n }) {
            return hit
        }
        return nil
    }

    func save(name: String, address: String, text: String, followUp: FollowUpDraft? = nil) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = Note(text: text.trimmingCharacters(in: .whitespacesAndNewlines))

        let index: Int
        if let existing = match(name: cleanName, address: cleanAddress),
           let idx = customers.firstIndex(where: { $0.id == existing.id }) {
            customers[idx].notes.append(note)
            if customers[idx].address.isEmpty { customers[idx].address = cleanAddress }
            if customers[idx].name.isEmpty { customers[idx].name = cleanName }
            index = idx
        } else {
            let customer = Customer(
                name: cleanName.isEmpty ? "Ukendt kunde" : cleanName,
                address: cleanAddress,
                notes: [note]
            )
            customers.append(customer)
            index = customers.count - 1
        }

        var created: (customerID: UUID, followUp: FollowUp, name: String, address: String)?
        if let draft = followUp {
            let fu = FollowUp(due: draft.due, keywords: draft.keywords)
            customers[index].followUps.append(fu)
            created = (customers[index].id, fu, customers[index].name, customers[index].address)
        }

        // Gem først, så intet går tabt, selv hvis påmindelsen driller.
        persist()

        if let created {
            Task {
                let rid = await ReminderManager.shared.createFollowUp(
                    id: created.followUp.id,
                    customerName: created.name,
                    address: created.address,
                    keywords: created.followUp.keywords,
                    date: created.followUp.due
                )
                attachReminder(customerID: created.customerID, followUpID: created.followUp.id, reminderID: rid)
            }
        }
    }

    private func attachReminder(customerID: UUID, followUpID: UUID, reminderID: String?) {
        guard let ci = customers.firstIndex(where: { $0.id == customerID }),
              let fi = customers[ci].followUps.firstIndex(where: { $0.id == followUpID })
        else { return }
        customers[ci].followUps[fi].reminderID = reminderID
        persist()
    }

    func update(_ id: UUID, _ change: (inout Customer) -> Void) {
        guard let idx = customers.firstIndex(where: { $0.id == id }) else { return }
        change(&customers[idx])
        persist()
    }

    private func removeExternal(_ followUps: [FollowUp]) {
        ReminderManager.shared.cancel(ids: followUps.map(\.id))
        for fu in followUps {
            if let rid = fu.reminderID {
                ReminderManager.shared.deleteReminder(id: rid)
            }
        }
    }

    func delete(_ id: UUID) {
        if let customer = customers.first(where: { $0.id == id }) {
            removeExternal(customer.followUps)
        }
        customers.removeAll { $0.id == id }
        persist()
    }

    func deleteNote(customerID: UUID, noteID: UUID) {
        update(customerID) { $0.notes.removeAll { $0.id == noteID } }
    }

    func toggleFollowUp(customerID: UUID, followUpID: UUID) {
        guard let ci = customers.firstIndex(where: { $0.id == customerID }),
              let fi = customers[ci].followUps.firstIndex(where: { $0.id == followUpID })
        else { return }

        customers[ci].followUps[fi].done.toggle()
        let fu = customers[ci].followUps[fi]
        let customer = customers[ci]
        persist()

        if let rid = fu.reminderID {
            ReminderManager.shared.setReminderCompleted(id: rid, completed: fu.done)
        } else if fu.done {
            ReminderManager.shared.cancel(ids: [fu.id])
        } else {
            Task {
                await ReminderManager.shared.schedule(
                    id: fu.id,
                    customerName: customer.name,
                    keywords: fu.keywords,
                    date: fu.due
                )
            }
        }
    }

    func deleteFollowUp(customerID: UUID, followUpID: UUID) {
        if let fu = customers.first(where: { $0.id == customerID })?
            .followUps.first(where: { $0.id == followUpID }) {
            removeExternal([fu])
        }
        update(customerID) { $0.followUps.removeAll { $0.id == followUpID } }
    }
}
