import SwiftUI

struct CleanView: View {
    @Environment(AppModel.self) private var model
    @LocalState private var confirming = false
    @LocalState private var includeSystem = false

    var body: some View {
        let store = model.clean
        VStack(alignment: .leading, spacing: 16) {
            if store.phase != .running {
                PageIntro(text: "Caches, journaux, fichiers temporaires et restes d'applications détectés par mo clean. Les éléments protégés par ta liste de protection sont ignorés.")
            }
            if let error = store.lastError { ErrorBanner(message: error) }

            switch store.phase {
            case .idle, .scanning:
                // Une seule branche pour les deux états : le bouton se transforme en anneau de progression.
                ScanHero(scanning: store.phase == .scanning,
                         section: store.currentSection,
                         freeSpace: freeSpace,
                         onScan: store.scan,
                         onCancel: store.cancelScan)
            case .preview:
                if let preview = store.preview { PreviewList(preview: preview, groups: store.fileGroups) }
            case .running:
                if let session = store.session {
                    RunHero(session: session,
                            symbol: "sparkles",
                            runningTitle: "Nettoyage en cours…",
                            doneTitle: "Nettoyage terminé",
                            interruptedTitle: "Nettoyage interrompu",
                            hint: "Mole supprime les caches, journaux et fichiers temporaires de l'aperçu.",
                            interruptedHint: "Ce qui était déjà supprimé ne peut pas être récupéré : le journal en garde la liste. Le reste n'a pas été touché.") { store.reset() }
                }
            }
        }
        .padding(20)
        .navigationTitle("Nettoyage")
        .toolbar {
            if store.phase == .preview, store.preview != nil {
                ToolbarItem(placement: .primaryAction) { RefreshButton(title: "Relancer l'analyse") }
                ToolbarItem(placement: .primaryAction) {
                    MainActionButton(title: "Nettoyer…", symbol: "sparkles") { confirming = true }
                        .disabled(model.lock.active != nil)
                }
            }
        }
        .sheet(isPresented: $confirming) {
            ConfirmCleanSheet(preview: store.preview, includeSystem: $includeSystem) {
                confirming = false
                store.run(includeSystem: includeSystem)
            } onCancel: {
                confirming = false
            }
        }
    }

    private var freeSpace: String? {
        guard let disk = model.status.snapshot?.rootDisk, let total = disk.total, let used = disk.used else { return nil }
        return Format.bytes(total - used)
    }
}

/// Grand bouton rond « Analyser » ; pendant l'analyse, il devient un anneau de progression.
private struct ScanHero: View {
    let scanning: Bool
    let section: String?
    let freeSpace: String?
    let onScan: () -> Void
    let onCancel: () -> Void
    @LocalState private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let diameter: CGFloat = 176

    var body: some View {
        VStack(spacing: 26) {
            Spacer(minLength: 0)
            ZStack {
                if scanning {
                    HeroRing(diameter: diameter + 34)
                } else {
                    // Halo fixe : rien ne bouge tant qu'aucune analyse n'est lancée.
                    Circle()
                        .fill(Brand.gradient)
                        .opacity(0.14)
                        .frame(width: diameter + 34, height: diameter + 34)
                }

                Button(action: onScan) {
                    ZStack {
                        Circle()
                            .fill(Brand.gradient)
                            .shadow(color: Brand.teal.opacity(hovering ? 0.55 : 0.35), radius: hovering ? 26 : 16, y: 8)
                        Circle()
                            .strokeBorder(.white.opacity(0.3), lineWidth: 1)
                        VStack(spacing: 8) {
                            Image(systemName: scanning ? "sparkle.magnifyingglass" : "sparkles")
                                .font(.system(size: 46, weight: .semibold))
                                .symbolEffect(.pulse, isActive: scanning && !reduceMotion)
                            Text(scanning ? "Analyse…" : "Analyser")
                                .font(.title3.weight(.semibold))
                        }
                        .foregroundStyle(.white)
                    }
                    .frame(width: diameter, height: diameter)
                    .contentShape(Circle())
                }
                .buttonStyle(HeroButtonStyle())
                .disabled(scanning)
                .scaleEffect(hovering && !scanning && !reduceMotion ? 1.04 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.65), value: hovering)
                .onHover { hovering = $0 }
                .keyboardShortcut(.defaultAction)
            }
            .frame(width: diameter + 80, height: diameter + 80)

            VStack(spacing: 6) {
                Text(scanning ? (section.map { "Analyse : \(MoleText.localize($0))" } ?? "Démarrage de l'analyse…") : "Prêt à analyser ton Mac")
                    .font(.title3.weight(.semibold))
                    .contentTransition(.opacity)
                    .animation(.easeInOut, value: section)
                Text(scanning ? "Environ 30 à 60 secondes" : "Aperçu sans risque : rien n'est supprimé avant ta confirmation.")
                    .foregroundStyle(.secondary)
                if !scanning, let freeSpace {
                    Label("\(freeSpace) libres actuellement", systemImage: "internaldrive")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                }
            }
            .multilineTextAlignment(.center)

            if scanning {
                Button("Annuler", action: onCancel)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct HeroButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

private struct PreviewList: View {
    @Environment(AppModel.self) private var model
    let preview: CleanPreview
    let groups: [CleanListGroup]

    /// Une catégorie de l'aperçu et les chemins que Mole lui associe.
    private struct Block: Identifiable {
        let id: UUID
        let title: String
        let entries: [CleanEntry]
        let bytes: Int64
        let paths: [CleanListGroup.PathEntry]
    }

    /// Mole donne les catégories et leurs chemins dans deux listes séparées, réunies ici par titre.
    /// Les plus grosses viennent en premier.
    private var blocks: [Block] {
        var remaining = groups
        var blocks = preview.categories.filter { !$0.isEmpty }.map { category -> Block in
            let index = remaining.firstIndex { $0.title.caseInsensitiveCompare(category.title) == .orderedSame }
            let paths = index.map { remaining.remove(at: $0).paths } ?? []
            return Block(id: category.id, title: category.title, entries: category.entries,
                         bytes: category.totalBytes, paths: paths)
        }
        // Chemins sans catégorie correspondante : montrés quand même, puisqu'ils seront supprimés.
        blocks += remaining.map { group in
            Block(id: group.id, title: group.title, entries: [],
                  bytes: group.paths.compactMap { MoleParse.bytes(in: $0.size) }.reduce(0, +), paths: group.paths)
        }
        return blocks.sorted { $0.bytes > $1.bytes }
    }

    var body: some View {
        let empty = preview.categories.filter(\.isEmpty)
        let protectedCount = model.clean.protectedPaths.count
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 24) {
                    metric("Espace récupérable", preview.potentialText.map(MoleText.units) ?? "—", big: true)
                    if let count = preview.itemCount { metric("Éléments", "\(count)") }
                    if let free = preview.freeSpace { metric("Espace libre actuel", MoleText.units(free)) }
                    Spacer()
                }
                if protectedCount > 0 {
                    Label("\(Format.count(protectedCount, "chemin protégé", "chemins protégés")) depuis cet aperçu : Mole n'y touchera pas. Relance l'analyse pour mettre le total à jour.",
                          systemImage: "checkmark.shield.fill")
                        .font(.callout)
                        .statusLabel(.green)
                }
                if !preview.systemIncluded {
                    Label("Aperçu limité à ton compte : les caches système nécessitent les droits administrateur (option proposée au moment du nettoyage).",
                          systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if model.diskAccess.shouldRemind { diskAccessNotice }

                ForEach(blocks) { block in
                    Card(title: MoleText.localize(block.title), symbol: "folder",
                         trailing: block.bytes > 0 ? Format.bytes(block.bytes) : nil) {
                        ForEach(block.entries) { entry in entryRow(entry) }
                        if !block.paths.isEmpty {
                            DisclosureGroup("Voir et protéger les chemins (\(block.paths.count))") {
                                ForEach(block.paths) { entry in pathRow(entry) }
                            }
                            .font(.callout)
                        }
                    }
                }

                if !empty.isEmpty {
                    Label("Rien à nettoyer : " + empty.map { MoleText.localize($0.title) }.joined(separator: ", "), systemImage: "checkmark.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var diskAccessNotice: some View {
        HStack(spacing: 8) {
            Label("Sans accès complet au disque, Mole ignore les caches des dossiers protégés par macOS.",
                  systemImage: "lock.shield")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button("En savoir plus…") { model.diskAccess.showSheet = true }
                .controlSize(.small)
        }
    }

    private func entryRow(_ entry: CleanEntry) -> some View {
        HStack(alignment: .firstTextBaseline) {
            if let symbol = entry.kind.symbol {
                Image(systemName: symbol).foregroundStyle(entry.kind.tint).font(.caption)
            }
            Text(MoleText.localizeLabel(entry.label))
            Spacer()
            Text(detail(entry)).foregroundStyle(.secondary).monospacedDigit()
        }
        .font(.callout)
    }

    private func pathRow(_ entry: CleanListGroup.PathEntry) -> some View {
        let isProtected = model.clean.protectedPaths.contains(entry.path)
        return HStack(spacing: 8) {
            Text(entry.path)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(isProtected ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(entry.path)
            Spacer(minLength: 8)
            if isProtected {
                Label("Protégé", systemImage: "checkmark.shield.fill").font(.caption).statusLabel(.green)
                Button("Annuler") { model.clean.unprotect(entry.path) }
                    .accessibilityLabel("Ne plus protéger \(entry.path)")
            } else {
                Text(MoleText.localize(entry.size)).font(.caption).foregroundStyle(.secondary)
                Button("Protéger") { model.clean.protect(entry.path) }
                    .help("Ne plus jamais nettoyer ce chemin")
                    .accessibilityLabel("Protéger \(entry.path)")
            }
        }
        .controlSize(.small)
        .contextMenu {
            Button("Afficher dans le Finder") { revealInFinder(MoleParse.expandTilde(entry.path)) }
            if isProtected {
                Button("Ne plus protéger") { model.clean.unprotect(entry.path) }
            } else {
                Button("Protéger (ne plus nettoyer)") { model.clean.protect(entry.path) }
            }
        }
    }

    /// « 4 dirs, 84.6MB+ · mo purge » : chaque partie est traduite séparément.
    private func detail(_ entry: CleanEntry) -> String {
        entry.detail.components(separatedBy: " · ").map { MoleText.localize($0) }.joined(separator: " · ")
    }

    private func metric(_ label: String, _ value: String, big: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(big ? .system(size: 28, weight: .semibold, design: .rounded) : .title3).monospacedDigit()
        }
    }
}

private struct ConfirmCleanSheet: View {
    let preview: CleanPreview?
    @Binding var includeSystem: Bool
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Lancer le nettoyage ?", systemImage: "sparkles").font(.headline)
            Text("Mole va supprimer les éléments de l'aperçu\(preview?.potentialText.map { " (environ \(MoleText.units($0)))" } ?? ""). Ce sont des caches et journaux régénérables, mais la suppression est définitive : ils ne passent pas par la Corbeille.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Toggle(isOn: $includeSystem) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Inclure les caches système")
                    Text("Demande ton mot de passe administrateur, transmis à sudo et jamais enregistré.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                Spacer()
                // Suppression définitive : Entrée annule, il faut cliquer sur « Nettoyer ».
                Button("Annuler", role: .cancel, action: onCancel)
                    .keyboardShortcut(.defaultAction)
                Button("Nettoyer", role: .destructive, action: onConfirm)
            }
        }
        .padding(20)
        .frame(width: 440)
        // Un bouton ne porte qu'un raccourci : Échap passe par un bouton invisible.
        .background {
            Button("Annuler", action: onCancel)
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }
}
