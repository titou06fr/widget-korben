import AppKit
import Foundation
import ImageIO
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
    /// Image d'illustration de l'article (media:content du flux).
    var imageURL: URL? = nil

    /// Auteur sans l'émoji décoratif (« Korben ✨ » → « Korben »).
    var authorName: String {
        author.unicodeScalars.filter { !$0.properties.isEmoji || $0.isASCII }
            .map(String.init).joined().trimmingCharacters(in: .whitespaces)
    }
}

extension VeilleItem {
    /// Premier mot-clé surveillé présent dans le titre ou le résumé (mot entier,
    /// sans tenir compte des majuscules ni des accents : « ia » trouve « IA », pas « social »).
    func matchedKeyword(in keywords: [String]) -> String? {
        let text = (title + " " + summary).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        let range = NSRange(text.startIndex..., in: text)
        return keywords.first { kw in
            guard let regex = KeywordRegexes.regex(for: kw) else { return false }
            return regex.firstMatch(in: text, range: range) != nil
        }
    }

    /// Recherche libre dans le titre et le résumé.
    func matches(search: String) -> Bool {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        return q.split(separator: " ").allSatisfy { word in
            title.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil ||
            summary.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }
}

/// Expressions des mots-clés, compilées une seule fois (la liste est relue à chaque rendu).
enum KeywordRegexes {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: NSRegularExpression] = [:]

    static func regex(for keyword: String) -> NSRegularExpression? {
        lock.lock(); defer { lock.unlock() }
        if let r = cache[keyword] { return r }
        let k = keyword.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespaces)
        guard !k.isEmpty else { return nil }
        let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: k) + "(?![\\p{L}\\p{N}])"
        guard let r = try? NSRegularExpression(pattern: pattern) else { return nil }
        if cache.count > 100 { cache.removeAll() }
        cache[keyword] = r
        return r
    }
}

/// Étiquette orange « ★ Raspberry » : article qui contient un mot-clé surveillé.
struct KeywordTag: View {
    var text: String
    var size: CGFloat = 10
    var body: some View {
        HStack(spacing: size * 0.25) {
            Image(systemName: "star.fill").font(.system(size: size * 0.8, weight: .bold))
            Text(text)
        }
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, size * 0.55)
            .padding(.vertical, size * 0.15)
            .background(KorbenStyle.orange, in: Capsule())
    }
}

struct Veille: Codable {
    var articles: [VeilleItem]
    var fetchedAt: Date
    /// En-tête Last-Modified du flux reçu, renvoyé tel quel dans If-Modified-Since au
    /// téléchargement suivant : si rien n'a changé, le site répond 304 en quelques octets.
    /// Facultatif : les caches écrits par les versions précédentes se relisent sans lui.
    var lastModified: String? = nil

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
        fetchedAt: Date())
}

// MARK: - Flux RSS officiel de korben.info (un seul appel, auteur inclus)

enum KorbenAPI {
    /// Flux complet : articles de Korben et brèves de Vincent Lautier (le flux /feed ne contient que les articles).
    static let feedURL = URL(string: "https://korben.info/feedfull")!

    /// Limites de taille : le widget dispose de peu de mémoire (une trentaine de Mo) ;
    /// une réponse anormale ne doit pas le faire planter. Le flux pèse ~500 Ko, les images ≤ 3 Mo.
    static let maxFeedBytes = 8 * 1024 * 1024
    static let maxImageBytes = 10 * 1024 * 1024
    /// Au-delà, une image est ignorée (protection contre les images « bombes » de décompression).
    static let maxImagePixels = 40_000_000

    /// Session sans cookies ni cache disque, qui refuse toute redirection hors https.
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config, delegate: HTTPSOnlyRedirects(), delegateQueue: nil)
    }()

    /// N'accepte que les adresses https avec un nom d'hôte.
    static func isSafeHTTPS(_ url: URL?) -> Bool {
        guard let url, url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty else { return false }
        return true
    }

    /// User-Agent honnête, à la version de l'app (« dev » hors bundle, pour les tests).
    static let userAgent: String = {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        return "KorbenVeille/\(v) (macOS; lecteur RSS)"
    }()

    /// Télécharge au plus maxBytes octets (https uniquement, code 200 exigé).
    /// Les données arrivent par blocs (LimitedDownload) ; la requête est annulée dès que la
    /// limite est dépassée.
    static func download(_ url: URL, maxBytes: Int, accept: String, timeout: TimeInterval) async throws -> Data {
        try await downloadWithResponse(url, maxBytes: maxBytes, accept: accept, timeout: timeout).data
    }

    /// Comme download, avec la réponse HTTP (en-têtes). ifModifiedSince : date renvoyée par
    /// le serveur au téléchargement précédent ; une réponse 304 est alors acceptée (données vides).
    static func downloadWithResponse(_ url: URL, maxBytes: Int, accept: String, timeout: TimeInterval,
                                     ifModifiedSince: String? = nil) async throws -> (data: Data, response: HTTPURLResponse?) {
        guard isSafeHTTPS(url) else { throw URLError(.unsupportedURL) }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(accept, forHTTPHeaderField: "Accept")
        if let ifModifiedSince { req.setValue(ifModifiedSince, forHTTPHeaderField: "If-Modified-Since") }
        let task = session.dataTask(with: req)
        let receiver = LimitedDownload(maxBytes: maxBytes, allowNotModified: ifModifiedSince != nil)
        task.delegate = receiver
        let data = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                receiver.attach(continuation, task: task)
            }
        } onCancel: {
            task.cancel()
        }
        return (data, receiver.response)
    }

    /// Une date HTTP tient en une trentaine de caractères : une valeur plus longue ou
    /// contenant un retour à la ligne est ignorée (elle ne sera pas renvoyée au serveur).
    static func validLastModified(_ value: String?) -> String? {
        guard let value, !value.isEmpty, value.count <= 64,
              value.allSatisfy({ $0.isASCII && !$0.isNewline }) else { return nil }
        return value
    }

    enum FeedResult {
        case modified(Veille)
        case notModified
    }

    /// Télécharge le flux. Avec previous (dernier flux reçu, avec sa date Last-Modified),
    /// la requête est conditionnelle : si le flux n'a pas changé, le site répond 304.
    static func fetchFeed(previous: Veille? = nil) async throws -> FeedResult {
        let since = previous.flatMap { $0.articles.isEmpty ? nil : validLastModified($0.lastModified) }
        let (data, response) = try await downloadWithResponse(feedURL, maxBytes: maxFeedBytes,
                                                              accept: "application/rss+xml, application/xml",
                                                              timeout: 20, ifModifiedSince: since)
        if response?.statusCode == 304 { return .notModified }
        let articles = RSSParser.parse(data)
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        if articles.isEmpty { throw URLError(.cannotParseResponse) }
        let lastModified = validLastModified(response?.value(forHTTPHeaderField: "Last-Modified"))
        return .modified(Veille(articles: articles, fetchedAt: Date(), lastModified: lastModified))
    }

    /// Flux à jour : celui reçu, ou previous (daté de maintenant) si le site répond 304.
    static func fetchVeille(previous: Veille? = nil) async throws -> Veille {
        switch try await fetchFeed(previous: previous) {
        case .modified(let v):
            return v
        case .notModified:
            guard var v = previous else { throw URLError(.badServerResponse) }
            v.fetchedAt = Date()
            return v
        }
    }

    /// Télécharge une image et la réduit (maxPixel = plus grand côté, en pixels).
    /// Les images du site pèsent jusqu'à 2 Mo : ImageIO les réduit sans les décoder en entier.
    static func thumbnail(_ url: URL, maxPixel: Int) async -> CGImage? {
        guard isSafeHTTPS(url) else { return nil }
        if let img = SharedStore.cachedImage(url, maxPixel: maxPixel) { return img }
        guard let data = try? await download(url, maxBytes: maxImageBytes, accept: "image/*", timeout: 10),
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w * h <= maxImagePixels else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        SharedStore.storeImage(img, for: url, maxPixel: maxPixel)
        return img
    }

    /// Version « estompée » d'une image, comme le logo monochrome : blanc pur dont l'opacité suit
    /// la luminosité. Quand macOS estompe les widgets, une image opaque devient un bloc gris uni ;
    /// celle-ci garde ses formes.
    static func monochrome(_ image: CGImage) -> CGImage? {
        let w = image.width, h = image.height
        guard let gray = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let out = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        gray.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let gData = gray.data, let oData = out.data else { return nil }
        let g = gData.bindMemory(to: UInt8.self, capacity: gray.bytesPerRow * h)
        let o = oData.bindMemory(to: UInt8.self, capacity: out.bytesPerRow * h)
        for y in 0..<h {
            for x in 0..<w {
                // Opacité de 10 % (noir) à 85 % (blanc) ; blanc prémultiplié : R = G = B = A.
                let a = UInt8(25 + Int(g[y * gray.bytesPerRow + x]) * 192 / 255)
                let i = y * out.bytesPerRow + x * 4
                o[i] = a; o[i + 1] = a; o[i + 2] = a; o[i + 3] = a
            }
        }
        return out.makeImage()
    }

    /// Vignettes des articles donnés, téléchargées en parallèle (clé : id de l'article).
    static func thumbnails(for items: [VeilleItem], maxPixel: Int) async -> [String: CGImage] {
        await withTaskGroup(of: (String, CGImage?).self) { group in
            for item in items {
                guard let url = item.imageURL else { continue }
                group.addTask { (item.id, await thumbnail(url, maxPixel: maxPixel)) }
            }
            var out: [String: CGImage] = [:]
            for await (id, img) in group { if let img { out[id] = img } }
            return out
        }
    }
}

/// Redirections : uniquement vers une adresse https (pas de repli vers http ni d'autre schéma).
class HTTPSOnlyRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        KorbenAPI.isSafeHTTPS(request.url) ? request : nil
    }
}

/// Réception d'un téléchargement par blocs, plafonnée à maxBytes.
/// Délégué propre à la tâche : il hérite du refus des redirections hors https.
/// URLSession appelle ces méthodes l'une après l'autre (file de délégué série).
/// La fin de la requête peut toutefois précéder attach (annulation précoce) : continuation et
/// résultat sont donc protégés par un verrou, et la continuation n'est reprise qu'une fois.
final class LimitedDownload: HTTPSOnlyRedirects, URLSessionDataDelegate, @unchecked Sendable {
    private let maxBytes: Int
    /// 304 accepté seulement si la requête était conditionnelle (If-Modified-Since).
    private let allowNotModified: Bool
    private var _response: HTTPURLResponse?
    /// Réponse HTTP reçue (en-têtes, code), lisible une fois le téléchargement terminé.
    var response: HTTPURLResponse? { lock.lock(); defer { lock.unlock() }; return _response }
    private var data = Data()
    private var failure: Error?
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data, Error>?
    private var result: Result<Data, Error>?

    /// Branche la continuation et lance la requête ; si la requête est déjà terminée
    /// (annulée avant d'avoir démarré), la continuation est reprise aussitôt.
    func attach(_ continuation: CheckedContinuation<Data, Error>, task: URLSessionDataTask) {
        lock.lock()
        if let result {
            self.result = nil
            lock.unlock()
            continuation.resume(with: result)
            return
        }
        self.continuation = continuation
        lock.unlock()
        task.resume()
    }

    init(maxBytes: Int, allowNotModified: Bool = false) {
        self.maxBytes = maxBytes
        self.allowNotModified = allowNotModified
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200 || (http.statusCode == 304 && allowNotModified) else {
            failure = URLError(.badServerResponse); completionHandler(.cancel); return
        }
        lock.lock(); _response = http; lock.unlock()
        if http.expectedContentLength > Int64(maxBytes) {
            failure = URLError(.dataLengthExceedsMaximum); completionHandler(.cancel); return
        }
        data.reserveCapacity(min(max(Int(http.expectedContentLength), 0), maxBytes))
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        guard failure == nil else { return }
        data.append(chunk)
        if data.count > maxBytes {
            failure = URLError(.dataLengthExceedsMaximum)
            data = Data()
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let outcome: Result<Data, Error> = (failure ?? error).map { .failure($0) } ?? .success(data)
        lock.lock()
        guard let c = continuation else {
            if result == nil { result = outcome }   // attach la reprendra
            lock.unlock()
            return
        }
        continuation = nil
        lock.unlock()
        c.resume(with: outcome)
    }
}

/// Lecteur RSS 2.0 minimal : title, link, guid, pubDate, dc:creator, description.
final class RSSParser: NSObject, XMLParserDelegate {
    private var items: [VeilleItem] = []
    private var current: [String: String]?
    private var currentCategories: [String] = []
    private var text = ""
    /// Un formateur par lecture : DateFormatter n'est pas fait pour être partagé entre fils.
    private let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return f
    }()

    static func parse(_ data: Data) -> [VeilleItem] {
        let delegate = RSSParser()
        let parser = XMLParser(data: data)
        // Pas d'entités ni de DTD externes (XXE) : le flux ne doit rien charger d'autre.
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        if name == "item" { current = [:]; currentCategories = [] }
        // Image : l'aperçu léger (mobile:cover) si présent, sinon la première image media:content.
        // Seules les adresses https sont retenues (une image http ne doit pas masquer la suivante).
        if current != nil, name == "mobile:cover", let preview = attributes["preview"],
           KorbenAPI.isSafeHTTPS(URL(string: preview)) { current?["preview"] = preview }
        if current != nil, name == "media:content", attributes["medium"] == "image" || (attributes["type"] ?? "").hasPrefix("image/"),
           current?["image"] == nil, let url = attributes["url"], KorbenAPI.isSafeHTTPS(URL(string: url)) { current?["image"] = url }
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
            if let c = current, var item = Self.makeItem(c, dates: dateFormatter) {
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

    private static func makeItem(_ c: [String: String], dates: DateFormatter) -> VeilleItem? {
        guard let title = c["title"], !title.isEmpty else { return nil }
        // guid = adresse propre de l'article (sans les paramètres de suivi du lien RSS).
        // Seuls les liens https sont gardés : ils sont ouverts par l'app (NSWorkspace).
        guard let raw = [c["guid"], c["link"]].compactMap({ $0 }).first(where: { KorbenAPI.isSafeHTTPS(URL(string: $0)) }),
              let link = URL(string: raw) else { return nil }
        return VeilleItem(id: raw,
                          title: title.decodingHTMLEntities,
                          summary: (c["description"] ?? "").strippingHTML.decodingHTMLEntities,
                          link: link,
                          date: c["pubDate"].flatMap { dates.date(from: $0) },
                          author: c["dc:creator"] ?? "Korben",
                          imageURL: [c["preview"], c["image"]].compactMap { $0.flatMap(URL.init(string:)) }
                              .first(where: KorbenAPI.isSafeHTTPS))
    }
}

extension String {
    var strippingHTML: String {
        // Une balise devient un espace (« a<br>b » → « a b »), puis les espaces sont regroupés.
        replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Décode les entités HTML en une seule passe (« &amp;#60; » reste « &#60; », pas « < »).
    /// Gère les entités nommées courantes et numériques (&#8217; et &#x2019;) ;
    /// les codes invalides (0, substituts, hors Unicode) sont supprimés.
    var decodingHTMLEntities: String {
        guard contains("&") else { return self }
        let named: [String: String] = ["amp": "&", "quot": "\"", "apos": "'", "lt": "<", "gt": ">", "nbsp": " ",
                                       "hellip": "…", "laquo": "«", "raquo": "»", "rsquo": "’", "lsquo": "‘",
                                       "ldquo": "“", "rdquo": "”", "ndash": "–", "mdash": "—", "euro": "€"]
        var out = ""
        out.reserveCapacity(count)
        var i = startIndex
        while i < endIndex {
            guard self[i] == "&", let semi = self[i...].prefix(12).firstIndex(of: ";") else {
                out.append(self[i]); i = index(after: i); continue
            }
            let body = self[index(after: i)..<semi]
            var rep: String?
            if body.hasPrefix("#x") || body.hasPrefix("#X") {
                rep = UInt32(body.dropFirst(2), radix: 16).map(Self.scalarString)
            } else if body.hasPrefix("#") {
                rep = UInt32(body.dropFirst()).map(Self.scalarString)
            } else {
                rep = named[String(body)]
            }
            if let rep { out += rep; i = index(after: semi) }
            else { out.append("&"); i = index(after: i) }
        }
        return out
    }

    private static func scalarString(_ code: UInt32) -> String {
        guard code != 0, let s = Unicode.Scalar(code) else { return "" }
        return String(Character(s))
    }
}

/// Cache des vignettes de l'app (chaque image n'est téléchargée qu'une fois).
actor ThumbnailCache {
    static let shared = ThumbnailCache()
    /// Borné : l'app reste ouverte des jours dans la barre des menus. NSCache libère aussi
    /// la mémoire de lui-même quand le système en manque.
    private let images: NSCache<NSURL, CGImage> = {
        let c = NSCache<NSURL, CGImage>()
        c.countLimit = 150
        c.totalCostLimit = 48 * 1024 * 1024   // octets décodés
        return c
    }()
    private var pending: [URL: Task<CGImage?, Never>] = [:]

    func image(_ url: URL, maxPixel: Int = 400) async -> CGImage? {
        if let img = images.object(forKey: url as NSURL) { return img }
        if let task = pending[url] { return await task.value }
        let task = Task { await KorbenAPI.thumbnail(url, maxPixel: maxPixel) }
        pending[url] = task
        let img = await task.value
        pending[url] = nil
        if let img { images.setObject(img, forKey: url as NSURL, cost: img.bytesPerRow * img.height) }
        return img
    }
}

// MARK: - Style inspiré de korben.info

enum KorbenStyle {
    static let page = Color(red: 15/255, green: 23/255, blue: 42/255)       // #0f172a
    static let card = Color(red: 30/255, green: 41/255, blue: 59/255)       // #1e293b
    static let orange = Color(red: 230/255, green: 103/255, blue: 0)        // #e66700
    static let orangeDark = Color(red: 199/255, green: 81/255, blue: 0)     // #c75100
    /// Titres des articles qui contiennent un mot-clé surveillé (widget).
    static let orangeLight = Color(red: 1, green: 0.72, blue: 0.45)        // #ffb873
    static let title = Color(red: 241/255, green: 245/255, blue: 249/255)   // #f1f5f9
    /// Opacité du fond du widget. macOS dessine sa propre couche grise opaque sous les
    /// widgets en couleurs : une valeur < 1 laisse voir ce gris, pas le fond d'écran.
    static let widgetOpacity = 1.0
    static let meta = Color(red: 148/255, green: 163/255, blue: 184/255)    // #94a3b8

    /// Couleur propre à chaque rubrique (étiquettes de l'app et du widget).
    static func color(forSection s: String) -> Color {
        switch s {
        case "IA": Color(red: 0.69, green: 0.58, blue: 1.00)
        case "Cybersécurité": Color(red: 0.98, green: 0.45, blue: 0.45)
        case "Linux & open source": Color(red: 0.30, green: 0.87, blue: 0.50)
        case "Vie privée": Color(red: 0.18, green: 0.83, blue: 0.75)
        case "Jeux vidéo": Color(red: 0.96, green: 0.45, blue: 0.71)
        case "Hardware & DIY", "RISC-V": Color(red: 0.98, green: 0.78, blue: 0.20)
        case "Windows": Color(red: 0.38, green: 0.65, blue: 0.98)
        case "Apple & mobile": Color(red: 0.82, green: 0.85, blue: 0.90)
        case "Business": Color(red: 0.64, green: 0.90, blue: 0.21)
        case "Auto-hébergement": Color(red: 0.13, green: 0.83, blue: 0.93)
        case "Réseaux & Internet": Color(red: 0.51, green: 0.55, blue: 0.97)
        case "Multimédia & culture": Color(red: 0.91, green: 0.47, blue: 0.98)
        case "Tutoriels": Color(red: 0.99, green: 0.83, blue: 0.55)
        case "Développement": Color(red: 0.22, green: 0.74, blue: 0.97)
        case "Robots & drones": Color(red: 0.62, green: 0.69, blue: 0.78)
        case "Rétro-informatique": Color(red: 0.96, green: 0.62, blue: 0.20)
        default: meta
        }
    }

    static func relative(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "" }
        if abs(now.timeIntervalSince(date)) < 60 { return "à l'instant" }
        relativeLock.lock(); defer { relativeLock.unlock() }
        return relativeFormatter.localizedString(for: date, relativeTo: now)
    }

    /// Le formateur est partagé : son accès est protégé (app, widget et tests sur plusieurs fils).
    private static let relativeLock = NSLock()
    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.unitsStyle = .short
        return f
    }()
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

/// Étiquette colorée d'une rubrique (« IA », « Cybersécurité »…).
struct SectionTag: View {
    var text: String
    var size: CGFloat = 10
    var body: some View {
        let c = KorbenStyle.color(forSection: text)
        Text(text)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(c)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, size * 0.55)
            .padding(.vertical, size * 0.15)
            .background(c.opacity(0.16), in: Capsule())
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
