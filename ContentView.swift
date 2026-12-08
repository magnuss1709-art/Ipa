import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: CustomerStore
    @Binding var showRecorder: Bool
    @State private var search = ""
    @AppStorage("autoStart") private var autoStart = true
    @AppStorage("useReminders") private var useReminders = ReminderManager.defaultUseReminders
    @State private var showNotice = false

    private var filtered: [Customer] {
        let sorted = store.customers.sorted { $0.lastActivity > $1.lastActivity }
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return sorted }
        return sorted.filter { c in
            c.name.lowercased().contains(q)
                || c.address.lowercased().contains(q)
                || c.notes.contains { $0.text.lowercased().contains(q) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if filtered.isEmpty {
                    ContentUnavailableView(
                        "Ingen kunder endnu",
                        systemImage: "mic.circle",
                        description: Text("Tryk på Optag efter din næste fremvisning.")
                    )
                }
                ForEach(filtered) { customer in
                    NavigationLink(value: customer.id) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(customer.name).font(.headline)
                            if !customer.address.isEmpty {
                                Text(customer.address)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            if let next = customer.nextFollowUp {
                                Label {
                                    Text(next.due, format: .dateTime.day().month().hour().minute())
                                } icon: {
                                    Image(systemName: "bell.fill")
                                }
                                .font(.caption)
                                .foregroundStyle(.orange)
                            }
                            if let last = customer.notes.last {
                                Text(last.text)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    let ids = offsets.map { filtered[$0].id }
                    ids.forEach { store.delete($0) }
                }
            }
            .navigationTitle("Kunder")
            .searchable(text: $search, prompt: "Søg navn, adresse eller notat")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Toggle("Start optagelse når appen åbnes", isOn: $autoStart)
                        Toggle("Læg påmindelser i Påmindelser-appen", isOn: $useReminders)
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .navigationDestination(for: UUID.self) { id in
                CustomerDetailView(customerID: id)
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    showRecorder = true
                } label: {
                    Label("Optag notat", systemImage: "mic.fill")
                        .font(.title3.bold())
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.red, in: RoundedRectangle(cornerRadius: 16))
                        .foregroundStyle(.white)
                }
                .padding()
                .background(.bar)
            }
        }
        .fullScreenCover(isPresented: $showRecorder) {
            RecordView()
        }
        .onAppear {
            if UserDefaults.standard.bool(forKey: ReminderManager.noticeKey) {
                UserDefaults.standard.set(false, forKey: ReminderManager.noticeKey)
                showNotice = true
            }
        }
        .alert("Påmindelser-appen", isPresented: $showNotice) {
            Button("OK") {}
        } message: {
            Text("Adgang til Påmindelser-appen virkede ikke, så den er slået fra. Påmindelser kommer som notifikationer i stedet.")
        }
    }
}
