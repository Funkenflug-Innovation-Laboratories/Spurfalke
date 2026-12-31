import Foundation

/// A proposal for a review form, never a transaction. Matching repeated readings
/// collapse into one value. A contradictory number leaves the price fields blank.
struct CarReceiptScan: Equatable {
    enum Product: Equatable {
        case unknown, petrol, grade(FuelGrade), heating
        var title: String {
            switch self {
            case .unknown: return "Sorte prüfen"
            case .petrol: return "Benzin · Sorte prüfen"
            case .grade(let grade): return grade.rawValue
            case .heating: return "Heizöl"
            }
        }
        var kind: CarReceiptDraft.Kind {
            switch self {
            case .heating: return .heating
            case .grade(let grade): return .fuel(grade)
            case .unknown, .petrol: return .fuel(.unknown)
            }
        }
    }

    struct Figures: Equatable {
        let litres, unit, total: Double
    }

    let product: Product
    let figures: Figures?
    let conflicting: Bool

    private static func matches(_ text: String, _ pattern: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .anchorsMatchLines]) else {
            return []
        }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    static func classify(_ text: String) -> Product {
        func has(_ pattern: String) -> Bool { !matches(text, pattern).isEmpty }
        let premium = has(#"\bd[i1]es[e3]l[ -]*(?:plu[s5]|premium)\b|\bdiesel\s*\+"#)
        let diesel = premium || has(#"\b(?:(?:premium|super|bio|turbo|power|ultimate|maxxmotion|v-power)[ -]*)?d[i1]es[e3]l(?:kraftstoff|fuel|[ -]?b[07])?\b|\b(?:b7|b10|hvo100|dk)\b"#)
        let petrol = has(#"\b(?:benzin|bleifrei|e[ -]?(?:5|10)|super(?:[ -]?(?:plus|95|98|100))?|eurosuper|ottokraftstoff|ro[nz][ -]?(?:95|98|100))\b(?![ -]*diesel)"#)
        if has(#"\bheiz[ -]?(?:öl|oel|ol)\b|\bHEL\s+(?:extra|schwefelarm)"#) {
            return petrol || diesel ? .unknown : .heating
        }
        if petrol && diesel { return .unknown }
        if diesel { return .grade(premium ? .premium : .diesel) }
        let octane = #"\b(?:super(?:[ -]*plus)?|bleifrei|ro[nz]|eurosuper|benzin)[ -]*(95|98|100)\b"#
        let types = Set(matches(text, octane).map { (text as NSString).substring(with: $0.range(at: 1)) })
        guard types.count <= 1 else { return .unknown }
        switch types.first {
        case "95": return .grade(.petrol95)
        case "98": return .grade(.petrol98)
        case "100": return .grade(.petrol100)
        default: return petrol ? .petrol : .unknown
        }
    }

    init(title: String, content: String) {
        guard content.utf8.count <= 128 * 1024, title.utf8.count <= 4096 else {
            product = .unknown
            figures = nil
            conflicting = true
            return
        }
        let text = content.replacingOccurrences(of: "\u{00a0}", with: " ")
            .replacingOccurrences(of: "\u{202f}", with: " ")
        let type = Self.classify(title + "\n" + text)
        product = type
        let amount = type == .heating ? #"[0-9]{1,5}"# : #"[0-9]{1,3}"#
        let number = #"(?<![\d.,])("# + amount + #"[,.][0-9]{1,3})(?![\d.,])"#
        let price = #"(?<![\d.,])([0-9]{1,3}[,.][0-9]{1,3})(?![\d.,])"#
        let unit = #"(?:liter|ltr\.?|lt\.?|l)\b"#
        func values(_ patterns: [String], group: Int = 1) -> Set<Double> {
            var result = Set<Double>()
            let source = text as NSString
            for pattern in patterns {
                for match in Self.matches(text, pattern) {
                    let s = source.substring(with: match.range(at: group)).replacingOccurrences(of: ",", with: ".")
                    if let n = Double(s), n.isFinite { result.insert(n) }
                }
            }
            return result
        }
        let pair = number + #"\s*"# + unit + #"\s*(?:x|×|\*|à|a|@|zu|je)\s*(?:eur|€)?\s*([0-9][.,]\d{2,3})(?!\d)"#
        let volumes = values([number + #"[ \t]*"# + unit + #"(?![ \t]*/)"#,
                              #"^[ \t]*(?:menge|tankmenge|liter)[ \t]*[:=]?[ \t]*"# + number, pair])
        let prices = values([#"(?:literpreis|einzelpreis|preis[ \t]*(?:je|pro)[ \t]*"# + unit
                             + #"|eur[ \t]*/[ \t]*"# + unit + #")[ \t]*[:=]?[ \t]*"# + price,
                             price + #"[ \t]*(?:€|eur)[ \t]*/[ \t]*"# + unit,
                             #"(?:^|\s)([0-9][.,][0-9]{3})\s*(?:eur|€)?\s*/\s*"# + unit])
            .union(values([pair], group: 2))
        let totals = values([#"(?:gesamtbetrag|endbetrag|zu zahlen|summe|gesamt)(?![\p{L}])[ \t]*[:=]?[ \t]*(?:eur|€)?[ \t]*(?<![\d.,])([0-9]{1,6}[,.][0-9]{1,3})(?![\d.,])"#])
        let ambiguous = volumes.count > 1 || prices.count > 1 || totals.count > 1
        guard !ambiguous, let volume = volumes.first, let unitPrice = prices.first,
              volume >= 1, volume <= (type == .heating ? 50_000 : 300), (0.5...4).contains(unitPrice) else {
            figures = nil
            conflicting = ambiguous
            return
        }
        let expected = volume * unitPrice
        let paid = totals.first ?? (expected * 100).rounded() / 100
        guard paid > 0, !CarReceiptDraft.Review(litres: volume, expected: expected, amount: paid).mismatch else {
            figures = nil
            conflicting = true
            return
        }
        figures = Figures(litres: volume, unit: unitPrice, total: paid)
        conflicting = false
    }
}
