import Foundation

// MARK: - Lignes de sortie

enum LineKind: Hashable {
    case section, success, action, warning, error, info, hint, sub, rule, plain
}

struct LogLine: Identifiable, Hashable {
    let id: Int
    let kind: LineKind
    /// Texte sans le glyphe de tête.
    let text: String

    init(id: Int, raw: String) {
        self.id = id
        let (kind, text) = MoleParse.classify(raw)
        self.kind = kind
        self.text = text
    }
}

struct MoleSummary: Hashable {
    let heading: String
    let details: [String]
}

struct OutputSection: Identifiable, Hashable {
    let id = UUID()
    let title: String
    var entries: [LogLine]
}

enum MoleParse {
    private static let glyphs: [(String, LineKind)] = [
        ("➤", .section), ("✓", .success), ("→", .action), ("◎", .warning), ("☻", .error),
        ("⊙", .hint), ("•", .info), ("ℹ", .info), ("⚙", .info), ("↳", .sub), ("○", .plain), ("●", .plain),
    ]

    static func classify(_ raw: String) -> (LineKind, String) {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("=====") { return (.rule, "") }
        for (glyph, kind) in glyphs where trimmed.hasPrefix(glyph) {
            let text = trimmed.dropFirst(glyph.count).trimmingCharacters(in: .whitespaces)
            return (kind, text)
        }
        // Mole 1.77 n'écrit plus ce titre en majuscules et ne lui met pas de glyphe.
        if trimmed == "Performance diagnosis" { return (.section, trimmed) }
        // Titres en majuscules (ex. « PERFORMANCE DIAGNOSIS »)
        if trimmed.count > 3, trimmed == trimmed.uppercased(), trimmed.rangeOfCharacter(from: .lowercaseLetters) == nil,
           trimmed.rangeOfCharacter(from: .letters) != nil, !trimmed.contains(":") {
            return (.section, trimmed.capitalized)
        }
        return (.plain, trimmed)
    }

    /// Bloc résumé encadré par des lignes de `=`.
    static func summary(from lines: [String]) -> MoleSummary? {
        let cleaned = lines.map { $0.trimmingCharacters(in: .whitespaces) }
        guard let end = cleaned.lastIndex(where: { $0.hasPrefix("=====") }),
              let start = cleaned[..<end].lastIndex(where: { $0.hasPrefix("=====") }) else { return nil }
        let body = cleaned[(start + 1)..<end].filter { !$0.isEmpty }
        guard let heading = body.first else { return nil }
        return MoleSummary(heading: heading, details: Array(body.dropFirst()))
    }

    /// Découpe la sortie en sections `➤ Titre`. Les lignes avant la première section vont dans `preamble`.
    static func sections(from lines: [String]) -> (preamble: [LogLine], sections: [OutputSection]) {
        var preamble: [LogLine] = []
        var sections: [OutputSection] = []
        var inSummary = false
        for (index, raw) in lines.enumerated() {
            let line = LogLine(id: index, raw: raw)
            if line.kind == .rule { inSummary.toggle(); continue }
            if inSummary || line.text.isEmpty { continue }
            if line.kind == .section {
                sections.append(OutputSection(title: line.text, entries: []))
            } else if sections.isEmpty {
                preamble.append(line)
            } else {
                sections[sections.count - 1].entries.append(line)
            }
        }
        return (preamble, sections)
    }

    private static let sizeRegex = try! NSRegularExpression(pattern: "([0-9]+(?:\\.[0-9]+)?)\\s?(B|KB|MB|GB|TB)\\b")

    /// Dernière taille trouvée dans le texte (« 476.1MB » → octets, base 1000 comme le Finder).
    static func bytes(in text: String) -> Int64? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = sizeRegex.matches(in: text, range: range).last,
              let numberRange = Range(match.range(at: 1), in: text),
              let unitRange = Range(match.range(at: 2), in: text),
              let value = Double(text[numberRange]) else { return nil }
        let multiplier: Double
        switch text[unitRange] {
        case "KB": multiplier = 1e3
        case "MB": multiplier = 1e6
        case "GB": multiplier = 1e9
        case "TB": multiplier = 1e12
        default: multiplier = 1
        }
        return Int64(value * multiplier)
    }

    static func expandTilde(_ path: String) -> String {
        path.hasPrefix("~") ? NSHomeDirectory() + path.dropFirst() : path
    }
}

// MARK: - Optimize

/// Tâches de l'aperçu d'optimisation, rangées selon ce qu'elles demandent.
struct OptimizePlan {
    /// Tâches que Mole exécuterait.
    var planned: [OutputSection] = []
    /// Avertissements, échecs et phrases inconnues : jamais présentés comme « en ordre ».
    var attention: [OutputSection] = []
    /// Tâches déjà en ordre ou ignorées.
    var settled: [OutputSection] = []
}

extension MoleParse {
    /// Le glyphe ne suffit pas : depuis Mole 1.77, toutes les lignes de l'aperçu portent « ○ ».
    static func optimizePlan(sections: [OutputSection], summary: MoleSummary?) -> OptimizePlan {
        var plan = OptimizePlan()
        var ambiguous: [OutputSection] = []
        for section in sections where !section.entries.isEmpty {
            if section.entries.contains(where: { MoleText.isPlanned($0.text) }) {
                plan.planned.append(section)
            } else if section.entries.contains(where: { MoleText.isAmbiguousPlan($0.text) }) {
                ambiguous.append(section)
            } else if section.entries.allSatisfy(isSettled) {
                plan.settled.append(section)
            } else {
                plan.attention.append(section)
            }
        }
        // Le total de Mole (« Would apply 3 optimizations ») dit si ces tâches changeraient quelque chose.
        if let count = plannedCount(summary), count <= plan.planned.count {
            plan.settled = ambiguous + plan.settled
        } else {
            plan.planned += ambiguous
        }
        return plan
    }

    private static func plannedCount(_ summary: MoleSummary?) -> Int? {
        let prefix = "Would apply "
        guard let line = summary?.details.map({ classify($0).1 }).first(where: { $0.hasPrefix(prefix) }) else { return nil }
        return Int(line.dropFirst(prefix.count).prefix(while: \.isNumber))
    }

    private static func isSettled(_ line: LogLine) -> Bool {
        guard line.kind != .warning, line.kind != .error, line.kind != .hint else { return false }
        let text = line.text.lowercased()
        let problems = ["failed", "not readable", "could not", "broken", "missing", "issues detected", "timed out", "incomplete"]
        let settled = ["already", "healthy", " valid", "no legacy", "skipped", "verified ok", "not found"]
        return !problems.contains { text.contains($0) } && settled.contains { text.contains($0) }
    }
}

// MARK: - Clean

struct CleanEntry: Identifiable, Hashable {
    let id = UUID()
    let kind: LineKind
    let label: String
    let detail: String
    let bytes: Int64?
}

struct CleanCategory: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let entries: [CleanEntry]
    var totalBytes: Int64 { entries.filter { $0.kind == .action }.compactMap(\.bytes).reduce(0, +) }
    var isEmpty: Bool { !entries.contains { $0.kind == .action || $0.kind == .warning || $0.kind == .hint } }
}

struct CleanPreview: Hashable {
    var categories: [CleanCategory] = []
    var summary: MoleSummary?
    var potentialText: String?
    var itemCount: Int?
    var freeSpace: String?
    var systemIncluded = false
    var whitelist: [String] = []
}

struct CleanListGroup: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let paths: [PathEntry]

    struct PathEntry: Identifiable, Hashable {
        let id = UUID()
        let path: String
        let size: String
    }
}

extension MoleParse {
    static func cleanPreview(from lines: [String]) -> CleanPreview {
        var preview = CleanPreview()
        let (preamble, sections) = self.sections(from: lines)
        for line in preamble {
            if line.kind == .sub { preview.whitelist.append(line.text) }
            if line.text.contains("Admin access available") { preview.systemIncluded = true }
            if let range = line.text.range(of: "Free space: ") {
                preview.freeSpace = String(line.text[range.upperBound...])
            }
        }
        preview.categories = sections.map { section in
            CleanCategory(title: section.title, entries: section.entries.compactMap { line in
                // Les chemins listés sous un élément (Homebrew) ne sont pas des éléments.
                guard line.kind != .sub, !line.text.hasPrefix("~"), !line.text.hasPrefix("/") else { return nil }
                // Depuis Mole 1.77, l'aperçu marque d'un « ○ » (et non « → ») ce qui sera nettoyé.
                let kind = line.kind == .plain ? .action : line.kind
                let parts = line.text.components(separatedBy: " · ")
                let label = parts.first ?? line.text
                var detail = parts.dropFirst().joined(separator: " · ")
                if detail.hasSuffix(" dry") { detail = String(detail.dropLast(4)) }
                return CleanEntry(kind: kind, label: label, detail: detail, bytes: bytes(in: detail))
            })
        }
        preview.summary = summary(from: lines)
        if let stats = preview.summary?.details.first(where: { $0.hasPrefix("Potential space:") }) {
            // « Potential space: 1.2GB | Items: 183 » ou, depuis Mole 1.77, « Potential space: 1.2GB · 183 items ».
            let fields = stats.replacingOccurrences(of: " · ", with: " | ").components(separatedBy: " | ")
            preview.potentialText = fields.first?.replacingOccurrences(of: "Potential space: ", with: "")
            if let items = fields.first(where: { $0.hasPrefix("Items: ") }) {
                preview.itemCount = Int(items.dropFirst(7))
            } else if let items = fields.first(where: { $0.hasSuffix(" items") || $0.hasSuffix(" item") }) {
                preview.itemCount = Int(items.prefix(while: \.isNumber))
            }
        }
        return preview
    }

    static func cleanList(from text: String) -> [CleanListGroup] {
        var groups: [CleanListGroup] = []
        var title: String?
        var paths: [CleanListGroup.PathEntry] = []
        func close() {
            if let title, !paths.isEmpty { groups.append(CleanListGroup(title: title, paths: paths)) }
            paths = []
        }
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("==="), trimmed.hasSuffix("===") {
                close()
                title = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "= "))
            } else if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
                let parts = trimmed.components(separatedBy: "  # ")
                paths.append(.init(path: parts[0], size: parts.count > 1 ? parts[1] : ""))
            }
        }
        close()
        return groups
    }
}

// MARK: - Purge

extension MoleParse {
    /// `✓ [DRY RUN] ~/Projets/app/node_modules, 72.4MB`
    static func purgeItems(from lines: [String]) -> [DiskItem] {
        lines.compactMap { raw in
            let line = LogLine(id: 0, raw: raw)
            guard line.kind == .success, line.text.hasPrefix("[DRY RUN] ") else { return nil }
            let body = String(line.text.dropFirst("[DRY RUN] ".count))
            guard let comma = body.range(of: ", ", options: .backwards) else { return nil }
            let path = expandTilde(String(body[..<comma.lowerBound]))
            let size = String(body[comma.upperBound...])
            return DiskItem(path: path, sizeText: size, bytes: bytes(in: size) ?? 0, source: projectName(for: path))
        }
    }

    private static func projectName(for path: String) -> String {
        let parent = (path as NSString).deletingLastPathComponent
        return (parent as NSString).lastPathComponent
    }
}

// MARK: - Plan de désinstallation (`mo uninstall --dry-run`)

/// Catégorie déduite du chemin : Mole ne les étiquette pas, il ne donne que des chemins.
enum PlanCategory: Int, CaseIterable, Hashable {
    case application, appSupport, containers, caches, logs, preferences, httpStorage, savedState, launchAgents, other

    var label: String {
        switch self {
        case .application: "Application"
        case .appSupport: "Données de l'app"
        case .containers: "Conteneurs"
        case .caches: "Caches"
        case .logs: "Journaux"
        case .preferences: "Préférences"
        case .httpStorage: "Stockage web"
        case .savedState: "État enregistré"
        case .launchAgents: "Agents de lancement"
        case .other: "Autres fichiers"
        }
    }

    var symbol: String {
        switch self {
        case .application: "app.badge"
        case .appSupport: "folder"
        case .containers: "shippingbox"
        case .caches: "tray.full"
        case .logs: "doc.text"
        case .preferences: "slider.horizontal.3"
        case .httpStorage: "globe"
        case .savedState: "clock.arrow.circlepath"
        case .launchAgents: "bolt.badge.clock"
        case .other: "doc"
        }
    }

    static func of(_ path: String) -> PlanCategory {
        if path.hasSuffix(".app") { return .application }
        if path.contains("/Application Support/") { return .appSupport }
        if ["/Containers/", "/Group Containers/", "/Application Scripts/"].contains(where: { path.contains($0) }) { return .containers }
        if path.contains("/Caches/") || path.contains("/Caches") { return .caches }
        if path.contains("/Logs/") || path.contains("/Logs") { return .logs }
        if path.contains("/Preferences/") { return .preferences }
        if path.contains("/HTTPStorages/") || path.contains("/WebKit/") { return .httpStorage }
        if path.contains("/Saved Application State/") { return .savedState }
        if path.contains("/LaunchAgents/") || path.contains("/LaunchDaemons/") { return .launchAgents }
        return .other
    }
}

struct RemovalPlan: Hashable {
    struct Entry: Identifiable, Hashable {
        /// `reviewOnly` et `kept` ne sont pas supprimés : Mole les signale seulement.
        enum Kind: Hashable { case remove, system, reviewOnly, kept }
        let id = UUID()
        let path: String
        /// 0 quand Mole n'a pas mesuré l'élément.
        let bytes: Int64
        let kind: Kind
        /// Mole range ce fichier parmi les données personnelles.
        var isPersonal = false
        var category: PlanCategory { PlanCategory.of(path) }
        var isRemoved: Bool { kind == .remove || kind == .system }
    }

    /// Pourquoi Mole se limite au bundle et laisse les fichiers annexes de l'app.
    enum Narrowing: Hashable {
        /// Mole cite le chemin qu'il n'a pas pu lire.
        case unreadable(String)
        /// La recherche s'est arrêtée sans chemin précis : le plus souvent, un disque n'a pas répondu à temps.
        case incompleteScan
        case uncheckedCopies, otherCopy, timedOut

        /// Un accès complet au disque manquant peut expliquer ces causes. Il n'est pas la seule
        /// explication possible : à vérifier avant de le réclamer.
        var mayComeFromDiskAccess: Bool {
            switch self {
            case .unreadable, .incompleteScan, .uncheckedCopies: true
            case .otherCopy, .timedOut: false
            }
        }

        var explanation: String {
            switch self {
            case .unreadable(let path):
                if let volume = Self.volumeName(of: path) {
                    "Mole n'a pas pu lire le disque « \(volume) »."
                } else {
                    "Mole n'a pas pu lire \(path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))."
                }
            case .incompleteScan: "Mole n'a pas pu tout parcourir : un disque n'a sans doute pas répondu à temps. Attends la fin des copies en cours ou éjecte ce disque, puis réanalyse."
            case .uncheckedCopies: "Mole n'a pas pu vérifier s'il existe une autre copie de l'app."
            case .otherCopy: "Une autre copie de l'app s'en sert encore."
            case .timedOut: "La recherche de ses fichiers a pris trop de temps."
            }
        }

        private static func volumeName(of path: String) -> String? {
            let parts = path.split(separator: "/")
            return parts.count == 2 && parts[0] == "Volumes" ? String(parts[1]) : nil
        }
    }

    var entries: [Entry] = []
    var narrowing: Narrowing?
    /// Total annoncé par Mole. Il fait foi : la somme des lignes, déjà arrondies, peut s'en écarter.
    var announcedBytes: Int64?

    var removed: [Entry] { entries.filter(\.isRemoved) }
    var leftInPlace: [Entry] { entries.filter { !$0.isRemoved } }
    var totalBytes: Int64 { announcedBytes ?? removed.map(\.bytes).reduce(0, +) }

    var groups: [(category: PlanCategory, entries: [Entry])] {
        PlanCategory.allCases.compactMap { category in
            let matching = removed.filter { $0.category == category }
            return matching.isEmpty ? nil : (category, matching)
        }
    }
}

extension MoleParse {
    /// Plan de `mo uninstall --dry-run`, tel que l'écrit Mole 1.77 (les formats d'avant restent lus).
    static func removalPlan(from lines: [String]) -> RemovalPlan {
        enum Section { case none, files, personalRemoved, personalKept }
        var plan = RemovalPlan()
        var section = Section.none
        for raw in lines {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            // Dans un terminal, ces titres se terminent par « , press D to choose: ».
            if trimmed.hasPrefix("Files to be removed") { section = .files; continue }
            if trimmed.hasPrefix("Personal data to remove") { section = .personalRemoved; continue }
            if trimmed.hasPrefix("Personal data kept") { section = .personalKept; continue }

            let line = LogLine(id: 0, raw: raw)
            var text = line.text
            if let narrowing = narrowingReason(in: text) { plan.narrowing = narrowing; continue }
            guard section != .none else { continue }

            var kind = section == .personalKept ? RemovalPlan.Entry.Kind.kept : .remove
            for (prefix, value) in [("System:", RemovalPlan.Entry.Kind.system), ("Review only:", .reviewOnly)]
            where text.hasPrefix(prefix) {
                kind = value
                text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            }
            guard text.hasPrefix("/") || text.hasPrefix("~") else {
                // En-tête de l'app : « Nom · 8.6MB », tout compris.
                if section == .files, let mark = text.range(of: " · ", options: .backwards) {
                    plan.announcedBytes = bytes(in: String(text[mark.upperBound...]))
                }
                continue
            }
            var path = text
            var size: Int64 = 0
            // Mole 1.77 sépare la taille par « · », les versions d'avant par une virgule. Elle peut manquer.
            for mark in [" · ", " , "] {
                guard let separator = text.range(of: mark, options: .backwards) else { continue }
                let tail = String(text[separator.upperBound...])
                guard let measured = bytes(in: tail) else { continue }
                path = String(text[..<separator.lowerBound]).trimmingCharacters(in: .whitespaces)
                size = measured
                break
            }
            plan.entries.append(RemovalPlan.Entry(path: expandTilde(path), bytes: size, kind: kind,
                                                  isPersonal: section != .files))
        }
        return plan
    }

    private static func narrowingReason(in text: String) -> RemovalPlan.Narrowing? {
        if text.hasPrefix("Leftovers kept (scan timed out") { return .timedOut }
        if text.hasPrefix("Shared leftovers kept") {
            // Le motif peut citer un chemin : on compare le début du texte, pas son contenu.
            if text.hasPrefix("Shared leftovers kept because another copy") { return .otherCopy }
            if text.hasPrefix("Shared leftovers kept (other copies") { return .uncheckedCopies }
            let citation = "Shared leftovers kept (cannot read "
            if text.hasPrefix(citation), text.hasSuffix(")") {
                return .unreadable(String(text.dropFirst(citation.count).dropLast()))
            }
            return .incompleteScan
        }
        // Formulations antérieures à Mole 1.77.
        if text.contains("left in place") || text.contains("could not be read") { return .uncheckedCopies }
        return nil
    }

    /// Raison pour laquelle Mole refuse de désinstaller une app, ou `nil` s'il ne l'a pas refusée.
    static func uninstallRefusal(from lines: [String]) -> String? {
        for line in lines.map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.contains("cannot be removed safely by Mole") {
                return "Mole ne peut pas désinstaller cette app. Utilise son propre désinstalleur, souvent placé dans le même dossier, ou supprime-la depuis le Finder."
            }
            if let start = line.range(of: " requires the official "), line.hasSuffix(" uninstaller") {
                let vendor = line[start.upperBound...].dropLast(" uninstaller".count)
                return "Cette app se retire avec le désinstalleur officiel de \(vendor), pas avec Mole."
            }
        }
        return nil
    }
}
