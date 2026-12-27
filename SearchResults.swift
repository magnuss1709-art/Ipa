import SwiftUI

/// Noter og opfølgninger på de adresser, der passer til søgningen, på tværs af personer.
struct AddressHits: View {
    let customers: [Customer]
    let query: String

    private struct Hit: Identifiable {
        let id: UUID
        let customerID: UUID
        let customerName: String
        let address: String
        let date: Date
        let text: String
        let isFollowUp: Bool
    }

    private var hits: [Hit] {
        customers.flatMap { c -> [Hit] in
            let notes = c.notes.map {
                Hit(id: $0.id, customerID: c.id, customerName: c.name,
                    address: $0.address ?? c.address, date: $0.date, text: $0.text, isFollowUp: false)
            }
            let followUps = c.followUps.map {
                Hit(id: $0.id, customerID: c.id, customerName: c.name,
                    address: $0.address ?? c.address, date: $0.due, text: $0.keywords, isFollowUp: true)
            }
            return notes + followUps
        }
        .filter { Matching.address($0.address, matches: query) }
        .sorted { $0.date > $1.date }
    }

    var body: some View {
        if query.trimmingCharacters(in: .whitespaces).count >= 3, !hits.isEmpty {
            Section("På adressen") {
                ForEach(hits) { hit in
                    NavigationLink(value: hit.customerID) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(hit.address).font(.subheadline.bold())
                            Label {
                                Text("\(hit.customerName) · \(hit.date.formatted(date: .abbreviated, time: .shortened))")
                            } icon: {
                                Image(systemName: hit.isFollowUp ? "bell" : "note.text")
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            Text(hit.text).font(.footnote).lineLimit(3)
                        }
                    }
                }
            }
        }
    }
}
