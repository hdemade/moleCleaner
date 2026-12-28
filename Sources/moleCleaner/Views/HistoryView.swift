import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model

    private static let parser: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()

    var body: some View {
        let store = model.history
        VStack(alignment: .leading, spacing: 14) {
            PageIntro(text: "Sessions enregistrées par Mole (mo history). Un aperçu ne supprime rien. Les mises à la Corbeille faites depuis Projets, Installeurs et Doublons n'y figurent pas.")
            if let error = store.lastError { ErrorBanner(message: error) }
            if store.sessions.isEmpty && !store.loading {
                ContentUnavailableView("Aucune session", systemImage: "clock", description: Text("Lance un nettoyage ou une optimisation pour remplir l'historique."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(store.sessions) {
                    TableColumn("Action") { session in
                        Label(commandTitle(session.command), systemImage: commandSymbol(session.command))
                            .foregroundStyle(isPreview(session) ? .secondary : .primary)
                    }
                    .width(min: 175, ideal: 185)
                    TableColumn("Date") { session in Text(dateText(session.started_at)) }
                        .width(min: 140, ideal: 145)
                    TableColumn("Espace libéré") { session in
                        Text(isPreview(session) ? "—" : sizeText(session) ?? "—").monospacedDigit()
                    }
                    .width(min: 85, ideal: 90)
                    TableColumn("Détail") { session in
                        // Les échecs, rares, passent en tête plutôt que dans une colonne presque toujours à 0.
                        let failed = failures(session)
                        HStack(spacing: 6) {
                            if failed > 0 {
                                Label(Format.count(failed, "échec", "échecs"), systemImage: "exclamationmark.triangle.fill")
                                    .statusLabel(.orange)
                            }
                            Text(detail(session)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .help(detail(session, withPreviewDuration: true))
                    }
                    .width(min: 130, ideal: 260)
                }
            }
        }
        .padding(20)
        .navigationTitle("Historique")
        .toolbar {
            if store.logs?.operations != nil || store.logs?.deletions != nil {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        if let path = store.logs?.operations {
                            Button("Journal des opérations") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
                        }
                        if let path = store.logs?.deletions {
                            Button("Journal des suppressions") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
                        }
                    } label: {
                        Label("Journaux", systemImage: "doc.text")
                    }
                    .help("Ouvrir les journaux de Mole")
                }
            }
            ToolbarItem(placement: .primaryAction) { RefreshButton() }
        }
        .task { await store.load() }
    }

    /// Mole ajoute ce suffixe aux sessions d'aperçu, qui ne suppriment rien.
    private static let previewSuffix = "-dry-run"

    private static func base(_ command: String) -> String {
        command.hasSuffix(previewSuffix) ? String(command.dropLast(previewSuffix.count)) : command
    }

    private func isPreview(_ session: HistoryResponse.Session) -> Bool {
        session.command.hasSuffix(Self.previewSuffix)
    }

    private func failures(_ session: HistoryResponse.Session) -> Int {
        (session.actions?.failed ?? 0) + (session.failed_tasks ?? 0)
    }

    /// Taille de la session, ou `nil` si elle est nulle ou inconnue.
    private func sizeText(_ session: HistoryResponse.Session) -> String? {
        guard let size = session.size, (MoleParse.bytes(in: size) ?? 0) > 0 else { return nil }
        return MoleText.units(size)
    }

    /// « 12 supprimés, 3 ignorés · 42 s », ou pour un aperçu « 1,32 Go à libérer ». La durée d'un aperçu
    /// n'apparaît que dans l'infobulle.
    private func detail(_ session: HistoryResponse.Session, withPreviewDuration: Bool = false) -> String {
        var parts: [String] = []
        if isPreview(session) {
            if let size = sizeText(session) { parts.append("\(size) à libérer") }
        } else if let actions = session.actions {
            let counts = [
                (actions.removed ?? 0, "supprimé", "supprimés"),
                (actions.trashed ?? 0, "mis à la Corbeille", "mis à la Corbeille"),
                (actions.skipped ?? 0, "ignoré", "ignorés"),
            ]
            let shown = counts.filter { $0.0 > 0 }.map { Format.count($0.0, $0.1, $0.2) }
            if !shown.isEmpty { parts.append(shown.joined(separator: ", ")) }
        }
        if parts.isEmpty, let items = session.items, items > 0 {
            parts.append(Format.count(items, "élément", "éléments"))
        }
        let time = duration(session)
        if time != "—", !isPreview(session) || withPreviewDuration { parts.append(time) }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    private func commandTitle(_ command: String) -> String {
        let title = baseTitle(Self.base(command))
        return command.hasSuffix(Self.previewSuffix) ? "\(title) (aperçu)" : title
    }

    private func baseTitle(_ command: String) -> String {
        switch command {
        case "clean": "Nettoyage"
        case "optimize": "Optimisation"
        case "uninstall": "Désinstallation"
        case "purge": "Projets"
        case "installer": "Installeurs"
        case "update": "Mise à jour de Mole"
        default: command
        }
    }

    private func commandSymbol(_ command: String) -> String {
        switch Self.base(command) {
        case "clean": Page.clean.symbol
        case "optimize": Page.optimize.symbol
        case "uninstall": Page.uninstall.symbol
        case "purge": Page.purge.symbol
        case "installer": Page.installers.symbol
        case "update": "arrow.down.circle"
        default: "terminal"
        }
    }

    private func dateText(_ raw: String?) -> String {
        guard let raw, let date = Self.parser.date(from: raw) else { return raw ?? "—" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private func duration(_ session: HistoryResponse.Session) -> String {
        guard let start = session.started_at.flatMap(Self.parser.date(from:)),
              let end = session.ended_at.flatMap(Self.parser.date(from:)) else { return "—" }
        let seconds = Int(end.timeIntervalSince(start))
        return seconds >= 60 ? "\(seconds / 60)\u{00A0}min \(seconds % 60)\u{00A0}s" : "\(seconds)\u{00A0}s"
    }
}
