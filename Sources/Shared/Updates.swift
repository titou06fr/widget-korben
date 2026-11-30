import Foundation

/// Nouvelle version publiée sur GitHub (page de la Release à ouvrir dans le navigateur).
struct AvailableUpdate: Equatable {
    var version: String
    var page: URL
}

/// Vérification des mises à jour : l'app demande à GitHub la dernière Release publiée
/// et compare son numéro à la version installée. Rien n'est téléchargé ni installé :
/// l'utilisateur est seulement prévenu, et remplace l'app lui-même.
enum Updates {
    static let repository = "titou06fr/widget-korben"
    static let latestReleaseAPI = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    /// Page de secours si la réponse ne donne pas d'adresse valable.
    static let releasesPage = URL(string: "https://github.com/\(repository)/releases/latest")!
    /// Support du projet (non officiel) : les issues GitHub, jamais korben.info.
    static let issuesPage = URL(string: "https://github.com/\(repository)/issues")!

    /// Version installée (« 1.2.1 »), nil hors bundle.
    static var installedVersion: String? {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
    }

    /// Compare deux numéros « 1.2.1 », « v1.10 »… chiffre par chiffre (1.10 > 1.9, 1.2 = 1.2.0).
    /// Un numéro illisible n'est jamais considéré comme plus récent.
    static func isNewer(_ remote: String, than local: String) -> Bool {
        guard let r = components(remote), let l = components(local) else { return false }
        for i in 0..<max(r.count, l.count) {
            let a = i < r.count ? r[i] : 0, b = i < l.count ? l[i] : 0
            if a != b { return a > b }
        }
        return false
    }

    private static func components(_ version: String) -> [Int]? {
        var v = version.trimmingCharacters(in: .whitespaces)
        if v.first == "v" || v.first == "V" { v.removeFirst() }
        let parts = v.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !parts.isEmpty, parts.count <= 4, parts.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        return parts.map { $0! }
    }

    private struct Release: Decodable {
        var tag_name: String
        var html_url: String?
        var draft: Bool?
        var prerelease: Bool?
    }

    /// Lit la réponse de l'API GitHub. La page n'est retenue que si elle est bien
    /// une Release de ce dépôt, en https (sinon : page des Releases).
    static func parse(_ data: Data) -> AvailableUpdate? {
        guard let r = try? JSONDecoder().decode(Release.self, from: data),
              r.draft != true, r.prerelease != true, components(r.tag_name) != nil else { return nil }
        var page = releasesPage
        if let s = r.html_url, let url = URL(string: s), KorbenAPI.isSafeHTTPS(url), url.host == "github.com",
           url.path.hasPrefix("/\(repository)/releases/") {
            page = url
        }
        let version = r.tag_name.hasPrefix("v") ? String(r.tag_name.dropFirst()) : r.tag_name
        return AvailableUpdate(version: version, page: page)
    }

    /// Dernière Release publiée (https uniquement, réponse limitée à 512 Ko).
    static func latest() async throws -> AvailableUpdate {
        let data = try await KorbenAPI.download(latestReleaseAPI, maxBytes: 512 * 1024,
                                                accept: "application/vnd.github+json", timeout: 15)
        guard let u = parse(data) else { throw URLError(.cannotParseResponse) }
        return u
    }

    /// Mise à jour disponible pour la version installée, sinon nil.
    static func check(installed: String) async throws -> AvailableUpdate? {
        let u = try await latest()
        return isNewer(u.version, than: installed) ? u : nil
    }
}
