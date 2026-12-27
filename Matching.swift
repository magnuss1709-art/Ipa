import Foundation

/// Fælles regler for at sammenligne telefon, email, navn og adresse.
enum Matching {
    static func normalize(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Kun cifre, uden dansk landekode.
    static func phoneDigits(_ s: String) -> String {
        var d = s.filter { $0.isASCII && $0.isNumber }
        if d.hasPrefix("0045") { d.removeFirst(4) }
        else if d.hasPrefix("45") && d.count == 10 { d.removeFirst(2) }
        return d
    }

    static func samePhone(_ a: String, _ b: String) -> Bool {
        let x = phoneDigits(a), y = phoneDigits(b)
        return x.count >= 8 && x == y
    }

    static func sameEmail(_ a: String, _ b: String) -> Bool {
        let x = a.trimmingCharacters(in: .whitespaces).lowercased()
        return !x.isEmpty && x == b.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// Navne passer, hvis alle ord i det korte navn findes i det lange ("Peter" / "Peter Hansen").
    static func compatibleNames(_ a: String, _ b: String) -> Bool {
        let x = Set(tokens(a)), y = Set(tokens(b))
        if x.isEmpty || y.isEmpty { return false }
        return x.isSubset(of: y) || y.isSubset(of: x)
    }

    static func tokens(_ s: String) -> [String] {
        s.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    private static func firstMatch(_ pattern: String, in s: String) -> String? {
        s.range(of: pattern, options: .regularExpression).map { String(s[$0]) }
    }

    /// "Nørregade 12, 8000 Aarhus" -> "nørregade12"
    private static func streetKey(_ s: String) -> String {
        let street = firstMatch(#"\p{L}[\p{L}. \-]*\s\d{1,3}(\s?\p{L}(?!\p{L}))?(?!\d)"#, in: s.lowercased())
        return normalize(street ?? s)
    }

    static func sameAddress(_ a: String, _ b: String) -> Bool {
        let x = streetKey(a)
        guard !x.isEmpty, x == streetKey(b) else { return false }
        let zip = #"(?<!\d)\d{4}(?!\d)"#
        if let za = firstMatch(zip, in: a), let zb = firstMatch(zip, in: b) { return za == zb }
        return true
    }

    /// Søgning: hvert søgeord skal findes i adressen. Husnumre skal passe præcist.
    static func address(_ address: String, matches query: String) -> Bool {
        let words = tokens(address)
        let q = tokens(query)
        guard !q.isEmpty, !words.isEmpty else { return false }
        return q.allSatisfy { term in
            words.contains { word in
                term.first?.isNumber == true && term.count < 4 ? word == term : word.hasPrefix(term)
            }
        }
    }

    static func phone(_ phone: String, matches query: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "0123456789+-() ")
        guard query.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        let q = phoneDigits(query)
        return q.count >= 4 && phoneDigits(phone).contains(q)
    }

    static func findPhone(in text: String) -> String {
        firstMatch(#"(?<!\d)(?:(?:\+45|0045)\s?)?(?:\d[ .]?){7}\d(?!\d)"#, in: text) ?? ""
    }

    static func findEmail(in text: String) -> String {
        firstMatch(#"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#, in: text) ?? ""
    }
}
