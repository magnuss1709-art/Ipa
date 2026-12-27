import SwiftUI

/// Tilføj kunde og note uden at optage.
struct AddCustomerView: View {
    @EnvironmentObject private var store: CustomerStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var contact = ""
    @State private var address = ""
    @State private var phone = ""
    @State private var email = ""
    @State private var text = ""
    @State private var photos: [String] = []

    var body: some View {
        NavigationStack {
            Form {
                Section("Kunde") {
                    TextField("Navn", text: $name)
                    TextField("Kontaktperson", text: $contact)
                    TextField("Adresse", text: $address)
                    TextField("Telefon", text: $phone).keyboardType(.phonePad)
                    TextField("Email", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section("Notat") {
                    TextEditor(text: $text).frame(minHeight: 120)
                }
                Section("Billeder") {
                    if !photos.isEmpty {
                        PhotoStrip(files: photos) { file in
                            PhotoStore.delete([file])
                            photos.removeAll { $0 == file }
                        }
                    }
                    PhotoButtons { photos = PhotoStore.merge(photos, $0) }
                }
            }
            .navigationTitle("Ny kunde / note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuller") {
                        PhotoStore.delete(photos)
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Gem") {
                        store.save(name: name, address: address, phone: phone, email: email,
                                   contact: contact, text: text, photos: photos)
                        dismiss()
                    }
                    .disabled([name, address, phone, email, text].allSatisfy {
                        $0.trimmingCharacters(in: .whitespaces).isEmpty
                    } && photos.isEmpty)
                }
            }
        }
        .interactiveDismissDisabled()
    }
}
