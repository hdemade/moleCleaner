import SwiftUI

struct OptimizeView: View {
    @Environment(AppModel.self) private var model
    @LocalState private var confirming = false
    @LocalState private var withAdmin = true

    var body: some View {
        let store = model.optimize
        VStack(alignment: .leading, spacing: 14) {
            if let session = store.session {
                RunHero(session: session,
                        symbol: "wrench.and.screwdriver",
                        runningTitle: "Optimisation en cours…",
                        doneTitle: "Optimisation terminée",
                        interruptedTitle: "Optimisation interrompue",
                        hint: "Mole exécute ses tâches de maintenance ; certains services redémarrent.",
                        interruptedHint: "Les tâches déjà faites sont conservées. Les autres n'ont pas été lancées.") { store.dismissSession() }
            } else {
                PageIntro(text: "Tâches de maintenance bornées : DNS, Spotlight, caches Finder et QuickLook, LaunchServices, bases de données, agents de lancement…")
                if let error = store.lastError { ErrorBanner(message: error) }
                if store.loadingPreview && store.plan == nil {
                    ProgressView("Préparation de l'aperçu…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    preview(store)
                }
            }
        }
        .padding(20)
        .navigationTitle("Optimisation")
        .toolbar {
            if store.session == nil {
                ToolbarItem(placement: .primaryAction) { RefreshButton() }
                ToolbarItem(placement: .primaryAction) {
                    MainActionButton(title: "Optimiser…", symbol: "wrench.and.screwdriver") { confirming = true }
                        .disabled(model.lock.active != nil)
                }
            }
        }
        .task { if store.plan == nil { await store.loadPreview() } }
        .sheet(isPresented: $confirming) {
            VStack(alignment: .leading, spacing: 14) {
                Label("Lancer l'optimisation ?", systemImage: "wrench.and.screwdriver").font(.headline)
                Text("Mole exécute ses tâches de maintenance. Certaines relancent des services (Finder, DNS…) : ferme les apps signalées dans l'aperçu pour de meilleurs résultats.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle(isOn: $withAdmin) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Avec les droits administrateur")
                        Text("Nécessaire pour la plupart des tâches système. Le mot de passe est transmis à sudo et jamais enregistré.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Spacer()
                    Button("Annuler", role: .cancel) { confirming = false }
                    Button("Optimiser") {
                        confirming = false
                        store.run(withAdmin: withAdmin)
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 440)
        }
    }

    private func preview(_ store: OptimizeStore) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let summary = store.previewSummary { SummaryBox(summary: summary, mode: .preview) }
                if !store.diagnosis.isEmpty {
                    Card(title: "Diagnostic de performance", symbol: "stethoscope") {
                        ForEach(store.diagnosis) { LogLineRow(line: $0, mode: .preview) }
                    }
                }
                if let plan = store.plan { tasks(plan) }
            }
        }
    }

    @ViewBuilder
    private func tasks(_ plan: OptimizePlan) -> some View {
        if plan.planned.isEmpty {
            Label("Aucune tâche à appliquer pour le moment.", systemImage: "checkmark.circle.fill")
                .statusLabel(.green)
        } else {
            heading("À appliquer", count: plan.planned.count)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)], spacing: 12) {
                ForEach(plan.planned) { section in
                    Card(title: MoleText.localize(section.title), symbol: "gearshape.2") {
                        ForEach(section.entries) { LogLineRow(line: $0, mode: .preview) }
                    }
                }
            }
        }
        if !plan.attention.isEmpty {
            heading("À vérifier", count: plan.attention.count)
            ForEach(plan.attention) { taskRow($0) }
        }
        if !plan.settled.isEmpty {
            DisclosureGroup("Déjà en ordre ou ignoré (\(plan.settled.count))") {
                VStack(alignment: .leading, spacing: 10) {
                    // Rien ne sera fait ici : on décrit l'état, pas une action à venir.
                    ForEach(plan.settled) { taskRow($0, mode: .done) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
                .padding(.leading, 18)
            }
        }
    }

    private func heading(_ title: String, count: Int) -> some View {
        Text("\(title) (\(count))")
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }

    private func taskRow(_ section: OutputSection, mode: MoleText.Mode = .preview) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(MoleText.localize(section.title)).font(.callout.weight(.medium))
            ForEach(section.entries) { LogLineRow(line: $0, mode: mode) }
        }
    }
}
