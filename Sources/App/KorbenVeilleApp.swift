import SwiftUI
import WidgetKit

@MainActor
final class VeilleModel: ObservableObject {
    @Published var veille: Veille?
    @Published var loading = false
    @Published var failed = false

    func load() async {
        loading = true; failed = false
        do {
            veille = try await KorbenAPI.fetchVeille()
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            failed = true
        }
        loading = false
    }
}

/// Sur macOS, un clic sur un lien du widget est envoyé à l'app hôte, pas au navigateur.
/// On le renvoie aussitôt au navigateur par défaut, et si l'app vient d'être lancée
/// uniquement pour ce clic, elle se referme sans laisser de fenêtre.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let launchDate = Date()

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "https" || url.scheme == "http" {
            NSWorkspace.shared.open(url)
        }
        if Date().timeIntervalSince(launchDate) < 3 {
            application.terminate(nil)
        }
    }
}

@main
struct KorbenVeilleApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    let model = VeilleModel()
    var body: some Scene {
        WindowGroup("Veille Korben") {
            ContentView(model: model)
                .frame(minWidth: 420, minHeight: 520)
        }
        .windowResizability(.contentSize)
        // Les liens reçus du widget ne doivent pas ouvrir de nouvelle fenêtre.
        .handlesExternalEvents(matching: [])
    }
}

struct ContentView: View {
    @ObservedObject var model: VeilleModel
    private var veille: Veille? { model.veille }
    private var loading: Bool { model.loading }
    private var failed: Bool { model.failed }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    KorbenBadge(size: 22)
                    Spacer()
                    Button {
                        Task { await load() }
                    } label: {
                        Label("Rafraîchir", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(KorbenStyle.orangeDark)
                    .disabled(loading)
                }
                SectionLabel(text: "L'actu tech & geek de Korben")

                if failed && veille == nil {
                    Text("Impossible de joindre mcp.korben.info.").foregroundStyle(KorbenStyle.orange)
                }
                if let v = veille {
                    ForEach(v.articles) { card($0) }
                } else if loading {
                    ProgressView().frame(maxWidth: .infinity)
                }

                Text("Pour ajouter le widget : clic droit sur le bureau › Modifier les widgets, puis cherchez « Korben ».")
                    .font(.footnote).foregroundStyle(KorbenStyle.meta).padding(.top, 8)
            }
            .padding(20)
        }
        .background(KorbenStyle.page)
        .preferredColorScheme(.dark)
        .task { await load() }
    }

    private func card(_ item: VeilleItem) -> some View {
        Link(destination: item.link) {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.title).font(.headline).foregroundStyle(KorbenStyle.title).multilineTextAlignment(.leading)
                if !item.summary.isEmpty {
                    Text(item.summary).font(.subheadline).foregroundStyle(KorbenStyle.meta).lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
                Text("\(item.author) · \(KorbenStyle.relative(item.date))")
                    .font(.caption).foregroundStyle(KorbenStyle.orange)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(KorbenStyle.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func load() async { await model.load() }
}
