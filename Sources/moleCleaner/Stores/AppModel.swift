import Foundation
import Observation

/// Empêche de lancer deux opérations destructives Mole en même temps.
@Observable
@MainActor
final class TaskLock {
    private(set) var active: String?

    func acquire(_ name: String) -> Bool {
        guard active == nil else { return false }
        active = name
        return true
    }

    func release() { active = nil }
}

enum Page: String, CaseIterable, Identifiable, Hashable {
    case status, analyze, duplicates, clean, purge, installers, uninstall, optimize, history

    var id: String { rawValue }

    /// Groupes de la barre latérale. Le menu Aller suit le même ordre, de ⌘1 à ⌘9.
    static let groups: [(title: String, pages: [Page])] = [
        ("Vue d'ensemble", [.status, .analyze]),
        ("Libérer de l'espace", [.clean, .purge, .installers, .duplicates, .uninstall]),
        ("Entretien", [.optimize, .history]),
    ]

    var title: String {
        switch self {
        case .status: "État du système"
        case .analyze: "Analyse"
        case .duplicates: "Doublons"
        case .clean: "Nettoyage"
        case .purge: "Projets"
        case .installers: "Installeurs"
        case .uninstall: "Désinstallation"
        case .optimize: "Optimisation"
        case .history: "Historique"
        }
    }

    var symbol: String {
        switch self {
        case .status: "gauge.with.dots.needle.50percent"
        case .analyze: "chart.pie"
        case .duplicates: "doc.on.doc"
        case .clean: "sparkles"
        case .purge: "shippingbox"
        case .installers: "arrow.down.app"
        case .uninstall: "xmark.app"
        case .optimize: "wrench.and.screwdriver"
        case .history: "clock.arrow.circlepath"
        }
    }
}

@Observable
@MainActor
final class AppModel {
    var page: Page? = .status
    let moPath: String?
    let libexec: String?
    var version: String?

    let lock = TaskLock()
    let status: StatusStore
    let analyze: AnalyzeStore
    let duplicates: DuplicatesStore
    let clean: CleanStore
    let purge: DiskItemStore
    let installers: DiskItemStore
    let uninstall: UninstallStore
    let optimize: OptimizeStore
    let history: HistoryStore
    let update: UpdateStore
    let appUpdate = AppUpdateStore()
    let diskAccess = DiskAccessStore()
    let setup = SetupStore()

    /// Popups du lancement. Elles partagent la fenêtre principale : une seule à la fois, les
    /// suivantes attendent que la précédente soit fermée.
    enum LaunchPrompt {
        case appUpdate, moleUpdate
    }

    private var pendingPrompts: [LaunchPrompt] = []

    init() {
        let mo = MoleCLI.locate()
        moPath = mo
        libexec = mo.flatMap(MoleCLI.libexecDirectory(for:))
        let path = mo ?? "/opt/homebrew/bin/mo"
        status = StatusStore(moPath: path)
        analyze = AnalyzeStore(moPath: path)
        duplicates = DuplicatesStore(lock: lock)
        clean = CleanStore(moPath: path, lock: lock)
        purge = DiskItemStore(kind: .purge, moPath: path, libexec: libexec, lock: lock)
        installers = DiskItemStore(kind: .installers, moPath: path, libexec: libexec, lock: lock)
        uninstall = UninstallStore(moPath: path, lock: lock)
        optimize = OptimizeStore(moPath: path, lock: lock)
        history = HistoryStore(moPath: path)
        update = UpdateStore(moPath: path, lock: lock)
    }

    var isMoleInstalled: Bool { moPath != nil }
    private var bootstrapped = false

    func bootstrap() async {
        if !launchPromptsStarted {
            launchPromptsStarted = true
            if appUpdate.autoCheck {
                Task { if await appUpdate.checkAtLaunch() { enqueue(.appUpdate) } }
            }
        }
        guard !bootstrapped, moPath != nil else { return }
        bootstrapped = true
        status.start()
        update.onRefresh = { [weak self] in await self?.refreshAfterUpdate() }
        await loadVersion()
        if update.autoCheck {
            Task { if await update.checkAtLaunch() { enqueue(.moleUpdate) } }
        }
    }

    private var launchPromptsStarted = false

    private var isShowingSheet: Bool {
        diskAccess.showSheet || appUpdate.showSheet || update.showSheet
    }

    private func enqueue(_ prompt: LaunchPrompt) {
        if isShowingSheet || !pendingPrompts.isEmpty {
            pendingPrompts.append(prompt)
        } else {
            present(prompt)
        }
    }

    private func present(_ prompt: LaunchPrompt) {
        switch prompt {
        case .appUpdate: appUpdate.showSheet = true
        case .moleUpdate: update.showSheet = true
        }
    }

    /// Appelé à la fermeture de chaque feuille : affiche la popup suivante, après un court délai
    /// pour laisser l'animation de fermeture se terminer.
    func launchSheetDismissed() {
        guard !pendingPrompts.isEmpty else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !isShowingSheet, !pendingPrompts.isEmpty else { return }
            present(pendingPrompts.removeFirst())
        }
    }

    // MARK: - Actualisation de la page affichée (barre d'outils et ⌘R)

    var canRefreshPage: Bool {
        guard isMoleInstalled else { return false }
        switch page ?? .status {
        case .status: return false // mise à jour en continu
        case .analyze: return !analyze.isLoading
        case .duplicates: return duplicates.canStart && duplicates.phase != .scanning && duplicates.phase != .trashing
        case .clean: return clean.phase == .idle || clean.phase == .preview
        case .purge: return purge.phase != .scanning && purge.phase != .trashing
        case .installers: return installers.phase != .scanning && installers.phase != .trashing
        case .uninstall: return !uninstall.loading && uninstall.session == nil
        case .optimize: return !optimize.loadingPreview && optimize.session == nil
        case .history: return !history.loading
        }
    }

    func refreshPage() {
        guard canRefreshPage else { return }
        switch page ?? .status {
        case .status: break
        case .analyze: analyze.refresh()
        case .duplicates: duplicates.start()
        case .clean: clean.scan()
        case .purge: Task { await purge.scan() }
        case .installers: Task { await installers.scan() }
        case .uninstall: Task { await uninstall.load() }
        case .optimize: Task { await optimize.loadPreview() }
        case .history: Task { await history.load() }
        }
    }

    /// Demande l'arrêt de la tâche Mole en cours, comme le bouton « Interrompre ».
    func interruptRunningTask() {
        for session in [clean.session, optimize.session, uninstall.session, update.session] { session?.cancel() }
    }

    /// macOS ferme les feuilles ouvertes dès qu'on demande à quitter. Si la tâche continue finalement,
    /// on rouvre celles dont elle a besoin : le suivi de la mise à jour de Mole et le mot de passe.
    func restoreTaskSheets() {
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            if update.isUpdating, !update.showSheet {
                update.showSheet = true
                try? await Task.sleep(for: .milliseconds(500))
            }
            for session in [clean.session, optimize.session, uninstall.session, update.session] {
                session?.restorePasswordRequest()
            }
        }
    }

    private func loadVersion() async {
        guard let moPath else { return }
        let result = await ProcessRunner.run(moPath, ["--version"])
        version = UpdateStore.parseVersion(from: result.output)
        update.currentVersion = version
    }

    /// Après une mise à jour : le binaire a été remplacé, donc on relit la version
    /// et on relance le collecteur qui tournait depuis l'ancienne installation.
    private func refreshAfterUpdate() async {
        await loadVersion()
        status.restart()
    }
}
