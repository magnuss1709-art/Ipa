import SwiftUI

/// Kollegaer bliver aldrig brugt som kunde eller kontaktperson.
enum Colleagues {
    static let key = "colleagues"
    static let defaults = [
        "Ronni Bagge", "Simon Nielsen", "Jeppe Selvejer",
        "Lene Gunning", "Jasmin Hultberg Birkelund"
    ]

    static var all: [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? defaults
    }

    /// Passer på fornavn + efternavn, også i en email som "ronni.bagge@firma.dk".
    static func contains(name: String, email: String = "") -> Bool {
        let words = Set(Matching.tokens(name))
        let local = Matching.normalize(String(email.prefix { $0 != "@" }))
        return all.contains { colleague in
            let parts = Matching.tokens(colleague)
            guard let first = parts.first, let last = parts.last else { return false }
            if words.contains(first) && words.contains(last) { return true }
            return parts.count > 1 && local.contains(Matching.normalize(first))
                && local.contains(Matching.normalize(last))
        }
    }
}

struct ColleaguesView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var names = Colleagues.all
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Fornavn og efternavn", text: $newName)
                        .onSubmit(add)
                    Button("Tilføj kollega", action: add)
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Section("Ignoreres (stryg for at fjerne)") {
                    ForEach(names, id: \.self) { Text($0) }
                        .onDelete { offsets in
                            names.remove(atOffsets: offsets)
                            save()
                        }
                }
            }
            .navigationTitle("Kollegaer")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Færdig") {
                        add()
                        dismiss()
                    }
                }
            }
        }
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if !names.contains(where: { Matching.normalize($0) == Matching.normalize(name) }) {
            names.append(name)
            save()
        }
        newName = ""
    }

    private func save() {
        UserDefaults.standard.set(names, forKey: Colleagues.key)
    }
}
