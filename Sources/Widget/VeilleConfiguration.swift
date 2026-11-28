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

struct VeilleConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Filtrer la veille"
    static let description = IntentDescription("Choisissez la rubrique et l'auteur des articles affichés.")

    @Parameter(title: "Rubrique", default: .toutes)
    var rubrique: RubriqueFiltre

    @Parameter(title: "Auteur", default: .tous)
    var auteur: AuteurFiltre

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
