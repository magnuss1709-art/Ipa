import Foundation

@MainActor
final class CustomerStore: ObservableObject {
    @Published private(set) var customers: [Customer] = []
    @Published var reminderMessage: String?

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
        } else {
            // Behold en kopi, så en ulæselig fil ikke bliver overskrevet for altid.
            let backup = fileURL.deletingLastPathComponent()
                .appendingPathComponent("kunder-fejl-\(Int(Date().timeIntervalSince1970)).json")
            try? data.write(to: backup)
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

    private static let unknownName = "Ukendt kunde"

    /// Rækkefølge: telefon, email, navn, og til sidst adresse (kun hvis navnet ikke strider imod).
    func match(name: String, address: String, phone: String = "", email: String = "") -> Customer? {
        func nameFits(_ c: Customer) -> Bool {
            name.isEmpty || c.name == Self.unknownName || Matching.compatibleNames(c.name, name)
        }
        if let hit = customers.first(where: {
            (Matching.samePhone($0.phone, phone) || Matching.sameEmail($0.email, email)) && nameFits($0)
        }) { return hit }

        let n = Matching.normalize(name)
        if !n.isEmpty {
            let named = customers.filter {
                Matching.normalize($0.name) == n
                    && (Matching.phoneDigits(phone).isEmpty || $0.phone.isEmpty)
            }
            if let hit = named.first(where: { Matching.sameAddress($0.address, address) }) ?? named.first {
                return hit
            }
        }

        return customers.first { c in
            Matching.sameAddress(c.address, address)
                && (n.isEmpty || c.name == Self.unknownName || Matching.compatibleNames(c.name, name))
                && (Matching.phoneDigits(phone).isEmpty || c.phone.isEmpty)
        }
    }

    func save(
        name: String,
        address: String,
        phone: String = "",
        email: String = "",
        contact: String = "",
        appointment: String? = nil,
        text: String,
        followUp: FollowUpDraft? = nil,
        photos: [String] = []
    ) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPhone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanContact = contact.trimmingCharacters(in: .whitespacesAndNewlines)
        let noteAddress = cleanAddress.isEmpty ? nil : cleanAddress
        let note = Note(
            text: text.trimmingCharacters(in: .whitespacesAndNewlines),
            address: noteAddress,
            appointment: appointment,
            photos: photos.isEmpty ? nil : photos
        )

        let index: Int
        if let existing = match(name: cleanName, address: cleanAddress, phone: cleanPhone, email: cleanEmail),
           let idx = customers.firstIndex(where: { $0.id == existing.id }) {
            customers[idx].notes.append(note)
            if customers[idx].address.isEmpty { customers[idx].address = cleanAddress }
            if customers[idx].phone.isEmpty { customers[idx].phone = cleanPhone }
            if customers[idx].email.isEmpty { customers[idx].email = cleanEmail }
            if !cleanContact.isEmpty { customers[idx].contact = cleanContact }
            if !cleanName.isEmpty,
               customers[idx].name.isEmpty || customers[idx].name == Self.unknownName {
                customers[idx].name = cleanName
            }
            index = idx
        } else {
            let customer = Customer(
                name: cleanName.isEmpty ? Self.unknownName : cleanName,
                address: cleanAddress,
                phone: cleanPhone,
                email: cleanEmail,
                contact: cleanContact,
                notes: [note]
            )
            customers.append(customer)
            index = customers.count - 1
        }

        var created: UUID?
        if let draft = followUp {
            let fu = FollowUp(due: draft.due, keywords: draft.keywords, address: noteAddress)
            customers[index].followUps.append(fu)
            created = fu.id
        }

        // Gem først, så intet går tabt, selv hvis påmindelsen driller.
        persist()

        if let created {
            sendToReminders(customerID: customers[index].id, followUpID: created)
        }
    }

    func sendToReminders(customerID: UUID, followUpID: UUID) {
        guard let customer = customers.first(where: { $0.id == customerID }),
              let followUp = customer.followUps.first(where: { $0.id == followUpID })
        else { return }
        let notes = [customer.contact, customer.phone].filter { !$0.isEmpty }.joined(separator: ", ")

        Task {
            let rid = await ReminderManager.shared.createFollowUp(
                title: followUp.keywords, notes: notes, date: followUp.due)
            attachReminder(customerID: customerID, followUpID: followUpID, reminderID: rid)
            // Vent til optagebilledet er lukket, ellers bliver beskeden ikke vist.
            try? await Task.sleep(nanoseconds: 900_000_000)
            let when = followUp.due.formatted(
                .dateTime.weekday(.wide).day().month(.wide).hour().minute()
                    .locale(Locale(identifier: "da_DK")))
            reminderMessage = rid != nil
                ? "Lagt i Påmindelser: \(followUp.keywords), \(when)."
                : "IKKE lagt i Påmindelser. Giv adgang under Indstillinger, og tryk \"Læg i Påmindelser\" på kunden."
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
        PhotoStore.delete(customers.first { $0.id == id }?.notes.flatMap { $0.photos ?? [] } ?? [])
        customers.removeAll { $0.id == id }
        persist()
    }

    func deleteNote(customerID: UUID, noteID: UUID) {
        let note = customers.first { $0.id == customerID }?.notes.first { $0.id == noteID }
        PhotoStore.delete(note?.photos ?? [])
        update(customerID) { $0.notes.removeAll { $0.id == noteID } }
    }

    func addNote(customerID: UUID, text: String, photos: [String]) {
        update(customerID) {
            $0.notes.append(Note(text: text, photos: photos.isEmpty ? nil : photos))
        }
    }

    func toggleFollowUp(customerID: UUID, followUpID: UUID) {
        guard let ci = customers.firstIndex(where: { $0.id == customerID }),
              let fi = customers[ci].followUps.firstIndex(where: { $0.id == followUpID })
        else { return }

        customers[ci].followUps[fi].done.toggle()
        let fu = customers[ci].followUps[fi]
        persist()

        if let rid = fu.reminderID {
            ReminderManager.shared.setReminderCompleted(id: rid, completed: fu.done)
        } else if fu.done {
            ReminderManager.shared.cancel(ids: [fu.id])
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
