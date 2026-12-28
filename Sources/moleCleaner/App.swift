import SwiftUI

@main
struct MoleCleanerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let model = AppModel.shared

    var body: some Scene {
        Window("moleCleaner", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 860, minHeight: 560)
        }
        .defaultSize(width: 1120, height: 740)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Rechercher les mises à jour de moleCleaner…") {
                    model.appUpdate.showSheet = true
                    Task { await model.appUpdate.check() }
                }
                Button("Rechercher les mises à jour de Mole…") {
                    model.update.showSheet = true
                    Task { await model.update.check() }
                }
            }
            PageCommands(model: model)
        }

        MenuBarExtra {
            MenuBarView().environment(model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView().environment(model)
        }
    }
}

/// Menu « Aller » : chaque page de ⌘1 à ⌘9, et ⌘R pour relancer l'analyse de la page affichée.
struct PageCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandMenu("Aller") {
            ForEach(Array(Page.groups.flatMap(\.pages).enumerated()), id: \.element) { index, page in
                Button(page.title) {
                    model.page = page
                    openWindow(id: "main")
                }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
            Divider()
            Button("Actualiser la page") { model.refreshPage() }
                .keyboardShortcut("r")
                .disabled(!model.canRefreshPage)
        }
    }
}

extension AppModel {
    static let shared = AppModel()
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// L'app reste active dans la barre de menus quand la fenêtre est fermée.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Une feuille ouverte (annonce de mise à jour, confirmation…) fait ignorer « Quitter » à macOS,
        // sans aucun message. Fermer l'une d'elles ne perd rien, et une tâche en cours a sa propre alerte.
        NotificationCenter.default.addObserver(
            forName: NSWindow.willBeginSheetNotification, object: nil, queue: .main
        ) { _ in
            // La feuille n'est rattachée à sa fenêtre qu'une fois la notification passée.
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    for sheet in NSApp.windows.flatMap(\.sheets) { sheet.preventsApplicationTerminationWhenModal = false }
                }
            }
        }
    }

    /// Quitter pendant une tâche l'interromprait en silence : on demande d'abord.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let model = AppModel.shared
            guard let task = model.lock.active else { return .terminateNow }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Quitter alors qu'une tâche est en cours ?"
            alert.informativeText = "\(task) s'arrêtera avant la fin. Ce qui est déjà fait ne sera pas annulé."
            alert.addButton(withTitle: "Continuer la tâche")
            alert.addButton(withTitle: "Interrompre et quitter").hasDestructiveAction = true
            sender.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertSecondButtonReturn else {
                model.restoreTaskSheets()
                return .terminateCancel
            }
            guard model.lock.active != nil else { return .terminateNow }
            model.interruptRunningTask()
            quitWhenIdle(before: Date().addingTimeInterval(6))
            return .terminateLater
        }
    }

    /// Laisse à la tâche le temps de s'arrêter proprement, sans jamais bloquer la fermeture.
    @MainActor
    private func quitWhenIdle(before deadline: Date) {
        if AppModel.shared.lock.active == nil || Date() > deadline {
            NSApp.reply(toApplicationShouldTerminate: true)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            MainActor.assumeIsolated { self.quitWhenIdle(before: deadline) }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppModel.shared.status.stop() }
    }
}
