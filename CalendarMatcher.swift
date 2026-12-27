import Foundation
import EventKit
import Contacts

/// Et forslag fra kalenderen: en aftale og evt. den kontakt, der hører til.
struct AppointmentSuggestion: Identifiable, Sendable {
    let id = UUID()
    var title: String
    var start: Date
    var name: String
    var contact: String
    var address: String
    var phone: String
    var email: String

    var label: String {
        let time = start.formatted(date: .omitted, time: .shortened)
        return contact.isEmpty ? "\(time) \(title)" : "\(time) \(title) – \(contact)"
    }
}

private struct Appointment: Sendable {
    var title: String
    var start: Date
    var location: String
    var notes: String
    var guests: [Guest]
}

private struct Guest: Sendable {
    var name: String
    var email: String
    var phone: String
}

private struct ContactInfo: Sendable {
    var name: String
    var given: String
    var family: String
    var phones: [String]
    var emails: [String]
    var addresses: [String]
}

@MainActor
enum CalendarMatcher {
    static let enabledKey = "useCalendar"
    /// Kun denne kalender bruges.
    static let accountName = "Lassenerhverv"
    static let calendarName = "Kalender"
    private static let inFlightKey = "calendarRequestInFlight"

    /// Hvis appen døde midt i en tilladelses-forespørgsel, slå opslaget fra.
    static func configure() {
        let d = UserDefaults.standard
        d.register(defaults: [enabledKey: true])
        if d.bool(forKey: inFlightKey) {
            d.set(false, forKey: inFlightKey)
            d.set(false, forKey: enabledKey)
        }
    }

    /// Aftaler der er i gang, sluttede inden for 2 timer, eller starter om højst 15 minutter.
    static func suggestions(at time: Date) async -> (list: [AppointmentSuggestion], calendarMissing: Bool) {
        guard UserDefaults.standard.bool(forKey: enabledKey) else { return ([], false) }

        let store = EKEventStore()
        guard await guarded({ (try? await store.requestFullAccessToEvents()) ?? false }) else { return ([], false) }

        let calendars = store.calendars(for: .event).filter {
            $0.title.caseInsensitiveCompare(calendarName) == .orderedSame
                && $0.source.title.caseInsensitiveCompare(accountName) == .orderedSame
        }
        // Tom liste må ikke gives videre: så søger EventKit i alle kalendere.
        guard !calendars.isEmpty else { return ([], true) }

        let from = time.addingTimeInterval(-2 * 3600)
        let to = time.addingTimeInterval(15 * 60)
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: calendars)

        func distance(_ e: EKEvent) -> TimeInterval {
            max(0, e.startDate.timeIntervalSince(time), time.timeIntervalSince(e.endDate))
        }

        let appointments = store.events(matching: predicate)
            .filter {
                !$0.isAllDay && $0.status != .canceled
                    && !($0.title ?? "").lowercased().hasPrefix("kørsel")
            }
            .sorted {
                distance($0) != distance($1) ? distance($0) < distance($1) : $0.startDate > $1.startDate
            }
            .map { event -> Appointment in
                var seen = Set<String>()
                let guests = ((event.attendees ?? []) + [event.organizer].compactMap { $0 })
                    .filter { !$0.isCurrentUser && $0.participantType != .room && $0.participantType != .resource }
                    .compactMap { p -> Guest? in
                        let link = p.url.absoluteString
                        let value = String(link.drop { $0 != ":" }.dropFirst())
                        let scheme = p.url.scheme?.lowercased()
                        let email = scheme == "mailto" ? value : ""
                        let name = p.name ?? ""
                        guard seen.insert(link.lowercased()).inserted,
                              !Colleagues.contains(name: name, email: email) else { return nil }
                        return Guest(name: name, email: email, phone: scheme == "tel" ? value : "")
                    }
                return Appointment(
                    title: event.title ?? "Aftale",
                    start: event.startDate,
                    location: (event.location ?? "")
                        .replacingOccurrences(of: "\n", with: ", ")
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                    notes: event.notes ?? "",
                    guests: guests
                )
            }
        guard !appointments.isEmpty else { return ([], false) }

        let contacts = await loadContacts()
        return (appointments.flatMap { suggestions(for: $0, contacts: contacts) }, false)
    }

    private static func guarded(_ request: () async -> Bool) async -> Bool {
        let d = UserDefaults.standard
        d.set(true, forKey: inFlightKey)
        d.synchronize()
        let granted = await request()
        d.set(false, forKey: inFlightKey)
        return granted
    }

    private static func loadContacts() async -> [ContactInfo] {
        let granted = await guarded {
            (try? await CNContactStore().requestAccess(for: .contacts)) ?? false
        }
        guard granted else { return [] }

        return await Task.detached { () -> [ContactInfo] in
            let keys: [CNKeyDescriptor] = [
                CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
                CNContactGivenNameKey as CNKeyDescriptor,
                CNContactFamilyNameKey as CNKeyDescriptor,
                CNContactPhoneNumbersKey as CNKeyDescriptor,
                CNContactEmailAddressesKey as CNKeyDescriptor,
                CNContactPostalAddressesKey as CNKeyDescriptor
            ]
            var list: [ContactInfo] = []
            try? CNContactStore().enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { c, _ in
                list.append(ContactInfo(
                    name: CNContactFormatter.string(from: c, style: .fullName) ?? "",
                    given: c.givenName,
                    family: c.familyName,
                    phones: c.phoneNumbers.map(\.value.stringValue),
                    emails: c.emailAddresses.map { $0.value as String },
                    addresses: c.postalAddresses.map { entry in
                        let a = entry.value
                        let city = [a.postalCode, a.city].filter { !$0.isEmpty }.joined(separator: " ")
                        return [a.street.replacingOccurrences(of: "\n", with: ", "), city]
                            .filter { !$0.isEmpty }
                            .joined(separator: ", ")
                    }
                ))
            }
            return list
        }.value
    }

    /// Kontaktperson og telefon tages kun fra titlen eller fra de vedhæftede personer (aldrig kollegaer).
    private static func suggestions(for a: Appointment, contacts: [ContactInfo]) -> [AppointmentSuggestion] {
        let titlePhone = Matching.findPhone(in: a.title)
        let titleEmail = Matching.findEmail(in: a.title)
        var cleanTitle = a.title
        for part in [titlePhone, titleEmail] where !part.isEmpty {
            cleanTitle = cleanTitle.replacingOccurrences(of: part, with: "")
        }
        cleanTitle = cleanTitle
            .replacingOccurrences(of: #"(?i)\b(tlf|tel|mobil)\b\.?:?"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " -–,;:/()|"))

        let others = contacts.filter { c in
            !Colleagues.contains(name: c.name)
                && !c.emails.contains { Colleagues.contains(name: "", email: $0) }
        }
        let words = Set(Matching.tokens(a.title))

        func fullNameInTitle(_ c: ContactInfo) -> Bool {
            let full = Matching.tokens(c.given) + Matching.tokens(c.family)
            return !c.given.isEmpty && !c.family.isEmpty && full.allSatisfy(words.contains)
        }

        func suggestion(person: String, contact c: ContactInfo?, phone: String, email: String) -> AppointmentSuggestion {
            var address = a.location
            if address.isEmpty { address = c?.addresses.first ?? "" }
            let number = !titlePhone.isEmpty ? titlePhone : (c?.phones.first ?? phone)
            let mail = !email.isEmpty ? email : (c?.emails.first ?? titleEmail)
            return AppointmentSuggestion(
                title: a.title, start: a.start,
                name: cleanTitle.isEmpty ? person : cleanTitle,
                contact: person, address: address, phone: number, email: mail
            )
        }

        var people = a.guests.map { g -> (matches: Bool, suggestion: AppointmentSuggestion) in
            let byNumber = others.first(where: { c in
                c.emails.contains { Matching.sameEmail($0, g.email) }
                    || c.phones.contains { Matching.samePhone($0, g.phone) }
            })
            let c = byNumber ?? others.first(where: {
                !g.name.isEmpty && Matching.normalize($0.name) == Matching.normalize(g.name)
            })
            let person = c?.name ?? (g.name.contains("@") ? "" : g.name)
            let matches = (c?.phones.contains { Matching.samePhone($0, titlePhone) } ?? false)
                || Matching.samePhone(g.phone, titlePhone)
                || (c.map(fullNameInTitle) ?? false)
            return (matches, suggestion(person: person.isEmpty ? g.email : person, contact: c,
                                        phone: g.phone, email: g.email))
        }

        // Passer en person med titlen, er det den person.
        if people.contains(where: { $0.matches }) { people = people.filter { $0.matches } }
        if !people.isEmpty { return people.map { $0.suggestion } }

        var hits = others.filter { c in c.phones.contains { Matching.samePhone($0, titlePhone) } }
        if hits.isEmpty { hits = others.filter(fullNameInTitle) }
        if hits.isEmpty { hits = others.filter { c in c.addresses.contains { Matching.sameAddress($0, a.location) } } }

        if hits.isEmpty {
            return [suggestion(person: "", contact: nil, phone: "", email: "")]
        }
        return hits.prefix(3).map { suggestion(person: $0.name, contact: $0, phone: "", email: "") }
    }
}
