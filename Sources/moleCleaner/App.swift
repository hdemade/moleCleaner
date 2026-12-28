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

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppModel.shared.status.stop() }
    }
}
