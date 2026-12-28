// Outil de développement : rend chaque page de l'app dans une fenêtre hors écran et
// l'exporte en PNG (aucune permission d'enregistrement d'écran requise).
// Chaque page est rendue en clair, puis en sombre (<page>-dark.png).
// Usage : scripts/snapshots.sh <dossier de sortie> [pages séparées par des virgules]
import AppKit
import SwiftUI

@MainActor
final class Snapshotter {
    let model = AppModel()
    let output: String
    /// Pages à rendre ; toutes si la liste est vide.
    let only: [String]
    private var window: NSWindow?

    init(output: String, only: [String]) {
        self.output = output
        self.only = only
    }

    private func wanted(_ name: String) -> Bool { only.isEmpty || only.contains(name) }

    func run() async {
        // Mêmes réglages que la fenêtre créée par SwiftUI : sans eux, le titre et les boutons de la
        // barre d'outils se placent au-dessus de la barre latérale.
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 1120, height: 740),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        let hosting = NSHostingController(rootView: ContentView().environment(model))
        hosting.sceneBridgingOptions = [.all]
        window.toolbarStyle = .unified
        window.contentViewController = hosting
        window.setContentSize(NSSize(width: 1120, height: 740))
        window.orderFrontRegardless()
        self.window = window

        await model.bootstrap()
        if wanted("clean") { model.clean.scan() }
        try? await Task.sleep(for: .seconds(5))

        let pages: [(Page, Double)] = [(.status, 4), (.analyze, 75), (.duplicates, 2), (.purge, 10), (.installers, 8), (.uninstall, 12), (.optimize, 20), (.history, 5), (.clean, 45)]
        for (page, delay) in pages where wanted(page.rawValue) {
            model.page = page
            try? await Task.sleep(for: .seconds(delay))
            // Le cadre de la fenêtre contient aussi la barre d'outils.
            await snap(window, name: page.rawValue)
        }

        // Largeur minimale de la fenêtre : noms et colonnes doivent rester lisibles.
        window.setContentSize(NSSize(width: 860, height: 560))
        for page in [Page.analyze, .history, .duplicates, .uninstall] where wanted(page.rawValue) {
            model.page = page
            try? await Task.sleep(for: .seconds(4))
            await snap(window, name: "\(page.rawValue)-narrow")
        }

        let menu = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 300, height: 380),
                            styleMask: [.borderless], backing: .buffered, defer: false)
        menu.contentView = NSHostingView(rootView: MenuBarView().environment(model).background(Color(nsColor: .windowBackgroundColor)))
        menu.orderFrontRegardless()
        try? await Task.sleep(for: .seconds(2))
        await snap(menu, name: "menubar")

        model.status.stop()
        try? await Task.sleep(for: .seconds(0.5))
        exit(0)
    }

    private func snap(_ window: NSWindow, name: String) async {
        for (style, suffix) in [(NSAppearance.Name.aqua, ""), (.darkAqua, "-dark")] {
            NSApp.appearance = NSAppearance(named: style)
            try? await Task.sleep(for: .seconds(0.6))
            render(window, name: name + suffix)
        }
        NSApp.appearance = NSAppearance(named: .aqua)
    }

    private func render(_ window: NSWindow, name: String) {
        // Le cadre de la fenêtre contient aussi la barre d'outils.
        guard let view = window.contentView?.superview ?? window.contentView,
              let layer = view.bitmapImageRepForCachingDisplay(in: view.bounds),
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return }
        view.cacheDisplay(in: view.bounds, to: layer)
        // Le rendu n'a pas de fond : on le pose sur celui de la fenêtre.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        window.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.setFill()
            NSRect(origin: .zero, size: rep.size).fill()
        }
        layer.draw(in: NSRect(origin: .zero, size: rep.size), from: .zero, operation: .sourceOver,
                   fraction: 1, respectFlipped: false, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        let url = URL(fileURLWithPath: output).appendingPathComponent("\(name).png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("✓ \(name).png")
        fflush(stdout)
    }
}

MainActor.assumeIsolated {
    // Sans recherche de mise à jour : ses fenêtres couvriraient les pages. Réglage non enregistré.
    UserDefaults.standard.register(defaults: ["autoCheckUpdates": false, "autoCheckAppUpdates": false])
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.appearance = NSAppearance(named: .aqua)
    let arguments = CommandLine.arguments
    let snapper = Snapshotter(output: arguments.count > 1 ? arguments[1] : "build/snapshots",
                              only: arguments.count > 2 ? arguments[2].split(separator: ",").map(String.init) : [])
    Task { await snapper.run() }
    app.run()
}
