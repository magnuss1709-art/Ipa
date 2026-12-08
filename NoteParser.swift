import Foundation
import NaturalLanguage

struct ParsedNote {
    var name: String
    var address: String
}

enum NoteParser {
    private static let streetPattern =
        #"\b[\p{L}\-]*(?i:gade|vej|allé|alle|stræde|plads|boulevard|torv|vænge|park|bakke|have|høj|led|sti)\s+\d{1,3}[A-Za-z]?\b(?:,?\s+\d{4}\s+[A-ZÆØÅ][\p{L}\-]+)?"#

    private static let namePattern =
        #"(?i:hedder|kunden|kunde|ved navn|fru|hr\.?|hr|familien)\s+([A-ZÆØÅ][\p{L}'\-]+(?:\s+[A-ZÆØÅ][\p{L}'\-]+){0,2})"#

    static func parse(_ text: String) -> ParsedNote {
        let address = findAddress(in: text)
        let name = findName(in: text, excluding: address)
        return ParsedNote(name: name, address: address)
    }

    private static func firstMatch(_ pattern: String, in text: String, group: Int = 0) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = regex.firstMatch(in: text, range: range),
              let r = Range(m.range(at: group), in: text) else { return nil }
        return String(text[r])
    }

    private static func findAddress(in text: String) -> String {
        if let street = firstMatch(streetPattern, in: text) {
            return street.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.address.rawValue),
           let m = detector.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let r = Range(m.range, in: text) {
            return String(text[r])
        }
        return ""
    }

    private static func findName(in text: String, excluding address: String) -> String {
        let addressLower = address.lowercased()

        if let raw = firstMatch(namePattern, in: text, group: 1) {
            let words = raw.split(separator: " ").map(String.init)
            let kept = words.filter { !addressLower.contains($0.lowercased()) }
            if !kept.isEmpty { return kept.joined(separator: " ") }
        }

        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        var found: [String] = []
        tagger.enumerateTags(
            in: text.startIndex..<text.endIndex,
            unit: .word,
            scheme: .nameType,
            options: [.omitWhitespace, .omitPunctuation, .joinNames]
        ) { tag, range in
            if tag == .personalName {
                let candidate = String(text[range])
                if !addressLower.contains(candidate.lowercased()) {
                    found.append(candidate)
                }
            }
            return true
        }
        return found.first ?? ""
    }
}
