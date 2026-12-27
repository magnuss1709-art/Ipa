import SwiftUI

/// Pakker alt data (JSON, CSV til Excel og billeder) i én zip-fil.
enum Exporter {
    static func makeZip(_ customers: [Customer]) throws -> URL {
        let fm = FileManager.default
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd-HHmm"
        let name = "Kundenotat-\(stamp.string(from: Date()))"
        let dir = fm.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        try? fm.removeItem(at: dir)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(customers).write(to: dir.appendingPathComponent("kunder.json"))

        // BOM og semikolon, så dansk Excel viser æ, ø, å og kolonner rigtigt.
        try ("\u{FEFF}" + csv(customers)).write(
            to: dir.appendingPathComponent("kunder.csv"), atomically: true, encoding: .utf8)
        try fm.copyItem(at: PhotoStore.folder, to: dir.appendingPathComponent("Billeder"))

        let zip = fm.temporaryDirectory.appendingPathComponent(name + ".zip")
        try? fm.removeItem(at: zip)
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: dir, options: .forUploading, error: &coordinationError) { temp in
            do { try fm.copyItem(at: temp, to: zip) } catch { copyError = error }
        }
        if let coordinationError { throw coordinationError }
        if let copyError { throw copyError }
        return zip
    }

    private static func csv(_ customers: [Customer]) -> String {
        func cell(_ s: String) -> String {
            // Tekst der starter med = + - @ må ikke blive til en formel i Excel.
            let safe = s.first.map { "=+-@".contains($0) } == true ? "'" + s : s
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        var rows = [["Navn", "Kontaktperson", "Adresse", "Telefon", "Email", "Type", "Dato", "Tekst", "Billeder"]]
        for c in customers {
            let base = { (address: String?) in [c.name, c.contact, address ?? c.address, c.phone, c.email] }
            if c.notes.isEmpty && c.followUps.isEmpty {
                rows.append(base(nil) + ["Kunde", "", "", ""])
            }
            for n in c.notes {
                rows.append(base(n.address) + ["Note", n.date.formatted(), n.text,
                                               (n.photos ?? []).joined(separator: ", ")])
            }
            for f in c.followUps {
                rows.append(base(f.address) + [f.done ? "Opfølgning (udført)" : "Opfølgning",
                                               f.due.formatted(), f.keywords, ""])
            }
        }
        return rows.map { $0.map(cell).joined(separator: ";") }.joined(separator: "\r\n")
    }
}

struct ExportView: View {
    @EnvironmentObject private var store: CustomerStore
    @Environment(\.dismiss) private var dismiss
    @State private var file: URL?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if let file {
                    ShareLink(item: file) {
                        Label("Del / gem \(file.lastPathComponent)", systemImage: "square.and.arrow.up")
                    }
                } else if let error {
                    Text(error).foregroundStyle(.red)
                } else {
                    ProgressView("Pakker data …")
                }
            }
            .navigationTitle("Eksportér alt")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Færdig") { dismiss() }
                }
            }
            .task {
                do { file = try Exporter.makeZip(store.customers) }
                catch { self.error = "Eksport fejlede: \(error.localizedDescription)" }
            }
        }
    }
}
