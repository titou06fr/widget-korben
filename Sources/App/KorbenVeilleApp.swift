import ServiceManagement
import SwiftUI
import UserNotifications
import WidgetKit

/// Vues de la liste : toute la veille, les articles des mots-clés surveillés, ou « À lire plus tard ».
enum Vue: Hashable { case tout, motsCles, plusTard }

@MainActor
final class VeilleModel: ObservableObject {
    static let shared = VeilleModel()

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

    /// « À lire plus tard » : liste partagée avec le widget (SharedStore).
    @Published var saved: [VeilleItem] = SharedStore.saved()
    @Published var vue: Vue = .tout
    /// Recherche dans les titres et résumés.
    @Published var search = ""

    /// Articles déjà ouverts (dans l'app ou depuis le widget), affichés en gris.
    @Published var readIDs: Set<String> = SharedStore.readIDs()

    /// Mots-clés surveillés (partagés avec le widget, qui met aussi ces articles en avant).
    @Published var keywords: [String] = SharedStore.keywords()
    @Published var notifyKeywords: Bool = UserDefaults.standard.bool(forKey: "notifyKeywords") {
        didSet {
            UserDefaults.standard.set(notifyKeywords, forKey: "notifyKeywords")
            if notifyKeywords { Task { await Notifier.shared.requestAuthorization() } }
        }
    }

    /// Ouverture automatique à l'ouverture de session (élément de connexion macOS).
    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            // Refus éventuel (Réglages Système › Général › Ouverture) : on affiche l'état réel.
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// Derniers articles pour le menu de la barre des menus (flux en mémoire, sinon le cache,
    /// lu une seule fois au démarrage plutôt qu'à chaque affichage du menu).
    var latest: [VeilleItem] { veille.map { Array($0.articles.prefix(8)) } ?? cachedLatest }
    private let cachedLatest = Array(SharedStore.cachedVeille()?.articles.prefix(8) ?? [])

    /// Un seul chargement à la fois (minuterie de 15 min, clic sur Rafraîchir, ouverture de session…).
    private var isFetching = false

    private init() {
        // Tant que l'app tourne (fenêtre ouverte ou non : elle reste dans la barre des menus),
        // le flux est relu toutes les 15 minutes, pour les notifications des mots-clés.
        // Les mises à jour sont vérifiées au lancement, puis une fois par jour.
        Task { [weak self] in
            await self?.checkForUpdates()
            while true {
                try? await Task.sleep(for: .seconds(15 * 60))
                await self?.load(background: true)
                await self?.checkForUpdates()
            }
        }
    }

    // MARK: Mises à jour

    /// Version plus récente publiée sur GitHub (nil si l'app est à jour ou si la vérification est coupée).
    @Published var update: AvailableUpdate?
    @Published var checkUpdates: Bool = UserDefaults.standard.object(forKey: "checkUpdates") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(checkUpdates, forKey: "checkUpdates")
            if checkUpdates { lastUpdateCheck = nil; Task { await checkForUpdates() } } else { update = nil }
        }
    }
    /// Version dont l'utilisateur a fermé le bandeau (le menu continue de la proposer).
    @Published var dismissedUpdate: String? = UserDefaults.standard.string(forKey: "dismissedUpdate") {
        didSet { UserDefaults.standard.set(dismissedUpdate, forKey: "dismissedUpdate") }
    }
    var showUpdateBanner: Bool { update.map { $0.version != dismissedUpdate } ?? false }
    private var lastUpdateCheck: Date?

    /// Demande à GitHub la dernière Release (au plus une fois par jour ; nouvel essai
    /// une heure plus tard en cas d'échec). Une notification par nouvelle version.
    func checkForUpdates() async {
        guard checkUpdates, let installed = Updates.installedVersion else { return }
        if let last = lastUpdateCheck, Date().timeIntervalSince(last) < 24 * 3600 { return }
        lastUpdateCheck = Date()
        do {
            update = try await Updates.check(installed: installed)
        } catch {
            lastUpdateCheck = Date().addingTimeInterval(-23 * 3600)
            return
        }
        if let u = update, UserDefaults.standard.string(forKey: "notifiedUpdate") != u.version {
            UserDefaults.standard.set(u.version, forKey: "notifiedUpdate")
            await Notifier.shared.notifyUpdate(u)
        }
    }

    // MARK: Lus

    func open(_ item: VeilleItem) {
        setRead(item, true)
        NSWorkspace.shared.open(item.link)
    }

    func setRead(_ item: VeilleItem, _ read: Bool) {
        SharedStore.setRead(item.id, read)
        readIDs = SharedStore.readIDs()
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Mots-clés

    func addKeyword(_ word: String) {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty, !keywords.contains(where: { $0.caseInsensitiveCompare(w) == .orderedSame }) else { return }
        keywords.append(w)
        SharedStore.setKeywords(keywords)
        // Les articles déjà présents sont mis en avant, mais ne déclenchent pas de notification.
        Notifier.shared.markNotified((veille?.articles ?? []).filter { $0.matchedKeyword(in: [w]) != nil })
        WidgetCenter.shared.reloadAllTimelines()
    }

    func removeKeyword(_ word: String) {
        keywords.removeAll { $0 == word }
        SharedStore.setKeywords(keywords)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func keyword(for item: VeilleItem) -> String? { item.matchedKeyword(in: keywords) }

    /// Relit ce que le widget a pu changer (marque-pages, articles lus).
    func reloadShared() {
        let s = SharedStore.saved()
        if s != saved { saved = s }
        let r = SharedStore.readIDs()
        if r != readIDs { readIDs = r }
    }

    var savedIDs: Set<String> { Set(saved.map(\.id)) }

    func toggleSaved(_ item: VeilleItem) {
        SharedStore.toggleSaved(item)
        saved = SharedStore.saved()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Articles de la vue choisie.
    private var base: [VeilleItem] {
        switch vue {
        case .tout: veille?.articles ?? []
        case .motsCles: (veille?.articles ?? []).filter { keyword(for: $0) != nil }
        case .plusTard: saved
        }
    }

    var keywordCount: Int { (veille?.articles ?? []).filter { keyword(for: $0) != nil }.count }

    var sections: [String] {
        let all = base.flatMap(\.categories)
        return Set(all).sorted { $0.localizedCompare($1) == .orderedAscending }
    }

    var authors: [String] {
        let counts = Dictionary(grouping: base, by: \.authorName).mapValues(\.count)
        return counts.keys.sorted { counts[$0]! != counts[$1]! ? counts[$0]! > counts[$1]! : $0 < $1 }
    }

    var filtered: [VeilleItem] {
        let items = base.filter {
            (section == Self.all || $0.categories.contains(section)) &&
            (author == Self.all || $0.authorName == author) &&
            $0.matches(search: search)
        }
        return items.sorted {
            let a = $0.date ?? .distantPast, b = $1.date ?? .distantPast
            return oldestFirst ? a < b : a > b
        }
    }

    var isFiltering: Bool { section != Self.all || author != Self.all || !search.isEmpty }

    func resetFilters() { section = Self.all; author = Self.all; search = "" }

    /// background : relecture automatique (toutes les 15 min). Les widgets ne sont alors rechargés
    /// que si le flux a changé : macOS limite le nombre de rechargements par jour (budget WidgetKit),
    /// et ceux demandés par une app en arrière-plan entament ce budget.
    func load(background: Bool = false) async {
        guard !isFetching else { return }
        isFetching = true
        defer { isFetching = false; loading = false }
        if !background { loading = true }
        failed = false
        do {
            // Passe par le cache partagé : le widget profite aussi du flux téléchargé ici.
            let before = (veille ?? SharedStore.cachedVeille())?.articles.map(\.id)
            let v = try await SharedStore.veille(maxAge: 0, force: true)
            veille = v
            if !background || v.articles.map(\.id) != before {
                WidgetCenter.shared.reloadAllTimelines()
            }
            if notifyKeywords && !keywords.isEmpty {
                await Notifier.shared.notify(v.articles.compactMap { a in keyword(for: a).map { (a, $0) } })
            }
        } catch let e as SharedStore.Offline {
            // Hors ligne : on signale l'échec, en gardant (ou en affichant) le dernier flux connu.
            failed = true
            if veille == nil { veille = e.cached }
        } catch {
            failed = true
        }
    }
}

/// Sur macOS, un clic sur un lien du widget est envoyé à l'app hôte, pas au navigateur.
/// On le renvoie aussitôt au navigateur par défaut, et si l'app vient d'être lancée
/// uniquement pour ce clic, elle se referme sans laisser de fenêtre.
///
/// Fenêtre fermée, l'app quitte le Dock mais reste dans la barre des menus (veille des
/// mots-clés). Lancée à l'ouverture de session, elle démarre directement ainsi, sans fenêtre.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let launchDate = Date()
    static let windowTitle = "Veille Korben"

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = Notifier.shared
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            let closing = note.object as? NSWindow
            MainActor.assumeIsolated { Self.mainWindowWillClose(closing) }
        }
        if Self.launchedAtLogin {
            DispatchQueue.main.async {
                NSApp.windows.filter { $0.title == Self.windowTitle }.forEach { $0.close() }
                NSApp.setActivationPolicy(.accessory)
            }
            Task { await VeilleModel.shared.load(background: true) }
        }
    }

    /// Lancement par l'ouverture de session (événement « ouvrir » marqué élément de connexion).
    private static var launchedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventID == kAEOpenApplication &&
            event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    /// Dernière fenêtre principale fermée : l'app quitte le Dock et reste dans la barre des menus.
    private static func mainWindowWillClose(_ closing: NSWindow?) {
        guard closing?.title == windowTitle else { return }
        let others = NSApp.windows.filter { $0 !== closing && $0.title == windowTitle && $0.isVisible }
        if others.isEmpty { NSApp.setActivationPolicy(.accessory) }
    }

    /// Réouverture (Dock, Spotlight, Finder) alors que l'app est seulement dans la barre des menus :
    /// elle reprend sa place dans le Dock, avec ses menus, et sa fenêtre revient.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NSApp.setActivationPolicy(.regular)
        if !flag, let w = NSApp.windows.first(where: { $0.title == Self.windowTitle }) {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return false
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        var opened = false
        for url in urls where KorbenAPI.isSafeHTTPS(url) {
            NSWorkspace.shared.open(url)
            // Article ouvert depuis le widget : il passe en « lu ».
            SharedStore.setRead(url.absoluteString, true)
            opened = true
        }
        guard opened else { return }
        WidgetCenter.shared.reloadAllTimelines()
        let model = VeilleModel.shared
        model.reloadShared()
        // App lancée uniquement pour ce clic : elle se referme, sauf si elle doit rester
        // résidente (ouverture de session ou alertes) ; elle part alors dans la barre des menus.
        guard Date().timeIntervalSince(launchDate) < 3 else { return }
        if model.launchAtLogin || model.notifyKeywords {
            DispatchQueue.main.async {
                NSApp.windows.filter { $0.title == Self.windowTitle }.forEach { $0.close() }
                NSApp.setActivationPolicy(.accessory)
            }
            Task { await model.load(background: true) }
        } else {
            application.terminate(nil)
        }
    }
}

@main
struct KorbenVeilleApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    /// Pas observé ici : seules ContentView et MenuBarContent se redessinent quand le modèle change.
    private let model = VeilleModel.shared
    var body: some Scene {
        WindowGroup(AppDelegate.windowTitle, id: "main") {
            ContentView(model: model)
                .frame(minWidth: 500, minHeight: 560)
        }
        .windowResizability(.contentSize)
        // Les liens reçus du widget ne doivent pas ouvrir de nouvelle fenêtre.
        .handlesExternalEvents(matching: [])
        .commands {
            // Panneau « À propos » standard, avec la mention « non officiel ».
            CommandGroup(replacing: .appInfo) {
                Button("À propos de Korben Veille") { Unofficial.showAboutPanel() }
            }
            CommandGroup(replacing: .help) {
                Button("Signaler un problème (GitHub)…") { NSWorkspace.shared.open(Updates.issuesPage) }
            }
        }

        MenuBarExtra {
            MenuBarContent(model: model)
        } label: {
            Image(nsImage: MenuBarIcon.image)
                .accessibilityLabel("Veille Korben")
        }
    }
}

/// Mention « projet personnel, non officiel » (demandée par Korben) : personne ne doit
/// le contacter pour le support de l'app. Affichée dans la fenêtre, le menu de la barre
/// des menus et le panneau « À propos » ; le support passe par les issues GitHub.
enum Unofficial {
    static let notice = "Projet personnel non officiel, fait par un lecteur de korben.info. "
        + "Korben n'en assure ni le développement ni le support."
    /// Auteur et contact, affichés dans le panneau « À propos » (choix de l'auteur).
    static let author = "Fait par Thierry, lecteur et fan de korben.info depuis plus de 20 ans."
    static let contact = "titounice@gmail.com"

    static func showAboutPanel() {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: style,
        ]
        let credits = NSMutableAttributedString(string: author + "\nContact : ", attributes: attrs)
        var mail = attrs
        mail[.link] = URL(string: "mailto:\(contact)")
        credits.append(NSAttributedString(string: contact, attributes: mail))
        credits.append(NSAttributedString(string: "\n\n" + notice + "\nUn bug, une question ? ", attributes: attrs))
        var link = attrs
        link[.link] = Updates.issuesPage
        credits.append(NSAttributedString(string: "Ouvrez une issue sur GitHub", attributes: link))
        credits.append(NSAttributedString(string: ".", attributes: attrs))
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}

/// Icône de la barre des menus : la tête de l'avatar de Korben, détourée, en noir et blanc
/// (Resources/menubar-avatar.png, créée par Tools/MakeMenuBarIcon.swift).
enum MenuBarIcon {
    static let image: NSImage = {
        let img = Bundle.main.url(forResource: "menubar-avatar", withExtension: "png").flatMap(NSImage.init(contentsOf:))
            ?? NSImage(systemSymbolName: "newspaper", accessibilityDescription: "Veille Korben")!
        img.size = NSSize(width: 18, height: 18)
        img.isTemplate = false   // photo en niveaux de gris, pas une silhouette teintée par macOS
        return img
    }()
}

/// Menu de la barre des menus : derniers articles, fenêtre, rafraîchir, ouverture de session.
struct MenuBarContent: View {
    @ObservedObject var model: VeilleModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let items = model.latest
        if let u = model.update {
            Button("⬆︎ Nouvelle version \(u.version) disponible…") { NSWorkspace.shared.open(u.page) }
            Divider()
        }
        if items.isEmpty {
            Text("Aucun article chargé")
        } else {
            Section("Derniers articles") {
                ForEach(items) { item in
                    let read = model.readIDs.contains(item.id)
                    let mark = model.keyword(for: item) != nil ? "★ " : (read ? "" : "• ")
                    Button(mark + String(item.title.prefix(70))) { model.open(item) }
                }
            }
        }
        Divider()
        Button("Ouvrir Veille Korben") {
            NSApp.setActivationPolicy(.regular)
            if let w = NSApp.windows.first(where: { $0.title == AppDelegate.windowTitle }) {
                w.makeKeyAndOrderFront(nil)
            } else {
                openWindow(id: "main")
            }
            NSApp.activate(ignoringOtherApps: true)
        }
        .keyboardShortcut("o")
        Button("Rafraîchir") { Task { await model.load() } }
            .keyboardShortcut("r")
        Toggle("Ouvrir à l'ouverture de session", isOn: Binding(
            get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
        Toggle("Vérifier les mises à jour", isOn: $model.checkUpdates)
        Divider()
        Button("À propos (projet non officiel)…") { Unofficial.showAboutPanel() }
        Button("Signaler un problème (GitHub)…") { NSWorkspace.shared.open(Updates.issuesPage) }
        Divider()
        Button("Quitter Korben Veille") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

struct ContentView: View {
    @ObservedObject var model: VeilleModel
    private var veille: Veille? { model.veille }
    private var loading: Bool { model.loading }
    private var failed: Bool { model.failed }
    @State private var showKeywords = false

    var body: some View {
        // Liste filtrée calculée une seule fois par rendu.
        let items = veille != nil ? model.filtered : []
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    KorbenBadge(size: 22)
                    Spacer()
                    Button { showKeywords.toggle() } label: {
                        Label("Mots-clés", systemImage: model.keywords.isEmpty ? "star" : "star.fill")
                    }
                    .popover(isPresented: $showKeywords, arrowEdge: .bottom) { KeywordsPanel(model: model) }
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

                if model.showUpdateBanner, let u = model.update { updateBanner(u) }

                if veille != nil {
                    HStack(spacing: 12) {
                        Picker("Vue", selection: $model.vue) {
                            Text("Toute la veille").tag(Vue.tout)
                            if !model.keywords.isEmpty {
                                Text("★ Mots-clés (\(model.keywordCount))").tag(Vue.motsCles)
                            }
                            Text("À lire plus tard (\(model.saved.count))").tag(Vue.plusTard)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                        searchField
                    }
                    filterBar(count: items.count)
                }

                if failed {
                    Label(veille == nil ? "Impossible de joindre korben.info."
                                        : "Hors ligne : korben.info ne répond pas, voici le dernier flux reçu.",
                          systemImage: "wifi.exclamationmark")
                        .font(.callout).foregroundStyle(KorbenStyle.orange)
                }
                if veille != nil {
                    if items.isEmpty && model.vue == .plusTard && !model.isFiltering {
                        VStack(spacing: 6) {
                            Image(systemName: "bookmark").font(.title2).foregroundStyle(KorbenStyle.orange)
                            Text("Aucun article de côté.").foregroundStyle(KorbenStyle.title)
                            Text("Cliquez sur le marque-page d'un article, ici ou dans le widget, pour le retrouver ici.")
                                .font(.callout).foregroundStyle(KorbenStyle.meta).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 30)
                    } else if items.isEmpty {
                        VStack(spacing: 8) {
                            Text("Aucun article pour ce filtre.").foregroundStyle(KorbenStyle.meta)
                            Button("Tout afficher") { model.resetFilters() }
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 30)
                    } else {
                        // Paresseux : seules les cartes visibles (et leurs vignettes) sont chargées.
                        LazyVStack(alignment: .leading, spacing: 14) {
                            ForEach(items) { card($0) }
                        }
                    }
                } else if loading {
                    ProgressView().frame(maxWidth: .infinity)
                }

                Text("Pour ajouter le widget : clic droit sur le bureau › Modifier les widgets, puis cherchez « Korben ».")
                    .font(.footnote).foregroundStyle(KorbenStyle.meta).padding(.top, 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Unofficial.notice)
                    HStack(spacing: 4) {
                        Text("Un bug, une question ?")
                        Link("Ouvrez une issue sur GitHub", destination: Updates.issuesPage)
                            .tint(KorbenStyle.orange)
                    }
                }
                .font(.footnote).foregroundStyle(KorbenStyle.meta)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
        .background(KorbenStyle.page)
        .preferredColorScheme(.dark)
        .task { await load() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.reloadShared()
        }
        .onChange(of: model.keywords.isEmpty) { _, empty in if empty && model.vue == .motsCles { model.vue = .tout } }
    }

    /// Bandeau « nouvelle version » : ouvre la page de la Release, ou se ferme pour cette version.
    private func updateBanner(_ u: AvailableUpdate) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill").font(.title3).foregroundStyle(KorbenStyle.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Korben Veille \(u.version) est disponible").font(.callout.weight(.semibold))
                    .foregroundStyle(KorbenStyle.title)
                Text("Vous avez la \(Updates.installedVersion ?? "?"). Téléchargez la nouvelle version, puis remplacez l'app dans Applications.")
                    .font(.caption).foregroundStyle(KorbenStyle.meta)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Télécharger") { NSWorkspace.shared.open(u.page) }
                .buttonStyle(.borderedProminent).tint(KorbenStyle.orangeDark)
            Button { model.dismissedUpdate = u.version } label: {
                Image(systemName: "xmark").foregroundStyle(KorbenStyle.meta)
            }
            .buttonStyle(.plain)
            .help("Masquer pour cette version (le menu de la barre des menus la propose toujours)")
        }
        .padding(12)
        .background(KorbenStyle.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(KorbenStyle.orange.opacity(0.6), lineWidth: 1))
    }

    /// Champ de recherche (titres et résumés).
    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(KorbenStyle.meta)
            TextField("Rechercher dans les titres et les résumés", text: $model.search)
                .textFieldStyle(.plain)
            if !model.search.isEmpty {
                Button { model.search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(KorbenStyle.meta)
                }
                .buttonStyle(.plain)
                .help("Effacer la recherche")
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(KorbenStyle.card, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .frame(maxWidth: .infinity)
    }

    /// Menus Rubrique, Auteur et Tri, au-dessus de la liste.
    private func filterBar(count: Int) -> some View {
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
            Text("\(count) article\(count > 1 ? "s" : "")")
                .font(.caption).foregroundStyle(KorbenStyle.meta)
        }
        .controlSize(.small)
    }

    private func card(_ item: VeilleItem) -> some View {
        let isRead = model.readIDs.contains(item.id)
        let keyword = model.keyword(for: item)
        return Button { model.open(item) } label: {
            HStack(alignment: .top, spacing: 14) {
                if let url = item.imageURL {
                    ArticleImage(url: url)
                        .saturation(isRead ? 0.15 : 1)
                        .opacity(isRead ? 0.55 : 1)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.title).font(.headline)
                        .foregroundStyle(isRead ? KorbenStyle.meta : KorbenStyle.title)
                        .multilineTextAlignment(.leading)
                    if !item.summary.isEmpty {
                        Text(item.summary).font(.subheadline)
                            .foregroundStyle(KorbenStyle.meta.opacity(isRead ? 0.7 : 1))
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                    HStack(spacing: 6) {
                        if let keyword { KeywordTag(text: keyword, size: 10.5) }
                        Text("\(item.author) · \(KorbenStyle.relative(item.date))")
                            .font(.caption).foregroundStyle(isRead ? KorbenStyle.meta : KorbenStyle.orange)
                        ForEach(item.categories.prefix(2), id: \.self) { SectionTag(text: $0, size: 10.5) }
                        if isRead {
                            Text("Lu").font(.caption2.weight(.semibold)).foregroundStyle(KorbenStyle.meta)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 22)   // place du marque-page
            }
            .padding(14)
            .background(KorbenStyle.card.opacity(isRead ? 0.6 : 1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                // Mot-clé surveillé : liseré orange.
                if keyword != nil {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(KorbenStyle.orange.opacity(isRead ? 0.4 : 0.9), lineWidth: 1.5)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(isRead ? "Marquer comme non lu" : "Marquer comme lu") { model.setRead(item, !isRead) }
            Button(model.savedIDs.contains(item.id) ? "Retirer de « À lire plus tard »" : "Lire plus tard") {
                model.toggleSaved(item)
            }
        }
        .overlay(alignment: .topTrailing) {
            let isSaved = model.savedIDs.contains(item.id)
            Button { model.toggleSaved(item) } label: {
                Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isSaved ? KorbenStyle.orange : KorbenStyle.meta)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isSaved ? "Retirer de « À lire plus tard »" : "Lire plus tard")
            .padding(8)
        }
    }

    private func load() async { await model.load() }
}

/// Image de l'article dans sa carte, chargée à l'affichage (et gardée en cache).
struct ArticleImage: View {
    let url: URL
    @State private var image: CGImage?
    var body: some View {
        ZStack {
            KorbenStyle.page
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            }
        }
        .frame(width: 160, height: 90)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .task(id: url) {
            let img = await ThumbnailCache.shared.image(url)
            withAnimation(.easeOut(duration: 0.2)) { image = img }
        }
    }
}

/// Panneau « Mots-clés » : ajout, suppression, notifications.
struct KeywordsPanel: View {
    @ObservedObject var model: VeilleModel
    @State private var newWord = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Mots-clés surveillés").font(.headline)
            Text("Les articles qui en parlent (titre ou résumé) sont mis en avant, dans l'app et dans le widget.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("Raspberry, Linux, IA…", text: $newWord)
                    .onSubmit(add)
                Button("Ajouter", action: add).disabled(newWord.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if model.keywords.isEmpty {
                Text("Aucun mot-clé pour l'instant.").font(.callout).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(model.keywords, id: \.self) { w in
                        HStack {
                            Image(systemName: "star.fill").foregroundStyle(KorbenStyle.orange).font(.caption)
                            Text(w)
                            Spacer()
                            Button { model.removeKeyword(w) } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain).foregroundStyle(.secondary)
                                .help("Retirer « \(w) »")
                        }
                    }
                }
            }
            Divider()
            Toggle("Me prévenir par une notification", isOn: $model.notifyKeywords)
            Toggle("Ouvrir à l'ouverture de session", isOn: Binding(
                get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
            Text(model.launchAtLogin
                 ? "Le flux est vérifié toutes les 15 minutes, fenêtre fermée comprise : l'app reste dans la barre des menus (icône tête de Korben). Les alertes s'arrêtent seulement si vous la quittez."
                 : "Le flux est vérifié toutes les 15 minutes tant que l'app tourne (fenêtre fermée, elle reste dans la barre des menus). ⚠︎ Si vous la quittez ou redémarrez le Mac, les alertes s'arrêtent : activez l'ouverture de session.")
                .font(.caption).foregroundStyle(model.launchAtLogin ? .secondary : KorbenStyle.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 320)
    }

    private func add() {
        model.addKeyword(newWord)
        newWord = ""
    }
}

/// Notifications des mots-clés surveillés. Un clic sur la notification ouvre l'article.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private let defaults = UserDefaults.standard

    @discardableResult
    func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Articles déjà signalés (pour ne jamais notifier deux fois).
    private var notified: [String] {
        get { defaults.stringArray(forKey: "notifiedIDs") ?? [] }
        set { defaults.set(Array(newValue.suffix(500)), forKey: "notifiedIDs") }
    }

    func markNotified(_ items: [VeilleItem]) {
        var list = notified          // une seule lecture de UserDefaults
        var known = Set(list)
        for id in items.map(\.id) where known.insert(id).inserted { list.append(id) }
        notified = list
    }

    /// Signale les nouveaux articles qui contiennent un mot-clé (3 notifications au plus, sinon un résumé).
    func notify(_ matches: [(VeilleItem, String)]) async {
        let known = Set(notified)
        let fresh = matches.filter { !known.contains($0.0.id) }
        guard !fresh.isEmpty else { return }
        markNotified(fresh.map(\.0))
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        if fresh.count > 3 {
            let c = UNMutableNotificationContent()
            c.title = "Veille Korben"
            c.body = "\(fresh.count) nouveaux articles parlent de vos mots-clés (\(Set(fresh.map(\.1)).sorted().joined(separator: ", ")))."
            c.sound = .default
            try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
            return
        }
        for (item, keyword) in fresh {
            let c = UNMutableNotificationContent()
            c.title = "★ \(keyword)"
            c.body = item.title
            c.subtitle = item.authorName
            c.sound = .default
            c.userInfo = ["link": item.link.absoluteString, "id": item.id]
            try? await center.add(UNNotificationRequest(identifier: item.id, content: c, trigger: nil))
        }
    }

    /// Nouvelle version publiée : un clic ouvre la page de téléchargement.
    func notifyUpdate(_ u: AvailableUpdate) async {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        let c = UNMutableNotificationContent()
        c.title = "Korben Veille \(u.version) est disponible"
        c.body = "Cliquez pour ouvrir la page de téléchargement."
        c.userInfo = ["link": u.page.absoluteString]
        try? await center.add(UNNotificationRequest(identifier: "update-\(u.version)", content: c, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let link = (info["link"] as? String).flatMap(URL.init(string:)), KorbenAPI.isSafeHTTPS(link) else { return }
        let id = info["id"] as? String
        await MainActor.run {
            if let id { SharedStore.setRead(id, true) }
            VeilleModel.shared.reloadShared()
            NSWorkspace.shared.open(link)
        }
    }
}
