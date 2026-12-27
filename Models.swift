import Foundation

struct Note: Identifiable, Codable, Hashable {
    var id = UUID()
    var date = Date()
    var text: String
    var address: String? = nil
    var appointment: String? = nil
    var photos: [String]? = nil
}

struct FollowUp: Identifiable, Codable, Hashable {
    var id = UUID()
    var due: Date
    var keywords: String
    var done = false
    /// Id på påmindelsen i iPhones Påmindelser-app (hvis den blev oprettet dér).
    var reminderID: String? = nil
    var address: String? = nil
}

/// Kladde til en påmindelse, før den bliver gemt.
struct FollowUpDraft {
    var due: Date
    var keywords: String
}

struct Customer: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var address: String
    var phone: String
    var email: String
    var contact: String
    var notes: [Note]
    var followUps: [FollowUp]

    enum CodingKeys: String, CodingKey {
        case id, name, address, phone, email, contact, notes, followUps
    }

    init(
        id: UUID = UUID(),
        name: String,
        address: String,
        phone: String = "",
        email: String = "",
        contact: String = "",
        notes: [Note] = [],
        followUps: [FollowUp] = []
    ) {
        self.id = id
        self.name = name
        self.address = address
        self.phone = phone
        self.email = email
        self.contact = contact
        self.notes = notes
        self.followUps = followUps
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        address = try c.decodeIfPresent(String.self, forKey: .address) ?? ""
        phone = try c.decodeIfPresent(String.self, forKey: .phone) ?? ""
        email = try c.decodeIfPresent(String.self, forKey: .email) ?? ""
        contact = try c.decodeIfPresent(String.self, forKey: .contact) ?? ""
        notes = try c.decodeIfPresent([Note].self, forKey: .notes) ?? []
        followUps = try c.decodeIfPresent([FollowUp].self, forKey: .followUps) ?? []
    }

    var lastActivity: Date {
        notes.map(\.date).max() ?? .distantPast
    }

    var nextFollowUp: FollowUp? {
        followUps.filter { !$0.done }.min { $0.due < $1.due }
    }
}
