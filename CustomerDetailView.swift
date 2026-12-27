import SwiftUI

struct CustomerDetailView: View {
    @EnvironmentObject private var store: CustomerStore
    let customerID: UUID
    @State private var newText = ""
    @State private var newPhotos: [String] = []

    private var customer: Customer? {
        store.customers.first { $0.id == customerID }
    }

    private func binding(_ keyPath: WritableKeyPath<Customer, String>) -> Binding<String> {
        Binding(
            get: { store.customers.first { $0.id == customerID }?[keyPath: keyPath] ?? "" },
            set: { newValue in store.update(customerID) { $0[keyPath: keyPath] = newValue } }
        )
    }

    private var mapsURL: URL? {
        guard let address = customer?.address, !address.isEmpty,
              let encoded = address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
        else { return nil }
        return URL(string: "http://maps.apple.com/?q=\(encoded)")
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "da_DK")
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    var body: some View {
        if let customer {
            Form {
                Section("Kunde") {
                    TextField("Navn", text: binding(\.name))
                    TextField("Kontaktperson", text: binding(\.contact))
                    TextField("Adresse", text: binding(\.address))
                    TextField("Telefon", text: binding(\.phone))
                        .keyboardType(.phonePad)
                    TextField("Email", text: binding(\.email))
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !customer.email.isEmpty, let mail = URL(string: "mailto:\(customer.email)") {
                        Link(destination: mail) {
                            Label("Send email", systemImage: "envelope")
                        }
                    }
                    if let url = mapsURL {
                        Link(destination: url) {
                            Label("Åbn i Kort", systemImage: "map")
                        }
                    }
                    if !customer.phone.isEmpty,
                       let tel = URL(string: "tel:\(customer.phone.filter { $0.isNumber || $0 == "+" })") {
                        Link(destination: tel) {
                            Label("Ring op", systemImage: "phone")
                        }
                    }
                }

                if !customer.followUps.isEmpty {
                    Section("Opfølgning") {
                        ForEach(customer.followUps.sorted { $0.due < $1.due }) { fu in
                            Button {
                                store.toggleFollowUp(customerID: customerID, followUpID: fu.id)
                            } label: {
                                HStack(alignment: .top, spacing: 12) {
                                    Image(systemName: fu.done ? "checkmark.circle.fill" : "bell")
                                        .foregroundStyle(fu.done ? .green : .orange)
                                        .font(.title3)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(Self.dateFormatter.string(from: fu.due))
                                            .font(.subheadline.bold())
                                        Text(fu.keywords)
                                            .font(.footnote)
                                            .foregroundStyle(.secondary)
                                    }
                                    .strikethrough(fu.done)
                                }
                            }
                            .buttonStyle(.plain)
                            if fu.reminderID == nil && !fu.done {
                                Button("Læg i Påmindelser") {
                                    store.sendToReminders(customerID: customerID, followUpID: fu.id)
                                }
                                .font(.footnote)
                                .buttonStyle(.borderless)
                            }
                        }
                        .onDelete { offsets in
                            let sorted = customer.followUps.sorted { $0.due < $1.due }
                            for index in offsets {
                                store.deleteFollowUp(customerID: customerID, followUpID: sorted[index].id)
                            }
                        }
                    }
                }

                Section("Tilføj note eller billeder") {
                    TextField("Skriv note …", text: $newText, axis: .vertical)
                    if !newPhotos.isEmpty {
                        PhotoStrip(files: newPhotos) { file in
                            PhotoStore.delete([file])
                            newPhotos.removeAll { $0 == file }
                        }
                    }
                    PhotoButtons { newPhotos = PhotoStore.merge(newPhotos, $0) }
                    Button("Gem tilføjelse") {
                        store.addNote(customerID: customerID, text: newText, photos: newPhotos)
                        newText = ""
                        newPhotos = []
                    }
                    .disabled(newText.trimmingCharacters(in: .whitespaces).isEmpty && newPhotos.isEmpty)
                }

                Section("Notater (nyeste først)") {
                    ForEach(customer.notes.sorted { $0.date > $1.date }) { note in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(Self.dateFormatter.string(from: note.date))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let appointment = note.appointment {
                                Label(appointment, systemImage: "calendar")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if let address = note.address, address != customer.address {
                                Label(address, systemImage: "mappin")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(note.text)
                            if let photos = note.photos {
                                PhotoStrip(files: photos)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .onDelete { offsets in
                        let sorted = customer.notes.sorted { $0.date > $1.date }
                        for index in offsets {
                            store.deleteNote(customerID: customerID, noteID: sorted[index].id)
                        }
                    }
                }
            }
            .navigationTitle(customer.name)
            .navigationBarTitleDisplayMode(.inline)
        } else {
            ContentUnavailableView("Kunden findes ikke", systemImage: "person.slash")
        }
    }
}
