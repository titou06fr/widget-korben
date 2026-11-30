// Tests du code partagé (flux RSS, sécurité, mots-clés, stockage commun).
// Lancement : ./test.sh            (hors ligne)
//             ./test.sh --reseau   (ajoute les tests qui contactent korben.info et httpbin.org)
import AppKit
import Foundation

@main
struct RunTests {
    nonisolated(unsafe) static var failures = 0
    nonisolated(unsafe) static var count = 0

    static func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") {
        count += 1
        if ok() { print("  ✓ \(name)") } else { failures += 1; print("  ✗ \(name) \(detail())") }
    }

    static func section(_ title: String) { print("\n\(title)") }

    static func main() async {
        let args = CommandLine.arguments
        let fixtures = URL(fileURLWithPath: args.count > 1 && !args[1].hasPrefix("--") ? args[1] : "Tests/Fixtures")

        // Le stockage partagé écrit dans un dossier temporaire, jamais dans le vrai dossier de l'app.
        guard ProcessInfo.processInfo.environment["KORBEN_STORE_DIR"] != nil else {
            print("KORBEN_STORE_DIR doit pointer vers un dossier temporaire (voir test.sh)."); exit(2)
        }

        entities()
        urls()
        parsing(fixtures)
        keywords()
        search()
        store()
        monochrome()
        updates()
        await cancellation()
        if args.contains("--reseau") { await network() }

        print("\n\(count - failures)/\(count) tests réussis")
        exit(failures == 0 ? 0 : 1)
    }

    // MARK: Entités HTML

    static func entities() {
        section("Entités HTML")
        check("nommées", "Tom &amp; Jerry &lt;3 &quot;ok&quot;".decodingHTMLEntities == "Tom & Jerry <3 \"ok\"")
        check("décimales", "l&#8217;IA".decodingHTMLEntities == "l’IA")
        check("hexadécimales", "l&#x2019;IA".decodingHTMLEntities == "l’IA")
        check("une seule passe", "&amp;#60;script&amp;#62;".decodingHTMLEntities == "&#60;script&#62;")
        check("codes invalides supprimés", "a&#0;b&#x110000;c&#xD800;d".decodingHTMLEntities == "abcd")
        check("& isolé conservé", "Tom & Jerry &inconnue; &#zz;".decodingHTMLEntities == "Tom & Jerry &inconnue; &#zz;")
        check("& en fin de texte", "fin &".decodingHTMLEntities == "fin &")
        check("balises retirées", "<p>Un <b>test</b></p>".strippingHTML == "Un test")
        check("balises → espace, sans mots collés", "Un<br>deux</p><p>trois".strippingHTML == "Un deux trois")
    }

    // MARK: Adresses

    static func urls() {
        section("Adresses (https uniquement)")
        check("https accepté", KorbenAPI.isSafeHTTPS(URL(string: "https://korben.info/x")))
        check("HTTPS majuscules accepté", KorbenAPI.isSafeHTTPS(URL(string: "HTTPS://korben.info/x")))
        for bad in ["http://korben.info/x", "http-autre://x", "file:///etc/passwd", "javascript:alert(1)", "https:///sans-hote", "ftp://korben.info"] {
            check("refusé : \(bad)", !KorbenAPI.isSafeHTTPS(URL(string: bad)))
        }
    }

    // MARK: Lecture du flux

    static func parsing(_ fixtures: URL) {
        section("Lecture du flux (Tests/Fixtures/flux-exemple.xml)")
        guard let data = try? Data(contentsOf: fixtures.appendingPathComponent("flux-exemple.xml")) else {
            check("fichier d'exemple lisible", false, fixtures.path); return
        }
        let items = RSSParser.parse(data)
        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        check("liens non https rejetés", items.allSatisfy { $0.link.scheme == "https" }, "\(items.map(\.link))")
        check("articles piégés ignorés", byID["http://korben.info/en-clair"] == nil && !items.contains { $0.title == "Lien piégé" })
        check("article sans titre ignoré", byID["https://korben.info/sans-titre"] == nil)
        check("entité externe (XXE) jamais résolue", !items.contains { $0.title.contains("root:") })

        if let a = byID["https://korben.info/raspberry-ia-salon"] {
            check("titre décodé", a.title == "Un Raspberry Pi qui pilote l’IA du salon & de la cuisine", a.title)
            check("résumé sans HTML", a.summary == "Un petit montage pour l’électronique.", a.summary)
            check("lien = guid (sans paramètres de suivi)", a.link.absoluteString == "https://korben.info/raspberry-ia-salon")
            check("rubriques du site, sans mots-clés libres", a.categories == ["Hardware & DIY", "IA"], "\(a.categories)")
            check("image http ignorée au profit de l'image https", a.imageURL?.absoluteString == "https://korben.info/raspberry-ia-salon/img.jpg",
                  a.imageURL?.absoluteString ?? "nil")
            check("auteur sans émoji", a.authorName == "Korben", a.authorName)
            check("date lue", a.date != nil)
        } else { check("article Raspberry présent", false) }

        if let b = byID["https://korben.info/reseaux-sociaux-regulation"] {
            check("aperçu léger (mobile:cover) préféré", b.imageURL?.absoluteString == "https://korben.info/x/cover-preview.webp")
            check("rubriques Business et Réseaux", b.categories == ["Business", "Réseaux & Internet"], "\(b.categories)")
        } else { check("article Réseaux présent", false) }

        if let c = byID["https://korben.info/linux-vieux-mac"] {
            // XML (&amp;amp; → &amp;) puis HTML (&amp; → &) : un seul niveau de décodage chacun.
            check("un seul décodage HTML après le XML", c.title == "Linux sur un vieux Mac &#60;b&#62;", c.title)
            check("nouvel auteur gardé tel quel", c.authorName == "Une Nouvelle Plume")
            check("sans image", c.imageURL == nil)
        } else { check("article Linux présent", false) }

        check("flux vide ou illisible → aucun article", RSSParser.parse(Data("<html>pas du rss".utf8)).isEmpty)
    }

    // MARK: Mots-clés

    static func keywords() {
        section("Mots-clés surveillés")
        let item = VeilleItem(id: "k", title: "Une IA note l'amabilité des employés", summary: "Le réseau social et la sécurité de Linux.",
                              link: URL(string: "https://korben.info/k")!, date: nil, author: "Korben")
        check("mot entier trouvé (IA)", item.matchedKeyword(in: ["IA"]) == "IA")
        check("insensible à la casse (ia)", item.matchedKeyword(in: ["ia"]) == "ia")
        check("pas dans un autre mot (« social » ≠ IA)", VeilleItem(id: "s", title: "Réseau social", summary: "",
              link: URL(string: "https://korben.info/s")!, date: nil, author: "").matchedKeyword(in: ["IA"]) == nil)
        check("insensible aux accents (securite → sécurité)", item.matchedKeyword(in: ["securite"]) == "securite")
        check("accent dans le mot-clé (amabilité)", item.matchedKeyword(in: ["AMABILITE"]) == "AMABILITE")
        check("cherche aussi dans le résumé (Linux)", item.matchedKeyword(in: ["linux"]) == "linux")
        check("premier mot-clé trouvé renvoyé", item.matchedKeyword(in: ["Raspberry", "Linux", "IA"]) == "Linux")
        check("mot-clé vide ignoré", item.matchedKeyword(in: ["  "]) == nil)
        check("caractères spéciaux sans effet regex (C++)", VeilleItem(id: "c", title: "Apprendre le C++", summary: "",
              link: URL(string: "https://korben.info/c")!, date: nil, author: "").matchedKeyword(in: ["C++"]) == "C++")
        check("mot composé (open source)", item.matchedKeyword(in: ["open source"]) == nil)
    }

    // MARK: Recherche

    static func search() {
        section("Recherche")
        let item = VeilleItem(id: "r", title: "Faux GTA 6 sur PC", summary: "Un voleur de données sur GitHub.",
                              link: URL(string: "https://korben.info/r")!, date: nil, author: "Korben")
        check("titre", item.matches(search: "gta"))
        check("résumé, sans accents", item.matches(search: "donnees"))
        check("plusieurs mots (tous requis)", item.matches(search: "GTA github") && !item.matches(search: "GTA linux"))
        check("recherche vide = tout", item.matches(search: "  "))
    }

    // MARK: Stockage partagé

    static func store() {
        section("Stockage partagé (dossier temporaire)")
        func item(_ i: Int) -> VeilleItem {
            VeilleItem(id: "https://korben.info/\(i)", title: "Article \(i)", summary: "", link: URL(string: "https://korben.info/\(i)")!,
                       date: nil, author: "Korben")
        }
        try? FileManager.default.removeItem(at: SharedStore.base.appendingPathComponent("plus-tard.json"))
        check("ajout puis retrait", SharedStore.toggleSaved(item(1)) && SharedStore.savedIDs() == ["https://korben.info/1"]
              && !SharedStore.toggleSaved(item(1)) && SharedStore.saved().isEmpty)

        // 200 ajouts simultanés (fils parallèles) : sans verrou, une partie serait perdue.
        DispatchQueue.concurrentPerform(iterations: 200) { i in SharedStore.toggleSaved(item(i)) }
        check("200 marque-pages simultanés, aucun perdu", SharedStore.saved().count == 200, "\(SharedStore.saved().count)")
        DispatchQueue.concurrentPerform(iterations: 200) { i in SharedStore.setRead("https://korben.info/\(i)", true) }
        check("200 « lus » simultanés, aucun perdu", SharedStore.readIDs().count == 200, "\(SharedStore.readIDs().count)")
        SharedStore.setRead("https://korben.info/0", false)
        check("marquer comme non lu", !SharedStore.readIDs().contains("https://korben.info/0"))

        let v = Veille(articles: [item(1), item(500)], fetchedAt: Date())
        SharedStore.save(v)
        check("flux en cache relu à l'identique", SharedStore.cachedVeille()?.articles.map(\.id) == v.articles.map(\.id))
        SharedStore.toggleSaved(id: "https://korben.info/500")
        check("marque-page par id (widget) depuis le cache", SharedStore.savedIDs().contains("https://korben.info/500"))

        SharedStore.setKeywords(["Linux", "IA"])
        check("mots-clés relus", SharedStore.keywords() == ["Linux", "IA"])

        // Requête conditionnelle (If-Modified-Since).
        let ancien = #"{"articles":[],"fetchedAt":0}"#.data(using: .utf8)!
        check("cache d'une version précédente relu (sans Last-Modified)",
              (try? JSONDecoder().decode(Veille.self, from: ancien)).map { $0.lastModified == nil } == true)
        var daté = v
        daté.lastModified = "Sun, 29 Nov 2026 08:19:23 GMT"
        SharedStore.save(daté)
        check("Last-Modified gardé dans le cache", SharedStore.cachedVeille()?.lastModified == daté.lastModified)
        check("Last-Modified valide accepté", KorbenAPI.validLastModified(daté.lastModified) == daté.lastModified)
        check("Last-Modified anormal ignoré", KorbenAPI.validLastModified("a\r\nX-Pirate: 1") == nil
              && KorbenAPI.validLastModified(String(repeating: "a", count: 200)) == nil
              && KorbenAPI.validLastModified("") == nil && KorbenAPI.validLastModified(nil) == nil)
    }

    // MARK: Vignettes estompées

    static func monochrome() {
        section("Vignette estompée")
        let ctx = CGContext(data: nil, width: 4, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 2, y: 0, width: 2, height: 2))
        guard let mono = KorbenAPI.monochrome(ctx.makeImage()!), let data = mono.dataProvider?.data,
              let p = CFDataGetBytePtr(data) else { check("image produite", false); return }
        let alphaDark = p[3], alphaLight = p[3 * 4 + 3]   // pixels 0 (noir) et 3 (blanc) de la 1re ligne
        check("même taille", mono.width == 4 && mono.height == 2)
        check("blanc pur translucide (R = G = B = A)", p[0] == p[3] && p[1] == p[3] && p[2] == p[3])
        check("l'opacité suit la luminosité", alphaLight > alphaDark && alphaDark > 0, "\(alphaDark) / \(alphaLight)")
    }

    // MARK: Annulation précoce

    /// Tâche annulée avant même le début du téléchargement : download doit rendre la main
    /// (sans réseau : la requête est annulée avant d'être lancée), jamais rester bloquée.
    static func cancellation() async {
        section("Annulation")
        let start = Date()
        let task = Task { () -> Bool in
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try await KorbenAPI.download(KorbenAPI.feedURL, maxBytes: 1000, accept: "*/*", timeout: 20)
                return false
            } catch { return true }
        }
        let watchdog = Task { try? await Task.sleep(for: .seconds(5)); task.cancel() }
        let failed = await task.value
        watchdog.cancel()
        check("annulation avant le départ : erreur immédiate, pas de blocage",
              failed && Date().timeIntervalSince(start) < 3, String(format: "%.2f s", Date().timeIntervalSince(start)))
    }

    // MARK: Mises à jour

    static func updates() {
        section("Mises à jour")
        check("1.2.2 > 1.2.1", Updates.isNewer("1.2.2", than: "1.2.1"))
        check("1.10 > 1.9 (numérique, pas alphabétique)", Updates.isNewer("1.10", than: "1.9"))
        check("v1.3 > 1.2.1 (préfixe v)", Updates.isNewer("v1.3", than: "1.2.1"))
        check("1.2 = 1.2.0 : pas de mise à jour", !Updates.isNewer("1.2.0", than: "1.2") && !Updates.isNewer("1.2", than: "1.2.0"))
        check("version plus ancienne ignorée", !Updates.isNewer("1.1", than: "1.2.1"))
        check("numéro illisible ignoré", !Updates.isNewer("1.3-beta", than: "1.2") && !Updates.isNewer("", than: "1.2"))

        func json(_ s: String) -> AvailableUpdate? { Updates.parse(Data(s.utf8)) }
        let ok = json(#"{"tag_name":"v1.3","html_url":"https://github.com/titou06fr/widget-korben/releases/tag/v1.3"}"#)
        check("Release lue", ok?.version == "1.3" && ok?.page.absoluteString == "https://github.com/titou06fr/widget-korben/releases/tag/v1.3")
        let foreign = json(#"{"tag_name":"v1.3","html_url":"https://exemple.com/piege"}"#)
        check("lien hors du dépôt remplacé par la page des Releases", foreign?.page == Updates.releasesPage)
        let http = json(#"{"tag_name":"v1.3","html_url":"http://github.com/titou06fr/widget-korben/releases/tag/v1.3"}"#)
        check("lien http remplacé par la page des Releases", http?.page == Updates.releasesPage)
        check("préversion ignorée", json(#"{"tag_name":"v2.0","prerelease":true}"#) == nil)
        check("réponse invalide ignorée", json(#"{"message":"Not Found"}"#) == nil && json("pas du json") == nil)
    }

    // MARK: Réseau (facultatif)

    static func network() async {
        section("Réseau (--reseau)")
        do {
            _ = try await KorbenAPI.download(URL(string: "https://httpbin.org/redirect-to?url=http://example.com/")!,
                                             maxBytes: 100_000, accept: "*/*", timeout: 15)
            check("redirection vers http refusée", false)
        } catch { check("redirection vers http refusée", true) }
        do {
            _ = try await KorbenAPI.download(KorbenAPI.feedURL, maxBytes: 1000, accept: "*/*", timeout: 20)
            check("téléchargement plafonné", false)
        } catch { check("téléchargement plafonné", (error as? URLError)?.code == .dataLengthExceedsMaximum, "\(error)") }
        do {
            let v = try await KorbenAPI.fetchVeille()
            check("vrai flux : \(v.articles.count) articles", v.articles.count >= 10)
            check("vrai flux : rubriques reconnues", v.articles.contains { !$0.categories.isEmpty })
            check("vrai flux : images https", v.articles.contains { $0.imageURL != nil }
                  && v.articles.allSatisfy { $0.imageURL.map(KorbenAPI.isSafeHTTPS) ?? true })
            check("vrai flux : Last-Modified reçu", v.lastModified != nil)
            if case .notModified = try await KorbenAPI.fetchFeed(previous: v) {
                check("vrai flux inchangé : réponse 304", true)
            } else {
                // Possible si un article vient de paraître entre les deux requêtes.
                check("vrai flux inchangé : réponse 304", false, "(flux modifié entre-temps ?)")
            }
        } catch { check("vrai flux lisible", false, "\(error)") }
        do {
            let u = try await Updates.latest()
            check("dernière Release GitHub : \(u.version)", !u.version.isEmpty && u.page.host == "github.com")
        } catch {
            // Sans compte, l'API GitHub limite les requêtes par adresse IP (60 par heure). Les
            // machines de la CI partagent leurs adresses : la limite y est souvent atteinte (403/429).
            // Ce refus ne dit rien de l'app : avertissement, pas échec. Tout autre problème échoue.
            if let status = await githubAPIStatus(), status == 403 || status == 429 {
                print("  ⚠︎ dernière Release GitHub non vérifiée : l'API GitHub refuse (code \(status), limite de requêtes)")
            } else {
                check("dernière Release GitHub lisible", false, "\(error)")
            }
        }
    }

    /// Code HTTP renvoyé par l'API GitHub (requête simple, sans passer par l'app), ou nil.
    static func githubAPIStatus() async -> Int? {
        var req = URLRequest(url: Updates.latestReleaseAPI, timeoutInterval: 15)
        req.setValue(KorbenAPI.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (_, response) = try? await URLSession(configuration: .ephemeral).data(for: req) else { return nil }
        return (response as? HTTPURLResponse)?.statusCode
    }
}
