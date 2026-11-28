import AppIntents
import WidgetKit

/// Réglages du widget (clic droit sur le widget › Modifier « Veille Korben »).

enum RubriqueFiltre: String, AppEnum {
    case toutes, business, ia, cybersecurite, linux, viePrivee, jeuxVideo, hardware, windows,
         apple, autoHebergement, reseaux, multimedia, tutoriels, developpement, robots, retro

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Rubrique"
    static let caseDisplayRepresentations: [RubriqueFiltre: DisplayRepresentation] = [
        .toutes: "Toutes les rubriques",
        .business: "Business",
        .ia: "IA",
        .cybersecurite: "Cybersécurité",
        .linux: "Linux & open source",
        .viePrivee: "Vie privée",
        .jeuxVideo: "Jeux vidéo",
        .hardware: "Hardware & DIY",
        .windows: "Windows",
        .apple: "Apple & mobile",
        .autoHebergement: "Auto-hébergement",
        .reseaux: "Réseaux & Internet",
        .multimedia: "Multimédia & culture",
        .tutoriels: "Tutoriels",
        .developpement: "Développement",
        .robots: "Robots & drones",
        .retro: "Rétro-informatique",
    ]

    /// Nom de la rubrique tel que le produit RSSParser.sections (nil = toutes).
    var section: String? {
        switch self {
        case .toutes: nil
        case .business: "Business"
        case .ia: "IA"
        case .cybersecurite: "Cybersécurité"
        case .linux: "Linux & open source"
        case .viePrivee: "Vie privée"
        case .jeuxVideo: "Jeux vidéo"
        case .hardware: "Hardware & DIY"
        case .windows: "Windows"
        case .apple: "Apple & mobile"
        case .autoHebergement: "Auto-hébergement"
        case .reseaux: "Réseaux & Internet"
        case .multimedia: "Multimédia & culture"
        case .tutoriels: "Tutoriels"
        case .developpement: "Développement"
        case .robots: "Robots & drones"
        case .retro: "Rétro-informatique"
        }
    }
}

enum AuteurFiltre: String, AppEnum {
    case tous, korben, vincent

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Auteur"
    static let caseDisplayRepresentations: [AuteurFiltre: DisplayRepresentation] = [
        .tous: "Tous les auteurs",
        .korben: "Korben",
        .vincent: "Vincent Lautier",
    ]

    /// Nom de l'auteur tel que VeilleItem.authorName (nil = tous).
    var name: String? {
        switch self {
        case .tous: nil
        case .korben: "Korben"
        case .vincent: "Vincent Lautier"
        }
    }
}

enum FrequenceFiltre: String, AppEnum {
    case quinze, trente, soixante

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Actualisation"
    static let caseDisplayRepresentations: [FrequenceFiltre: DisplayRepresentation] = [
        .quinze: "Toutes les 15 minutes",
        .trente: "Toutes les 30 minutes",
        .soixante: "Toutes les heures",
    ]

    var minutes: Int {
        switch self {
        case .quinze: 15
        case .trente: 30
        case .soixante: 60
        }
    }
}

struct VeilleConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Filtrer la veille"
    static let description = IntentDescription("Choisissez la rubrique et l'auteur des articles affichés.")

    @Parameter(title: "Rubrique", default: .toutes)
    var rubrique: RubriqueFiltre

    @Parameter(title: "Auteur", default: .tous)
    var auteur: AuteurFiltre

    @Parameter(title: "Actualisation", default: .trente)
    var frequence: FrequenceFiltre

    init() {}

    /// Applique les filtres à la liste d'articles.
    func filter(_ items: [VeilleItem]) -> [VeilleItem] {
        items.filter { item in
            (rubrique.section.map { item.categories.contains($0) } ?? true) &&
            (auteur.name.map { item.authorName == $0 } ?? true)
        }
    }

    /// Titre affiché dans l'en-tête quand un filtre est actif.
    var label: String? {
        switch (rubrique.section, auteur.name) {
        case (nil, nil): nil
        case let (s?, nil): s
        case let (nil, a?): a
        case let (s?, a?): "\(s) · \(a)"
        }
    }
}

/// Bouton ↻ du widget : recharge le flux sans ouvrir l'app.
struct RafraichirVeille: AppIntent {
    static let title: LocalizedStringResource = "Rafraîchir la veille"
    static let description = IntentDescription("Recharge les derniers articles de Korben.info.")
    static let isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        // WidgetKit recharge le widget après le bouton : on lui demande d'ignorer le cache.
        WidgetState.forceRefresh = true
        WidgetState.smallIndex = 0
        return .result()
    }
}

/// Flèches ‹ › du petit widget.
struct ChangerArticle: AppIntent {
    static let title: LocalizedStringResource = "Article précédent ou suivant"
    static let isDiscoverable = false

    @Parameter(title: "Pas")
    var pas: Int

    init() {}
    init(pas: Int) { self.pas = pas }

    func perform() async throws -> some IntentResult {
        WidgetState.smallIndex += pas
        return .result()
    }
}

/// Marque-page « Lire plus tard » (la liste est partagée avec l'app).
struct BasculerLirePlusTard: AppIntent {
    static let title: LocalizedStringResource = "Lire plus tard"
    static let isDiscoverable = false

    @Parameter(title: "Article")
    var article: String

    init() {}
    init(article: String) { self.article = article }

    func perform() async throws -> some IntentResult {
        SharedStore.toggleSaved(id: article)
        return .result()
    }
}

/// État propre au widget (boutons ↻ et ‹ ›), gardé par l'extension.
enum WidgetState {
    private static let defaults = UserDefaults.standard

    /// Article affiché par le petit widget (rang dans la liste filtrée, modulo sa longueur).
    static var smallIndex: Int {
        get { defaults.integer(forKey: "smallIndex") }
        set { defaults.set(newValue, forKey: "smallIndex") }
    }

    /// Demandé par ↻ : le prochain rechargement retélécharge le flux au lieu du cache.
    static var forceRefresh: Bool {
        get { defaults.bool(forKey: "forceRefresh") }
        set { defaults.set(newValue, forKey: "forceRefresh") }
    }
}
