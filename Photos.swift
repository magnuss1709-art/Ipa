import SwiftUI
import Photos
import PhotosUI
import UniformTypeIdentifiers

/// Billeder gemmes som filer i Documents/Billeder. Noten husker kun filnavnene.
enum PhotoStore {
    static var folder: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Billeder", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func url(_ name: String) -> URL { folder.appendingPathComponent(name) }

    static func save(_ data: Data, name: String? = nil, ext: String = "jpg") -> String? {
        let file = (name ?? UUID().uuidString) + "." + ext
        do {
            try data.write(to: url(file), options: .atomic)
            return file
        } catch {
            return nil
        }
    }

    static func delete(_ names: [String]) {
        for name in names { try? FileManager.default.removeItem(at: url(name)) }
    }

    /// Lægger nye billeder til uden dubletter.
    static func merge(_ old: [String], _ new: [String]) -> [String] {
        var keys = Set(old.map { $0.prefix { $0 != "_" } })
        var result = old
        for file in new {
            if keys.insert(file.prefix { $0 != "_" }).inserted { result.append(file) }
            else { delete([file]) }
        }
        return result
    }

    /// Henter alle billeder taget i de sidste `seconds` sekunder.
    static func recent(seconds: TimeInterval, screenshots: Bool = true) async -> (files: [String], message: String?) {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else {
            return ([], "Giv adgang til Billeder i Indstillinger.")
        }

        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@", Date().addingTimeInterval(-seconds) as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let result = PHAsset.fetchAssets(with: .image, options: options)

        var assets: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in
            if screenshots || !asset.mediaSubtypes.contains(.photoScreenshot) { assets.append(asset) }
        }

        var files: [String] = []
        for asset in assets {
            // Delen før "_" er billedets id, så samme billede ikke kommer med to gange.
            let name = Matching.normalize(asset.localIdentifier) + "_" + String(UUID().uuidString.prefix(4))
            if let found = await data(for: asset),
               let file = save(found.0, name: name,
                               ext: found.1.flatMap { UTType($0)?.preferredFilenameExtension } ?? "jpg") {
                files.append(file)
            }
        }

        var message: String?
        if status == .limited {
            message = "Appen har kun adgang til udvalgte billeder. Vælg \"Fuld adgang\" i Indstillinger."
        } else if files.isEmpty {
            message = "Ingen billeder fundet i det tidsrum."
        } else if files.count < assets.count {
            message = "\(assets.count - files.count) billeder kunne ikke hentes (tjek internet/iCloud)."
        }
        return (files, message)
    }

    private static func data(for asset: PHAsset) async -> (Data, String?)? {
        await withCheckedContinuation { c in
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, type, _, _ in
                c.resume(returning: data.map { ($0, type) })
            }
        }
    }

    /// "uden skærmbilleder", "ikke skærmbillederne", "skærmbilleder skal ikke med" osv.
    static func excludesScreenshots(in text: String) -> Bool {
        let shot = #"(skærm\s?billede\w*|skærm\s?dump\w*|screenshot\w*)"#
        let patterns = [
            #"\b(ikke|uden|undtagen|ingen|bortset fra|minus)\b[^.!?,]{0,25}?"# + shot,
            shot + #"[^.!?,]{0,25}?\b(ikke|udelades|fravælges)\b"#
        ]
        let lower = text.lowercased()
        return patterns.contains { lower.range(of: $0, options: .regularExpression) != nil }
    }

    /// "vælg alle billeder taget inden for den sidste time" -> 3600. nil hvis der ikke bedes om billeder.
    static func requestedInterval(in text: String) -> TimeInterval? {
        let lower = text.lowercased()
        let pattern = #"billede[^.!?]{0,60}?(sidste|seneste)\s+(halve\s+time|halvanden\s+time|(\d{1,3}|en|to|tre|fire|fem|ti|femten|tyve|tredive)?\s*(timer|time|minutter|minut))"#
        guard let range = lower.range(of: pattern, options: .regularExpression) else { return nil }
        let words = Matching.tokens(String(lower[range]))
        guard let unit = words.last else { return nil }
        if words.contains("halve") { return 1800 }
        if words.contains("halvanden") { return 5400 }
        let numbers = ["en": 1, "to": 2, "tre": 3, "fire": 4, "fem": 5, "ti": 10,
                       "femten": 15, "tyve": 20, "tredive": 30]
        let before = words.dropLast().last ?? ""
        let n = Int(before) ?? numbers[before] ?? 1
        return TimeInterval(n) * (unit.hasPrefix("minut") ? 60 : 3600)
    }
}

struct PhotoStrip: View {
    let files: [String]
    var onDelete: ((String) -> Void)? = nil

    var body: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(files, id: \.self) { file in
                    VStack {
                        if let image = UIImage(contentsOfFile: PhotoStore.url(file).path)?
                            .preparingThumbnail(of: CGSize(width: 240, height: 240)) {
                            ShareLink(item: PhotoStore.url(file)) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 80, height: 80)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                        if let onDelete {
                            Button("Fjern", role: .destructive) { onDelete(file) }
                                .font(.caption)
                        }
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }
}

/// Knapper til at tilføje billeder: vælg selv, eller alle fra den sidste time.
struct PhotoButtons: View {
    let add: ([String]) -> Void
    @State private var picked: [PhotosPickerItem] = []
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        PhotosPicker(selection: $picked, matching: .images) {
            Label("Vælg billeder", systemImage: "photo.on.rectangle")
        }
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            busy = true
            Task {
                var files: [String] = []
                for item in items {
                    let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let file = PhotoStore.save(data, ext: ext) {
                        files.append(file)
                    }
                }
                add(files)
                message = files.count < items.count ? "Nogle billeder kunne ikke hentes." : nil
                busy = false
            }
        }

        Button {
            busy = true
            Task {
                let found = await PhotoStore.recent(seconds: 3600)
                add(found.files)
                message = found.message
                busy = false
            }
        } label: {
            Label("Alle billeder fra sidste time", systemImage: "clock")
        }
        .disabled(busy)

        if busy { ProgressView("Henter billeder …") }
        if let message { Text(message).font(.footnote).foregroundStyle(.orange) }
    }
}
