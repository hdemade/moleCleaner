import Foundation

/// Traduit en français les textes que Mole affiche en anglais.
///
/// Mole n'a pas de version française et ses phrases peuvent changer d'une version à l'autre :
/// une phrase inconnue est affichée telle quelle. Les journaux complets restent en anglais, pour
/// pouvoir être comparés à la sortie de `mo`.
enum MoleText {
    enum Mode {
        /// La tâche a été exécutée : « DNS cache flushed » → « Cache DNS vidé ».
        case done
        /// Simple aperçu, rien n'a été fait : « DNS cache flushed » → « Vider le cache DNS ».
        case preview
    }

    static func localize(_ text: String, mode: Mode = .done) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return trimmed }
        let key = trimmed.lowercased()
        if mode == .preview, let planned = MoleTextTables.planned[key] { return planned }
        if mode == .preview, let planned = firstMatch(in: plannedPatterns, text: trimmed, mode: mode) { return planned }
        if let known = MoleTextTables.known[key] { return known }
        // Phrase entière d'abord : certaines contiennent elles-mêmes « · » ou « | ».
        if let sentence = firstMatch(in: patterns, text: trimmed, mode: mode) { return sentence }
        // Résumés : « 14 unchanged | 2 skipped ».
        if trimmed.contains(" | ") {
            return trimmed.components(separatedBy: " | ").map { localize($0, mode: mode) }.joined(separator: " · ")
        }
        // Lignes de nettoyage : « User app cache · 7 items, 466.1MB ».
        if trimmed.contains(" · ") {
            let parts = trimmed.components(separatedBy: " · ")
            return ([localizeLabel(parts[0])] + parts.dropFirst().map { localize($0, mode: mode) }).joined(separator: " · ")
        }
        return units(counts(trimmed))
    }

    /// Mole écrit cette phrase dans l'aperçu qu'il y ait ou non quelque chose à nettoyer.
    private static let ambiguousPlan = "app saved states optimized"

    static func isAmbiguousPlan(_ text: String) -> Bool { text.lowercased() == ambiguousPlan }

    /// Vrai si, dans un aperçu, la phrase annonce un changement que Mole ferait.
    static func isPlanned(_ text: String) -> Bool {
        let key = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard key != ambiguousPlan else { return false }
        return key.hasPrefix("would ") || MoleTextTables.planned[key] != nil
            || firstMatch(in: plannedPatterns, text: key, mode: .preview) != nil
    }

    /// Nom d'un élément à nettoyer : « npm cache » → « Cache npm ». Réservé à ces noms courts, car
    /// ces motifs déformeraient une phrase complète.
    static func localizeLabel(_ text: String) -> String {
        MoleTextTables.known[text.lowercased()]
            ?? firstMatch(in: patterns, text: text, mode: .done)
            ?? firstMatch(in: labelPatterns, text: text, mode: .done)
            ?? units(counts(text))
    }

    /// Lignes d'un résumé, sans celles qui n'ont de sens que dans un terminal.
    static func summaryDetails(_ details: [String], mode: Mode = .done) -> [String] {
        details
            .filter { !$0.localizedCaseInsensitiveContains("--dry-run") }
            // Mole met parfois son glyphe (« ◎ », « ⊙ »…) dans le résumé.
            .map { localize(MoleParse.classify($0).1, mode: mode) }
    }

    /// « 1.32GB » → « 1,32 Go », « 106,48 GB » → « 106,48 Go », « 0B » → « 0 o ».
    static func units(_ text: String) -> String {
        let names = ["b": "o", "byte": "octet", "bytes": "octets", "kb": "Ko", "mb": "Mo", "gb": "Go", "tb": "To"]
        return replace(unitRegex, in: text) { groups in
            let number = groups[1].replacingOccurrences(of: ".", with: ",")
            return number + "\u{00A0}" + (names[groups[2].lowercased()] ?? groups[2])
        }
    }

    /// « 1d 3h 49m » → « 1 j 3 h 49 min ».
    static func duration(_ text: String) -> String {
        let names = ["d": "j", "h": "h", "m": "min", "s": "s"]
        return replace(durationRegex, in: text) { $0[1] + "\u{00A0}" + (names[$0[2]] ?? $0[2]) }
    }

    // MARK: - Mécanique

    private static let unitRegex = regex("\\b([0-9]+(?:[.,][0-9]+)?)[\\s\\u00A0\\u202F]?(bytes|byte|KB|MB|GB|TB|B)\\b")
    private static let durationRegex = regex("\\b([0-9]+)\\s?([dhms])\\b")
    private static let countRegex = regex("\\b([0-9]+) (items?|dirs?|files?|apps?|projects?|simulators?|builds?)\\b")

    private static let patterns = MoleTextTables.patterns.map { (regex("^" + $0.0 + "$"), $0.1) }
    private static let plannedPatterns = MoleTextTables.plannedPatterns.map { (regex("^" + $0.0 + "$"), $0.1) }
    private static let labelPatterns = MoleTextTables.labelPatterns.map { (regex("^" + $0.0 + "$"), $0.1) }

    private static func firstMatch(in patterns: [(NSRegularExpression, String)], text: String, mode: Mode) -> String? {
        for (regex, template) in patterns {
            if let result = apply(regex, template, to: text, mode: mode) { return result }
        }
        return nil
    }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
    }

    private static func counts(_ text: String) -> String {
        replace(countRegex, in: text) { groups in
            let plural = groups[1] == "0" || groups[1] == "1" ? "" : "s"
            let noun: String
            switch groups[2].lowercased().prefix(3) {
            case "ite": noun = "élément"
            case "dir": noun = "dossier"
            case "app": noun = "app"
            case "pro": noun = "projet"
            case "sim": noun = "simulateur"
            case "bui": noun = "archive"
            default: noun = "fichier"
            }
            return "\(groups[1]) \(noun)\(plural)"
        }
    }

    /// Remplace `$1`, `$2`… du modèle par les groupes capturés, eux-mêmes traduits.
    private static func apply(_ regex: NSRegularExpression, _ template: String, to text: String, mode: Mode) -> String? {
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        var result = template
        for index in 1..<max(match.numberOfRanges, 1) {
            let group = Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
            result = result.replacingOccurrences(of: "$\(index)", with: localize(group, mode: mode))
        }
        return result
    }

    private static func replace(_ regex: NSRegularExpression, in text: String, with transform: ([String]) -> String) -> String {
        var result = ""
        var position = text.startIndex
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            let groups = (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
            result += text[position..<range.lowerBound] + transform(groups)
            position = range.upperBound
        }
        return result + text[position...]
    }
}
