import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Dossier commun à l'app et au widget : ~/Library/Application Support/Korben Veille/.
/// Les deux sont dans un bac à sable ; build.sh leur donne accès à ce dossier
/// (exception « home-relative-path »). On y garde :
/// - veille.json : le dernier flux reçu (les flèches ‹ › et les marque-pages ne le retéléchargent pas) ;
/// - plus-tard.json : les articles « À lire plus tard » ;
/// - lus.json, mots-cles.json : articles lus, mots-clés surveillés ;
/// - images/ : les vignettes déjà réduites.
///
/// Concurrence : chaque fichier est écrit de façon atomique (jamais à moitié), et les
/// modifications « lire, changer, réécrire » passent par un verrou (flock) commun à l'app
/// et au widget, pour qu'aucune ne s'écrase si les deux écrivent au même moment.
enum SharedStore {
    /// Dossier personnel réel (dans le bac à sable, NSHomeDirectory() pointe vers le conteneur).
    /// KORBEN_STORE_DIR le remplace (tests).
    static let base: URL = {
        if let dir = ProcessInfo.processInfo.environment["KORBEN_STORE_DIR"] {
            let url = URL(fileURLWithPath: dir, isDirectory: true)
            try? FileManager.default.createDirectory(at: url.appendingPathComponent("images"), withIntermediateDirectories: true)
            return url
        }
        let home = getpwuid(getuid()).flatMap { String(validatingUTF8: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        let url = URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Korben Veille", isDirectory: true)
        try? FileManager.default.createDirectory(at: url.appendingPathComponent("images"), withIntermediateDirectories: true)
        return url
    }()

    /// Exécute body sous un verrou exclusif partagé entre processus (fichier .verrou).
    /// flock porte sur chaque ouverture du fichier : il protège aussi entre deux fils d'un même processus.
    @discardableResult
    static func withLock<T>(_ body: () throws -> T) rethrows -> T {
        let fd = open(base.appendingPathComponent(".verrou").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
        // Un signal peut interrompre l'attente du verrou (EINTR) : on attend de nouveau.
        if fd >= 0 { while flock(fd, LOCK_EX) == -1 && errno == EINTR {} }
        defer { if fd >= 0 { flock(fd, LOCK_UN); close(fd) } }
        return try body()
    }

    private static var veilleFile: URL { base.appendingPathComponent("veille.json") }
    private static var savedFile: URL { base.appendingPathComponent("plus-tard.json") }

    // MARK: Flux

    /// Échec d'un rafraîchissement demandé (force) : korben.info injoignable.
    /// cached = dernier flux connu, que l'appelant peut afficher en signalant l'état hors ligne.
    struct Offline: Error {
        let cached: Veille?
        let underlying: Error
    }

    /// Flux en cache s'il a moins de maxAge secondes, sinon téléchargé (et mis en cache).
    /// Le téléchargement est conditionnel : si le flux n'a pas changé (304), le cache est
    /// simplement redaté, sans retélécharger ni relire le flux.
    /// En cas d'échec réseau, le dernier flux connu est renvoyé, quel que soit son âge,
    /// sauf si force est demandé : l'erreur Offline est alors levée (avec ce flux).
    static func veille(maxAge: TimeInterval, force: Bool = false) async throws -> Veille {
        let cached = cachedVeille()
        if !force, let cached, Date().timeIntervalSince(cached.fetchedAt) < maxAge { return cached }
        do {
            let v = try await KorbenAPI.fetchVeille(previous: cached)
            save(v)
            return v
        } catch {
            if force { throw Offline(cached: cached, underlying: error) }
            if let cached { return cached }
            throw error
        }
    }

    static func cachedVeille() -> Veille? {
        guard let data = try? Data(contentsOf: veilleFile) else { return nil }
        return try? JSONDecoder().decode(Veille.self, from: data)
    }

    static func save(_ veille: Veille) {
        withLock {
            if let data = try? JSONEncoder().encode(veille) { try? data.write(to: veilleFile, options: .atomic) }
        }
        pruneImages()
    }

    // MARK: À lire plus tard

    /// Articles mis de côté, le plus récemment ajouté en premier.
    static func saved() -> [VeilleItem] {
        guard let data = try? Data(contentsOf: savedFile) else { return [] }
        return (try? JSONDecoder().decode([VeilleItem].self, from: data)) ?? []
    }

    static func savedIDs() -> Set<String> { Set(saved().map(\.id)) }

    /// À appeler sous withLock uniquement.
    private static func setSaved(_ items: [VeilleItem]) {
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: savedFile, options: .atomic) }
    }

    /// Ajoute l'article à la liste, ou l'en retire s'il y est déjà. Renvoie true s'il y est désormais.
    @discardableResult
    static func toggleSaved(_ item: VeilleItem) -> Bool {
        withLock { toggleSavedUnlocked(item) }
    }

    private static func toggleSavedUnlocked(_ item: VeilleItem) -> Bool {
        var items = saved()
        if let i = items.firstIndex(where: { $0.id == item.id }) {
            items.remove(at: i)
            setSaved(items)
            return false
        }
        items.insert(item, at: 0)
        setSaved(items)
        return true
    }

    /// Version pour le widget : retrouve l'article par son id (flux en cache ou liste existante).
    static func toggleSaved(id: String) {
        withLock {
            if let item = saved().first(where: { $0.id == id })
                ?? cachedVeille()?.articles.first(where: { $0.id == id }) {
                _ = toggleSavedUnlocked(item)
            }
        }
    }

    // MARK: Articles lus

    private static var readFile: URL { base.appendingPathComponent("lus.json") }

    static func readIDs() -> Set<String> {
        guard let data = try? Data(contentsOf: readFile) else { return [] }
        return Set((try? JSONDecoder().decode([String].self, from: data)) ?? [])
    }

    static func setRead(_ id: String, _ read: Bool) {
        withLock { setReadUnlocked(id, read) }
    }

    private static func setReadUnlocked(_ id: String, _ read: Bool) {
        // Liste ordonnée (plus récent à la fin), limitée aux 1 000 derniers.
        var ids = ((try? Data(contentsOf: readFile)).flatMap { try? JSONDecoder().decode([String].self, from: $0) }) ?? []
        ids.removeAll { $0 == id }
        if read { ids.append(id) }
        if ids.count > 1000 { ids.removeFirst(ids.count - 1000) }
        if let data = try? JSONEncoder().encode(ids) { try? data.write(to: readFile, options: .atomic) }
    }

    // MARK: Mots-clés surveillés

    private static var keywordsFile: URL { base.appendingPathComponent("mots-cles.json") }

    static func keywords() -> [String] {
        guard let data = try? Data(contentsOf: keywordsFile) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    static func setKeywords(_ words: [String]) {
        withLock {
            if let data = try? JSONEncoder().encode(words) { try? data.write(to: keywordsFile, options: .atomic) }
        }
    }

    // MARK: Vignettes

    private static var imagesDir: URL { base.appendingPathComponent("images", isDirectory: true) }

    /// Empreinte FNV-1a de l'adresse : début de nom de fichier court et stable.
    private static func imageKey(_ url: URL) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in url.absoluteString.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return String(h, radix: 16)
    }

    private static func imageFile(_ url: URL, maxPixel: Int) -> URL {
        imagesDir.appendingPathComponent("\(imageKey(url))-\(maxPixel).jpg")
    }

    static func cachedImage(_ url: URL, maxPixel: Int) -> CGImage? {
        let file = imageFile(url, maxPixel: maxPixel)
        guard let src = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    /// Écrit la vignette dans un fichier temporaire du même dossier, puis la met en place
    /// d'un coup (rename) : l'app et le widget ne lisent jamais un JPEG à moitié écrit.
    static func storeImage(_ image: CGImage, for url: URL, maxPixel: Int) {
        let file = imageFile(url, maxPixel: maxPixel)
        let tmp = imagesDir.appendingPathComponent(".\(UUID().uuidString).tmp")
        guard let dest = CGImageDestinationCreateWithURL(tmp as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        if !CGImageDestinationFinalize(dest) || rename(tmp.path, file.path) != 0 {
            try? FileManager.default.removeItem(at: tmp)
        }
    }

    /// Supprime les vignettes de plus de 3 jours (le flux n'en couvre que 2), sauf celles
    /// des articles « À lire plus tard », qui restent affichés plus longtemps.
    private static func pruneImages() {
        let keep = Set(saved().compactMap(\.imageURL).map(imageKey))
        let limit = Date().addingTimeInterval(-3 * 24 * 3600)
        let files = (try? FileManager.default.contentsOfDirectory(at: imagesDir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for f in files {
            let key = String(f.lastPathComponent.prefix { $0 != "-" })
            if keep.contains(key) { continue }
            if let d = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, d < limit {
                try? FileManager.default.removeItem(at: f)
            }
        }
    }
}
