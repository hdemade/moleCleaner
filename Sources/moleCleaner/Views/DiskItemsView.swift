import SwiftUI

/// Page commune à « Projets » (mo purge) et « Installeurs » (mo installer).
struct DiskItemsView: View {
    @Bindable var store: DiskItemStore
    @Environment(AppModel.self) private var model
    @LocalState private var confirming = false
    /// Lignes en surbrillance, déplacées avec les flèches. Espace les coche ou les décoche.
    @LocalState private var highlighted: Set<DiskItem.ID> = []
    @LocalState private var sortOrder = [KeyPathComparator(\DiskItem.bytes, order: .reverse)]

    private var title: String { store.kind == .purge ? "Projets" : "Installeurs" }
    private var subtitle: String {
        store.kind == .purge
            ? "Artefacts de build régénérables (node_modules, target, .build, dist…) détectés par mo purge. Les projets modifiés récemment sont exclus par Mole."
            : "Fichiers d'installation (.dmg, .pkg, .iso, .xip, .zip) trouvés par Mole dans Téléchargements, Bureau, caches Homebrew et messageries."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageIntro(text: subtitle)
            if let error = store.lastError, !store.scanFailed { ErrorBanner(message: error) }
            if let report = store.report {
                TrashReportView(count: report.count, singular: "élément mis", plural: "éléments mis",
                                bytes: report.bytes, failures: report.failures)
            }

            switch store.phase {
            case .idle:
                ProgressView("Analyse par Mole…").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .scanning where store.items.isEmpty:
                ProgressView("Analyse par Mole…").frame(maxWidth: .infinity, maxHeight: .infinity)
            default:
                if store.items.isEmpty && store.scanFailed {
                    ContentUnavailableView {
                        Label("L'analyse n'a pas abouti", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(store.lastError ?? "")
                    } actions: {
                        Button("Réessayer") { Task { await store.scan() } }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if store.items.isEmpty {
                    ContentUnavailableView("Rien à supprimer", systemImage: "checkmark.circle",
                                           description: Text(store.kind == .purge ? "Aucun artefact de projet ancien trouvé." : "Aucun fichier d'installation trouvé."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    table
                    footer
                }
            }
        }
        .padding(20)
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { RefreshButton() }
            ToolbarItem(placement: .primaryAction) {
                MainActionButton(title: "Mettre à la Corbeille…", symbol: "trash") { confirming = true }
                    .disabled(store.selection.isEmpty || store.phase != .ready || model.lock.active != nil)
            }
        }
        .task { if store.phase == .idle { await store.scan() } }
        .confirmationDialog("Mettre \(Format.count(store.selection.count, "élément", "éléments")) à la Corbeille ?", isPresented: $confirming) {
            Button("Mettre à la Corbeille (\(Format.bytes(store.selectedBytes)))", role: .destructive) {
                Task { await store.trashSelected() }
            }
        } message: {
            Text("Les éléments restent récupérables depuis la Corbeille tant que tu ne la vides pas.")
        }
    }

    private var table: some View {
        Table(of: DiskItem.self, selection: $highlighted, sortOrder: $sortOrder) {
            TableColumn("") { item in
                Toggle(item.name, isOn: Binding(
                    get: { store.selection.contains(item.path) },
                    set: { _ in toggle(item) }
                ))
                .labelsHidden()
            }
            .width(24)
            TableColumn("Nom", value: \.name) { item in
                cell(item) {
                    HStack(spacing: 6) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: item.path)).resizable().frame(width: 18, height: 18)
                        Text(item.name).lineLimit(1).truncationMode(.middle).help(item.name)
                    }
                }
            }
            .width(min: 150, ideal: 230)
            TableColumn(store.kind == .purge ? "Projet" : "Source", value: \.source) { item in
                cell(item) { Text(store.kind == .purge ? item.source : MoleText.localize(item.source)) }
            }
            .width(min: 90, ideal: 120, max: 180)
            TableColumn("Emplacement", value: \.path) { item in
                cell(item) {
                    Text((item.path as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(item.path)
                }
            }
            .width(min: 120, ideal: 210)
            TableColumn("Taille", value: \.bytes) { item in
                cell(item) { Text(MoleText.units(item.sizeText)).monospacedDigit() }
            }
            .width(min: 70, ideal: 80, max: 110)
            TableColumn("") { item in
                Button { revealInFinder(item.path) } label: { Image(systemName: "folder") }
                    .buttonStyle(.borderless)
                    .help("Afficher dans le Finder")
                    .accessibilityLabel("Afficher \(item.name) dans le Finder")
            }
            .width(28)
        } rows: {
            ForEach(store.items.sorted(using: sortOrder)) { item in
                TableRow(item).contextMenu {
                    Button("Afficher dans le Finder") { revealInFinder(item.path) }
                    Button(store.selection.contains(item.path) ? "Décocher" : "Cocher") { toggle(item) }
                }
            }
        }
        .onKeyPress(.space) {
            guard !highlighted.isEmpty else { return .ignored }
            toggleHighlighted()
            return .handled
        }
    }

    /// Coche toutes les lignes en surbrillance, ou les décoche si elles le sont déjà toutes.
    private func toggleHighlighted() {
        guard store.phase == .ready else { return }
        let paths = highlighted.intersection(store.items.map(\.path))
        if paths.isSubset(of: store.selection) {
            store.selection.subtract(paths)
        } else {
            store.selection.formUnion(paths)
        }
    }

    /// Cliquer n'importe où sur une ligne la coche, comme dans Doublons et Désinstallation.
    private func cell<Content: View>(_ item: DiskItem, @ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                highlighted = [item.id]
                toggle(item)
            }
    }

    private func toggle(_ item: DiskItem) {
        guard store.phase == .ready else { return }
        if store.selection.contains(item.path) {
            store.selection.remove(item.path)
        } else {
            store.selection.insert(item.path)
        }
    }

    private var footer: some View {
        HStack {
            Button("Tout cocher") { store.selection = Set(store.items.map(\.path)) }
            Button("Tout décocher") { store.selection = [] }
                .disabled(store.selection.isEmpty)
            Spacer()
            if store.phase == .trashing { ProgressView().controlSize(.small) }
            Text("\(Format.count(store.selection.count, "sélectionné", "sélectionnés")) · \(Format.bytes(store.selectedBytes)) sur \(Format.bytes(store.totalBytes))")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .font(.callout)
    }
}
