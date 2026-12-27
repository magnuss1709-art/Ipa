import Foundation

/// Finder "påmind mig om 5 dage klokken 9"-agtige sætninger i en dansk optagelse.
enum FollowUpParser {
    struct Result {
        var date: Date
        var keywords: String
    }

    private static let triggerPhrases = [
        "påmind", "påmindelse", "mind mig", "husk mig", "husk at",
        "følg op", "følge op", "følger op", "opfølgning", "ring tilbage", "ringe tilbage", "tage fat", "tag fat"
    ]

    private static let numberWords: [String: Int] = [
        "en": 1, "et": 1, "to": 2, "tre": 3, "fire": 4, "fem": 5, "seks": 6,
        "syv": 7, "otte": 8, "ni": 9, "ti": 10, "elleve": 11, "tolv": 12,
        "tretten": 13, "fjorten": 14, "femten": 15, "seksten": 16, "sytten": 17,
        "atten": 18, "nitten": 19, "tyve": 20, "tredive": 30
    ]

    private static let weekdays: [String: Int] = [
        "søndag": 1, "mandag": 2, "tirsdag": 3, "onsdag": 4,
        "torsdag": 5, "fredag": 6, "lørdag": 7
    ]

    private static let stopwords: Set<String> = [
        "og", "i", "jeg", "det", "at", "den", "til", "er", "som", "på", "de", "med", "han",
        "af", "for", "ikke", "der", "var", "mig", "sig", "men", "har", "om", "vi", "min",
        "havde", "ham", "hun", "nu", "over", "da", "fra", "du", "ud", "sin", "dem", "os",
        "op", "man", "hans", "hvor", "eller", "hvad", "skal", "selv", "her", "alle", "vil",
        "blev", "kunne", "ind", "når", "være", "dog", "noget", "ville", "deres", "efter",
        "ned", "skulle", "denne", "end", "dette", "også", "under", "have", "dig", "anden",
        "hende", "alt", "meget", "mod", "disse", "hvis", "din", "nogle", "hos", "blive",
        "mange", "bliver", "været", "sådan", "kunden", "kunde", "hedder", "påmind",
        "påmindelse", "mind", "husk", "følg", "følge", "ring", "ringe", "tilbage", "tage",
        "tag", "fat", "så", "lige", "bare", "altså", "gerne", "ønsker", "søger", "fik",
        "får", "kan", "kommer", "snakket", "snakkede", "sagde", "siger", "dage", "dag",
        "uge", "uger", "måned", "måneder", "klokken", "tak", "okay", "lidt", "cirka",
        "fordi", "derfor", "ved", "næste", "morgen", "overmorgen", "mandag", "tirsdag",
        "onsdag", "torsdag", "fredag", "lørdag", "søndag", "halv", "kvart", "fremvisning",
        "fremvisningen", "snakkede", "snakke", "talte", "tale", "meget", "mere", "andet",
        "andre", "ligeså", "faktisk", "derefter", "dagen", "måske", "skulle", "gøre"
    ]

    // MARK: - Offentlig API

    static func parse(_ text: String, name: String, address: String, now: Date = Date()) -> Result? {
        let lower = text.lowercased()
            .replacingOccurrences(of: "om et par ", with: "om 2 ")
        guard triggerPhrases.contains(where: { lower.contains($0) }) else { return nil }

        let cal = Calendar.current

        // "om 2 timer" / "om 30 minutter" regnes fra nu.
        let soon = #"\bom\s+(\d{1,3}|en|to|tre|fire|fem|ti)\s+(timer|time|minutter)\b"#
        if let g = captures(soon, in: lower), g.count == 2 {
            let n = Int(g[0]) ?? numberWords[g[0]] ?? 1
            let due = now.addingTimeInterval(TimeInterval(n * (g[1] == "minutter" ? 60 : 3600)))
            let kw = keywords(in: text, excluding: [name, address])
            return Result(date: due, keywords: kw.isEmpty ? "Følg op" : kw)
        }

        let time = findTime(in: lower)
        var day = findDay(in: lower, now: now)

        if day == nil, time != nil {
            day = cal.startOfDay(for: now)
        }
        guard let day else { return nil }

        let (hour, minute) = time ?? (9, 0)
        guard var due = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day) else {
            return nil
        }
        if due <= now, time != nil, findDay(in: lower, now: now) == nil {
            due = cal.date(byAdding: .day, value: 1, to: due) ?? due
        }

        let kw = keywords(in: text, excluding: [name, address])
        return Result(date: due, keywords: kw.isEmpty ? "Følg op" : kw)
    }

    static func keywords(in text: String, excluding extra: [String]) -> String {
        let excluded = Set(
            extra
                .flatMap { $0.lowercased().components(separatedBy: CharacterSet.letters.inverted) }
                .filter { !$0.isEmpty }
        )

        let tokens = text.lowercased()
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { $0.count >= 4 && !stopwords.contains($0) && !excluded.contains($0) }

        var counts: [String: Int] = [:]
        var firstIndex: [String: Int] = [:]
        for (i, t) in tokens.enumerated() {
            counts[t, default: 0] += 1
            if firstIndex[t] == nil { firstIndex[t] = i }
        }

        let top = counts.keys
            .sorted {
                if counts[$0]! != counts[$1]! { return counts[$0]! > counts[$1]! }
                if $0.count != $1.count { return $0.count > $1.count }
                return firstIndex[$0]! < firstIndex[$1]!
            }
            .prefix(6)

        return top
            .sorted { firstIndex[$0]! < firstIndex[$1]! }
            .joined(separator: ", ")
    }

    // MARK: - Dato

    private static func findDay(in lower: String, now: Date) -> Date? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let numAlt = numberWords.keys.sorted { $0.count > $1.count }.joined(separator: "|")

        let relative = #"\bom\s+(\d{1,3}|\#(numAlt))\s+(dag|dage|uge|uger|måned|måneder|mdr)\b"#
        if let g = captures(relative, in: lower), g.count == 2 {
            let n = Int(g[0]) ?? numberWords[g[0]] ?? 1
            switch g[1] {
            case "dag", "dage":
                return cal.date(byAdding: .day, value: n, to: today)
            case "uge", "uger":
                return cal.date(byAdding: .day, value: n * 7, to: today)
            default:
                return cal.date(byAdding: .month, value: n, to: today)
            }
        }

        if lower.contains("overmorgen") {
            return cal.date(byAdding: .day, value: 2, to: today)
        }
        if lower.contains("i morgen") || lower.contains("imorgen") {
            return cal.date(byAdding: .day, value: 1, to: today)
        }
        if lower.contains("næste uge") {
            return cal.nextDate(
                after: today,
                matching: DateComponents(weekday: 2),
                matchingPolicy: .nextTime
            )
        }
        if lower.contains("næste måned") {
            return cal.date(byAdding: .month, value: 1, to: today)
        }

        var best: (pos: Int, weekday: Int)?
        for (word, num) in weekdays {
            if let r = lower.range(of: #"\b\#(word)\b"#, options: .regularExpression) {
                let pos = lower.distance(from: lower.startIndex, to: r.lowerBound)
                if best == nil || pos < best!.pos { best = (pos, num) }
            }
        }
        if let best {
            return cal.nextDate(
                after: today,
                matching: DateComponents(weekday: best.weekday),
                matchingPolicy: .nextTime
            )
        }
        return nil
    }

    // MARK: - Klokkeslæt

    private static func findTime(in lower: String) -> (Int, Int)? {
        let numAlt = numberWords
            .filter { $0.value <= 24 }
            .keys
            .sorted { $0.count > $1.count }
            .joined(separator: "|")

        let pattern = #"(?:klokken|kl\.?)\s*(halv\s+|kvart\s+over\s+|kvart\s+i\s+)?(\d{1,2}|\#(numAlt))\b(?:[:.](\d{2}))?"#
        guard let g = captures(pattern, in: lower), g.count == 3 else { return nil }

        let prefix = g[0].trimmingCharacters(in: .whitespaces)
        var hour = Int(g[1]) ?? numberWords[g[1]] ?? 9
        var minute = Int(g[2]) ?? 0

        switch prefix {
        case "halv":
            hour = (hour == 1) ? 12 : hour - 1
            minute = 30
        case "kvart over":
            minute = 15
        case "kvart i":
            hour = (hour == 1) ? 12 : hour - 1
            minute = 45
        default:
            break
        }

        if hour >= 1 && hour <= 6 { hour += 12 }
        guard hour < 24, minute < 60 else { return nil }
        return (hour, minute)
    }

    // MARK: - Hjælper

    private static func captures(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        else { return nil }
        return (1..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            guard r.location != NSNotFound, let rr = Range(r, in: text) else { return "" }
            return String(text[rr])
        }
    }
}
