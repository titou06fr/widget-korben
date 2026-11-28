import SwiftUI
import WidgetKit

@MainActor
final class VeilleModel: ObservableObject {
    @Published var veille: Veille?
    @Published var loading = false
    @Published var failed = false

    // Filtres et tri, mémorisés d'une ouverture à l'autre.
    static let all = "Toutes"
    @Published var section: String = UserDefaults.standard.string(forKey: "section") ?? VeilleModel.all {
        didSet { UserDefaults.standard.set(section, forKey: "section") }
    }
    @Published var author: String = UserDefaults.standard.string(forKey: "author") ?? VeilleModel.all {
        didSet { UserDefaults.standard.set(author, forKey: "author") }
    }
    @Published var oldestFirst: Bool = UserDefaults.standard.bool(forKey: "oldestFirst") {
        didSet { UserDefaults.standard.set(oldestFirst, forKey: "oldestFirst") }
    }

    var sections: [String] {
        let all = (veille?.articles ?? []).flatMap(\.categories)
        return Set(all).sorted { $0.localizedCompare($1) == .orderedAscending }
    }

    var authors: [String] {
        let counts = Dictionary(grouping: veille?.articles ?? [], by: \.authorName).mapValues(\.count)
        return counts.keys.sorted { counts[$0]! != counts[$1]! ? counts[$0]! > counts[$1]! : $0 < $1 }
    }

    var filtered: [VeilleItem] {
        let items = (veille?.articles ?? []).filter {
            (section == Self.all || $0.categories.contains(section)) &&
            (author == Self.all || $0.authorName == author)
        }
        return items.sorted {
            let a = $0.date ?? .distantPast, b = $1.date ?? .distantPast
            return oldestFirst ? a < b : a > b
        }
    }

    var isFiltering: Bool { section != Self.all || author != Self.all }

    func resetFilters() { section = Self.all; author = Self.all }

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
                .frame(minWidth: 500, minHeight: 560)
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

                if veille != nil { filterBar }

                if failed && veille == nil {
                    Text("Impossible de joindre korben.info.").foregroundStyle(KorbenStyle.orange)
                }
                if veille != nil {
                    let items = model.filtered
                    if items.isEmpty {
                        VStack(spacing: 8) {
                            Text("Aucun article pour ce filtre.").foregroundStyle(KorbenStyle.meta)
                            Button("Tout afficher") { model.resetFilters() }
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 30)
                    } else {
                        ForEach(items) { card($0) }
                    }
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

    /// Menus Rubrique, Auteur et Tri, au-dessus de la liste.
    private var filterBar: some View {
        HStack(spacing: 8) {
            Menu {
                Picker("Rubrique", selection: $model.section) {
                    Text("Toutes les rubriques").tag(VeilleModel.all)
                    Divider()
                    ForEach(model.sections, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Label(model.section == VeilleModel.all ? "Rubrique" : model.section, systemImage: "square.grid.2x2")
            }
            .fixedSize()

            Menu {
                Picker("Auteur", selection: $model.author) {
                    Text("Tous les auteurs").tag(VeilleModel.all)
                    Divider()
                    ForEach(model.authors, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Label(model.author == VeilleModel.all ? "Auteur" : model.author, systemImage: "person")
            }
            .fixedSize()

            Menu {
                Picker("Tri", selection: $model.oldestFirst) {
                    Text("Plus récents d'abord").tag(false)
                    Text("Plus anciens d'abord").tag(true)
                }
                .pickerStyle(.inline)
            } label: {
                Label(model.oldestFirst ? "Plus anciens" : "Plus récents", systemImage: "arrow.up.arrow.down")
            }
            .fixedSize()

            Spacer(minLength: 0)

            if model.isFiltering {
                Button("Effacer") { model.resetFilters() }
                    .buttonStyle(.link)
                    .tint(KorbenStyle.orange)
            }
            Text("\(model.filtered.count) article\(model.filtered.count > 1 ? "s" : "")")
                .font(.caption).foregroundStyle(KorbenStyle.meta)
        }
        .controlSize(.small)
    }

    private func card(_ item: VeilleItem) -> some View {
        Link(destination: item.link) {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.title).font(.headline).foregroundStyle(KorbenStyle.title).multilineTextAlignment(.leading)
                if !item.summary.isEmpty {
                    Text(item.summary).font(.subheadline).foregroundStyle(KorbenStyle.meta).lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
                HStack(spacing: 6) {
                    Text("\(item.author) · \(KorbenStyle.relative(item.date))")
                        .font(.caption).foregroundStyle(KorbenStyle.orange)
                    ForEach(item.categories.prefix(2), id: \.self) { c in
                        Text(c)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(KorbenStyle.meta)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(KorbenStyle.page, in: Capsule())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(KorbenStyle.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func load() async { await model.load() }
}
