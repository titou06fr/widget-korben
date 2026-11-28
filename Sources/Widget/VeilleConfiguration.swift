import AppIntents
import WidgetKit

/// Réglages du widget (clic droit sur le widget › Modifier « Veille Korben »).

// Rubriques et auteurs : listes construites à partir du flux en cache (SharedStore), pour
// suivre le site sans recompiler (nouvel auteur, nouvelle rubrique).

enum VeilleChoix {
    static let toutes = "Toutes les rubriques"
    static let tous = "Tous les auteurs"

    /// Anciennes valeurs (version 1.1 : choix figés) → libellés actuels, pour les widgets déjà réglés.
    static let anciennesRubriques: [String: String] = [
        "toutes": toutes, "business": "Business", "ia": "IA", "cybersecurite": "Cybersécurité",
        "linux": "Linux & open source", "viePrivee": "Vie privée", "jeuxVideo": "Jeux vidéo",
        "hardware": "Hardware & DIY", "windows": "Windows", "apple": "Apple & mobile",
        "autoHebergement": "Auto-hébergement", "reseaux": "Réseaux & Internet",
        "multimedia": "Multimédia & culture", "tutoriels": "Tutoriels", "developpement": "Développement",
        "robots": "Robots & drones", "retro": "Rétro-informatique",
    ]
    static let anciensAuteurs: [String: String] = ["tous": tous, "korben": "Korben", "vincent": "Vincent Lautier"]

    /// Rubrique choisie (nil = toutes).
    static func section(_ value: String) -> String? {
        let v = anciennesRubriques[value] ?? value
        return v == toutes || v.isEmpty ? nil : v
    }

    /// Auteur choisi (nil = tous).
    static func author(_ value: String) -> String? {
        let v = anciensAuteurs[value] ?? value
        return v == tous || v.isEmpty ? nil : v
    }
}

/// Choix « Rubrique » du widget. id = libellé de la rubrique (ou VeilleChoix.toutes).
struct RubriqueEntity: AppEntity {
    let id: String
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Rubrique"
    static let defaultQuery = RubriqueQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(id)") }
}

struct RubriqueQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [RubriqueEntity] {
        // Les anciennes valeurs (« ia », « toutes »…) redeviennent des libellés.
        identifiers.map { RubriqueEntity(id: VeilleChoix.anciennesRubriques[$0] ?? $0) }
    }
    func suggestedEntities() async throws -> [RubriqueEntity] {
        // Rubriques du flux reçu + rubriques connues du site (même absentes des deux derniers jours).
        let fromFeed = SharedStore.cachedVeille()?.articles.flatMap(\.categories) ?? []
        let all = Set(fromFeed).union(RSSParser.sectionNames.values)
        return ([VeilleChoix.toutes] + all.sorted { $0.localizedCompare($1) == .orderedAscending })
            .map(RubriqueEntity.init)
    }
    func defaultResult() async -> RubriqueEntity? { RubriqueEntity(id: VeilleChoix.toutes) }
}

/// Choix « Auteur » du widget. id = nom de l'auteur (ou VeilleChoix.tous).
struct AuteurEntity: AppEntity {
    let id: String
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Auteur"
    static let defaultQuery = AuteurQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(id)") }
}

struct AuteurQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [AuteurEntity] {
        identifiers.map { AuteurEntity(id: VeilleChoix.anciensAuteurs[$0] ?? $0) }
    }
    func suggestedEntities() async throws -> [AuteurEntity] {
        // Auteurs du flux, du plus prolifique au moins prolifique.
        let items = SharedStore.cachedVeille()?.articles ?? []
        var counts = Dictionary(grouping: items, by: \.authorName).mapValues(\.count)
        for known in ["Korben", "Vincent Lautier"] where counts[known] == nil { counts[known] = 0 }
        let names = counts.keys.filter { !$0.isEmpty }
            .sorted { counts[$0]! != counts[$1]! ? counts[$0]! > counts[$1]! : $0 < $1 }
        return ([VeilleChoix.tous] + names).map(AuteurEntity.init)
    }
    func defaultResult() async -> AuteurEntity? { AuteurEntity(id: VeilleChoix.tous) }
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

    @Parameter(title: "Rubrique")
    var rubrique: RubriqueEntity?

    @Parameter(title: "Auteur")
    var auteur: AuteurEntity?

    @Parameter(title: "Actualisation", default: .trente)
    var frequence: FrequenceFiltre

    init() {}

    /// Applique les filtres à la liste d'articles.
    func filter(_ items: [VeilleItem]) -> [VeilleItem] {
        items.filter { item in
            (VeilleChoix.section(rubrique?.id ?? "").map { item.categories.contains($0) } ?? true) &&
            (VeilleChoix.author(auteur?.id ?? "").map { item.authorName == $0 } ?? true)
        }
    }

    /// Titre affiché dans l'en-tête quand un filtre est actif.
    var label: String? {
        switch (VeilleChoix.section(rubrique?.id ?? ""), VeilleChoix.author(auteur?.id ?? "")) {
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
