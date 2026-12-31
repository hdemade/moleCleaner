import SwiftUI

struct UninstallView: View {
    @Environment(AppModel.self) private var model
    @LocalState private var confirming = false

    var body: some View {
        @Bindable var store = model.uninstall
        VStack(alignment: .leading, spacing: 14) {
            if let session = store.session {
                RunHero(session: session,
                        symbol: "trash",
                        runningTitle: "Désinstallation en cours…",
                        doneTitle: "Désinstallation terminée",
                        interruptedTitle: "Désinstallation interrompue",
                        hint: "Les apps et leurs fichiers associés partent à la Corbeille.",
                        interruptedHint: "Ce qui était déjà déplacé se trouve dans la Corbeille. Le reste n'a pas été touché.") { store.dismissSession() }
            } else {
                PageIntro(text: "Désinstalle des apps avec leurs préférences, caches, agents de lancement et fichiers cachés. Cocher une app affiche exactement ce que Mole supprimerait. Tout part à la Corbeille.")
                if let error = store.lastError { ErrorBanner(message: error) }
                // Un disque qui ne répond pas donne le même résultat : on ne réclame l'accès que s'il manque.
                if store.mayNeedDiskAccess && model.diskAccess.hasFullAccess == false { accessNotice }
                if store.loading {
                    ProgressView("Inventaire des applications…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(store.filteredApps) { app in
                        AppRow(app: app,
                               size: store.sizes[app.path],
                               planState: store.plans[app.path],
                               isExpanded: store.expanded.contains(app.path),
                               isSelected: Binding(
                                   get: { store.selection.contains(app.path) },
                                   set: { on in store.setSelected(app, on) }
                               ),
                               onToggleDetail: { store.toggleDetail(app) },
                               onReloadPlan: { store.reloadPlan(app) })
                    }
                    .listStyle(.inset(alternatesRowBackgrounds: true))
                    .searchable(text: $store.search, placement: .toolbar, prompt: "Rechercher une application")
                    footer(store)
                }
            }
        }
        .padding(20)
        .navigationTitle("Désinstallation")
        .toolbar {
            if store.session == nil {
                ToolbarItem(placement: .primaryAction) { RefreshButton() }
                ToolbarItem(placement: .primaryAction) {
                    MainActionButton(title: "Désinstaller…", symbol: "trash") { confirming = true }
                        .disabled(!store.isSelectionReady || model.lock.active != nil)
                }
            }
        }
        .task {
            if store.apps.isEmpty { await store.load() }
        }
        .confirmationDialog("Désinstaller \(Format.count(store.selectedApps.count, "application", "applications")) ?", isPresented: $confirming) {
            Button("Désinstaller", role: .destructive) { store.uninstallSelected() }
        } message: {
            Text(store.selectedApps.map(\.name).joined(separator: ", ")
                 + "\n\nLes apps et leurs fichiers associés iront à la Corbeille. Si des fichiers système sont concernés, ton mot de passe administrateur te sera demandé.")
        }
    }

    /// Sans accès complet au disque, Mole ne peut pas écarter l'existence d'un autre exemplaire
    /// d'une app et se limite alors à son bundle. Le détail de l'app dit ce qui reste ; ici, le remède.
    private var accessNotice: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Donne l'accès complet au disque pour supprimer aussi les réglages et les caches", systemImage: "lock.shield")
                .font(.callout.weight(.medium))
            Text("Sans cet accès, Mole ne peut pas vérifier qu'il n'existe pas une autre copie de l'app. Par prudence, il laisse alors ses fichiers en place.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Ouvrir les réglages de confidentialité") {
                    NSWorkspace.shared.open(VolumeAccess.privacySettingsURL)
                }
                Text("Ajoute moleCleaner à « Accès complet au disque », puis relance l'app.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }

    private func footer(_ store: UninstallStore) -> some View {
        let selectedBytes = store.selectedApps.compactMap { store.sizes[$0.path] }.reduce(0, +)
        return HStack {
            Button("Tout décocher") { store.clearSelection() }
                .disabled(store.selection.isEmpty)
            Spacer()
            Text(store.selection.isEmpty
                 ? Format.count(store.apps.count, "application", "applications")
                 : "\(Format.count(store.selection.count, "sélectionnée", "sélectionnées")) · \(Format.bytes(selectedBytes))")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .font(.callout)
    }
}

private struct AppRow: View {
    let app: InstalledApp
    let size: Int64?
    let planState: UninstallStore.PlanState?
    let isExpanded: Bool
    @Binding var isSelected: Bool
    let onToggleDetail: () -> Void
    let onReloadPlan: () -> Void

    private var isRefused: Bool {
        if case .refused = planState { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Toggle("Sélectionner \(app.name)", isOn: $isSelected).labelsHidden()
                    .disabled(isRefused)
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                    .resizable()
                    .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name)
                    Text(app.bundle_id == "unknown" ? "Identifiant inconnu" : app.bundle_id).font(.caption).foregroundStyle(.secondary)
                }
                if app.isHomebrew {
                    Text("Homebrew")
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.orange.opacity(0.2), in: Capsule())
                }
                Spacer()
                if case .ready(let plan) = planState {
                    Text(Format.count(plan.removed.count, "élément", "éléments"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Text(size.map(Format.bytes) ?? "…").monospacedDigit().foregroundStyle(.secondary)
                Button(action: onToggleDetail) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Voir ce qui sera supprimé")
                .accessibilityLabel(isExpanded ? "Masquer le détail de \(app.name)" : "Voir ce qui sera supprimé avec \(app.name)")
            }
            .contentShape(Rectangle())
            .onTapGesture { if isRefused { onToggleDetail() } else { isSelected.toggle() } }

            if isExpanded { detail.padding(.leading, 42) }
        }
        .padding(.vertical, 3)
        .contextMenu {
            Button("Afficher dans le Finder") { revealInFinder(app.path) }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch planState {
        case .none, .some(.loading):
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Analyse du plan de suppression…").font(.callout).foregroundStyle(.secondary)
            }
            .padding(.bottom, 4)
        case .some(.refused(let reason)):
            problem(reason) { Button("Afficher dans le Finder") { revealInFinder(app.path) } }
        case .some(.failed(let message)):
            problem(message) { Button("Réessayer", action: onReloadPlan) }
        case .some(.ready(let plan)):
            VStack(alignment: .leading, spacing: 7) {
                if let narrowing = plan.narrowing {
                    Label("Seule l'app sera supprimée, pas ses réglages ni ses caches. \(narrowing.explanation)",
                          systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .statusLabel(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(plan.groups, id: \.category) { group in
                    HStack {
                        Label(group.category.label, systemImage: group.category.symbol)
                            .font(.callout.weight(.medium))
                        Text("\(group.entries.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Spacer()
                        Text(sizeLabel(group.entries.map(\.bytes).reduce(0, +)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    ForEach(group.entries) { entryRow($0) }
                }
                if !plan.leftInPlace.isEmpty {
                    HStack {
                        Label("Laissé en place", systemImage: "hand.raised")
                            .font(.callout.weight(.medium))
                        Text("\(plan.leftInPlace.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .help("Mole signale ces fichiers mais ne les supprime pas.")
                    ForEach(plan.leftInPlace) { entryRow($0) }
                }
                HStack {
                    Text("Total à supprimer : \(Format.bytes(plan.totalBytes))").font(.caption).monospacedDigit()
                    Spacer()
                    Button("Réanalyser", action: onReloadPlan).font(.caption).buttonStyle(.link)
                }
                Text("Mole décide seul de la liste : elle n'est donc pas modifiable ici.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 6)
        }
    }

    private func entryRow(_ entry: RemovalPlan.Entry) -> some View {
        HStack(spacing: 6) {
            Text(shorten(entry.path))
                .font(.system(.caption, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
            if entry.kind == .system { tag("admin", .orange) }
            if entry.kind == .reviewOnly { tag("à vérifier", .secondary) }
            if entry.isPersonal { tag("données personnelles", .secondary) }
            Spacer()
            Text(sizeLabel(entry.bytes))
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.leading, 20)
        .help(entry.path)
        .contextMenu {
            Button("Afficher dans le Finder") { revealInFinder(entry.path) }
        }
    }

    /// Mole ne mesure pas tout : un tiret vaut mieux que « 0 octet », qui se lit comme un dossier vide.
    private func sizeLabel(_ bytes: Int64) -> String { bytes > 0 ? Format.bytes(bytes) : "–" }

    private func problem(_ message: String, @ViewBuilder action: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .statusLabel(.orange)
                .fixedSize(horizontal: false, vertical: true)
            action().controlSize(.small)
        }
        .padding(.bottom, 4)
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption2)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(color.opacity(0.2), in: Capsule())
    }

    private func shorten(_ path: String) -> String {
        path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }
}
