import AppKit
import Foundation
import SwiftUI

// MARK: - Modèle

struct VeilleItem: Identifiable, Hashable, Codable {
    var id: String
    var title: String
    var summary: String
    var link: URL
    var date: Date?
    var author: String   // « Korben ✨ », « Vincent Lautier »…
    /// Rubriques du site (« Cybersécurité », « IA »…), tirées des catégories RSS.
    var categories: [String] = []

    /// Auteur sans l'émoji décoratif (« Korben ✨ » → « Korben »).
    var authorName: String {
        author.unicodeScalars.filter { !$0.properties.isEmoji || $0.isASCII }
            .map(String.init).joined().trimmingCharacters(in: .whitespaces)
    }
}

struct Veille: Codable {
    var articles: [VeilleItem]
    var news: [VeilleItem]
    var fetchedAt: Date

    static let sample = Veille(
        articles: [
            VeilleItem(id: "1", title: "Mini-Kit - Pour faire un bilan de santé de votre Windows",
                       summary: "Un diagnostic de Windows 10 et 11 depuis un seul fichier .bat.",
                       link: URL(string: "https://korben.info/")!, date: Date().addingTimeInterval(-3600), author: "Korben ✨"),
            VeilleItem(id: "2", title: "Neuralink lance l'ultime essai de son implant avant une mise en vente",
                       summary: "La FDA autorise l'essai pivot LINK.",
                       link: URL(string: "https://korben.info/")!, date: Date().addingTimeInterval(-7200), author: "Vincent Lautier"),
            VeilleItem(id: "3", title: "Contre l'IPTV pirate, Europol vide les comptes au lieu de fermer les sites",
                       summary: "57 services neutralisés.",
                       link: URL(string: "https://korben.info/")!, date: Date().addingTimeInterval(-10800), author: "Korben ✨"),
        ],
        news: [],
        fetchedAt: Date())
}

// MARK: - Flux RSS officiel de korben.info (un seul appel, auteur inclus)

enum KorbenAPI {
    /// Flux complet : articles de Korben et brèves de Vincent Lautier (le flux /feed ne contient que les articles).
    static let feedURL = URL(string: "https://korben.info/feedfull")!

    static func fetchVeille() async throws -> Veille {
        var req = URLRequest(url: feedURL, timeoutInterval: 20)
        req.setValue("KorbenVeille/1.0 (macOS; lecteur RSS)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/rss+xml, application/xml", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw URLError(.badServerResponse) }
        let articles = RSSParser.parse(data)
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        if articles.isEmpty { throw URLError(.cannotParseResponse) }
        return Veille(articles: articles, news: [], fetchedAt: Date())
    }
}

/// Lecteur RSS 2.0 minimal : title, link, guid, pubDate, dc:creator, description.
final class RSSParser: NSObject, XMLParserDelegate {
    private var items: [VeilleItem] = []
    private var current: [String: String]?
    private var currentCategories: [String] = []
    private var text = ""

    static func parse(_ data: Data) -> [VeilleItem] {
        let delegate = RSSParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return f
    }()

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        if name == "item" { current = [:]; currentCategories = [] }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, foundCDATA block: Data) { text += String(decoding: block, as: UTF8.self) }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard current != nil else { return }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "title", "link", "guid", "pubDate", "dc:creator", "description":
            if current?[name] == nil { current?[name] = value }
        case "category":
            if !value.isEmpty { currentCategories.append(value) }
        case "item":
            if let c = current, var item = Self.makeItem(c) {
                item.categories = Self.sections(from: currentCategories)
                items.append(item)
            }
            current = nil
        default: break
        }
        text = ""
    }

    /// Le flux mélange les rubriques du site (slugs : « cybersecurite/malwares-menaces »)
    /// et des mots-clés libres (« GTA 6 »). On ne garde que les rubriques principales.
    static let sectionNames: [String: String] = [
        "actualites-business": "Business",
        "apple-mobile": "Apple & mobile",
        "auto-hébergement": "Auto-hébergement",
        "self-hosting": "Auto-hébergement",
        "cybersecurite": "Cybersécurité",
        "developpement": "Développement",
        "hardware-diy": "Hardware & DIY",
        "intelligence-artificielle": "IA",
        "jeux-video": "Jeux vidéo",
        "linux-open-source": "Linux & open source",
        "multimedia-culture": "Multimédia & culture",
        "reseaux-internet": "Réseaux & Internet",
        "risc-v": "RISC-V",
        "robots-drones-vehicules": "Robots & drones",
        "rétro-informatique": "Rétro-informatique",
        "tutoriels-guides": "Tutoriels",
        "vie-privee-anonymat": "Vie privée",
        "windows": "Windows",
    ]

    static func sections(from categories: [String]) -> [String] {
        var out: [String] = []
        for c in categories where c == c.lowercased() && !c.contains(" ") && (c.contains("-") || c.contains("/") || sectionNames[c] != nil) {
            let root = String(c.split(separator: "/").first ?? "")
            guard !root.isEmpty else { continue }
            let label = sectionNames[root] ?? root.replacingOccurrences(of: "-", with: " ").capitalized
            if !out.contains(label) { out.append(label) }
        }
        return out
    }

    private static func makeItem(_ c: [String: String]) -> VeilleItem? {
        guard let title = c["title"], !title.isEmpty else { return nil }
        // guid = adresse propre de l'article (sans les paramètres de suivi du lien RSS).
        let raw = [c["guid"], c["link"]].compactMap { $0 }.first { $0.hasPrefix("http") } ?? ""
        guard let link = URL(string: raw) else { return nil }
        return VeilleItem(id: raw,
                          title: title.decodingHTMLEntities,
                          summary: (c["description"] ?? "").strippingHTML.decodingHTMLEntities,
                          link: link,
                          date: c["pubDate"].flatMap { dateFormatter.date(from: $0) },
                          author: c["dc:creator"] ?? "Korben")
    }
}

extension String {
    var strippingHTML: String {
        replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    }

    var decodingHTMLEntities: String {
        var s = self
        let named = ["&amp;": "&", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">", "&nbsp;": " "]
        for (k, v) in named { s = s.replacingOccurrences(of: k, with: v) }
        // Entités numériques restantes (&#8217; …)
        while let r = s.range(of: "&#[0-9]+;", options: .regularExpression) {
            let num = s[r].dropFirst(2).dropLast()
            let rep = UInt32(num).flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? ""
            s.replaceSubrange(r, with: rep)
        }
        return s
    }
}

// MARK: - Style inspiré de korben.info

enum KorbenStyle {
    static let page = Color(red: 15/255, green: 23/255, blue: 42/255)       // #0f172a
    static let card = Color(red: 30/255, green: 41/255, blue: 59/255)       // #1e293b
    static let orange = Color(red: 230/255, green: 103/255, blue: 0)        // #e66700
    static let orangeDark = Color(red: 199/255, green: 81/255, blue: 0)     // #c75100
    static let title = Color(red: 241/255, green: 245/255, blue: 249/255)   // #f1f5f9
    /// Opacité du fond du widget. macOS dessine sa propre couche grise opaque sous les
    /// widgets en couleurs : une valeur < 1 laisse voir ce gris, pas le fond d'écran.
    static let widgetOpacity = 1.0
    static let meta = Color(red: 148/255, green: 163/255, blue: 184/255)    // #94a3b8

    static func relative(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "" }
        if abs(now.timeIntervalSince(date)) < 60 { return "à l'instant" }
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.unitsStyle = .short
        return f.localizedString(for: date, relativeTo: now)
    }
}

/// Le pavé orange « KORBEN », légèrement penché comme sur le site.
/// Le logo officiel de Korben (Resources/korben-logo.png, ratio 1343×400).
struct KorbenBadge: View {
    /// Hauteur du logo en points.
    var size: CGFloat = 13

    static let image: NSImage? = {
        if let url = Bundle.main.url(forResource: "korben-logo", withExtension: "png") { return NSImage(contentsOf: url) }
        // Rendu des aperçus hors bundle : chemin passé par variable d'environnement.
        if let dir = ProcessInfo.processInfo.environment["KORBEN_RES"] {
            return NSImage(contentsOfFile: dir + "/korben-logo.png")
        }
        return nil
    }()

    var body: some View {
        if let img = Self.image {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .aspectRatio(1343.0 / 400.0, contentMode: .fit)
                .frame(height: size)
        } else {
            Text("KORBEN")
                .font(.system(size: size * 0.75, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .fixedSize()
                .padding(.horizontal, size * 0.3)
                .background(KorbenStyle.orange)
        }
    }
}

/// Petit titre de section en capitales espacées, comme « L'ACTU TECH & GEEK DE KORBEN ».
struct SectionLabel: View {
    var text: String
    var size: CGFloat = 11
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: size, weight: .semibold))
            .tracking(size * 0.13)
            .foregroundStyle(KorbenStyle.meta)
    }
}
