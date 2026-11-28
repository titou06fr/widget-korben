import SwiftUI
import WidgetKit

struct VeilleEntry: TimelineEntry {
    let date: Date
    let veille: Veille
    let error: Bool
    /// Filtre actif (« IA », « Korben »…), affiché dans l'en-tête ; nil = aucun.
    var filterLabel: String? = nil
    /// Vignettes des articles affichés (clé : id de l'article).
    var thumbnails: [String: CGImage] = [:]
    /// Rang de l'article affiché par le petit widget (flèches ‹ ›).
    var smallIndex = 0
    /// Articles « À lire plus tard » (ids).
    var saved: Set<String> = []
    /// Articles déjà ouverts (affichés en gris).
    var read: Set<String> = []
    /// Mots-clés surveillés (articles mis en avant).
    var keywords: [String] = []
}

extension VeilleItem {
    /// « Nouveau » : paru depuis moins de 2 heures.
    func isNew(at now: Date) -> Bool {
        date.map { now.timeIntervalSince($0) < 2 * 3600 } ?? false
    }
}

struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> VeilleEntry {
        VeilleEntry(date: Date(), veille: .sample, error: false)
    }

    func snapshot(for configuration: VeilleConfiguration, in context: Context) async -> VeilleEntry {
        if context.isPreview { return placeholder(in: context) }
        return await entry(for: configuration)
    }

    func timeline(for configuration: VeilleConfiguration, in context: Context) async -> Timeline<VeilleEntry> {
        let entry = await entry(for: configuration)
        // Rafraîchissement selon le réglage (15, 30 ou 60 min) ; 15 min après une erreur réseau.
        let minutes = entry.error ? 15 : configuration.frequence.minutes
        let next = Date().addingTimeInterval(TimeInterval(minutes * 60))
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func entry(for configuration: VeilleConfiguration) async -> VeilleEntry {
        // Les boutons (‹ ›, marque-page) rechargent aussi le widget : on reprend alors le flux
        // en cache. Il n'est retéléchargé qu'à l'échéance prévue ou avec ↻.
        let force = WidgetState.forceRefresh
        WidgetState.forceRefresh = false
        let maxAge = TimeInterval((configuration.frequence.minutes - 1) * 60)
        do {
            var v: Veille
            var offline = false
            do {
                v = try await SharedStore.veille(maxAge: maxAge, force: force)
            } catch let e as SharedStore.Offline where e.cached != nil {
                // ↻ sans réseau : on garde le dernier flux, et on réessaie dans 15 minutes.
                v = e.cached!
                offline = true
            }
            v.articles = configuration.filter(v.articles)
            // 10 articles au plus sont affichés (très grand format, flèches du petit).
            let shown = Array(v.articles.prefix(10))
            let thumbs = await KorbenAPI.thumbnails(for: shown, maxPixel: 360)
            let n = max(shown.count, 1)
            return VeilleEntry(date: Date(), veille: v, error: offline, filterLabel: configuration.label,
                               thumbnails: thumbs, smallIndex: ((WidgetState.smallIndex % n) + n) % n,
                               saved: SharedStore.savedIDs(), read: SharedStore.readIDs(),
                               keywords: SharedStore.keywords())
        } catch {
            return VeilleEntry(date: Date(), veille: Veille(articles: [], fetchedAt: Date()),
                               error: true, filterLabel: configuration.label)
        }
    }
}

// MARK: - Vues

/// Logo adapté au mode d'affichage du bureau.
/// En couleurs : le logo complet. Quand macOS estompe les widgets (mode « vibrant »,
/// ou teinté), il ne garde que la luminosité : le pavé orange deviendrait un bloc
/// clair où les lettres blanches disparaissent. On affiche alors une version
/// monochrome de même forme (pavé translucide, lettres blanc pur).
struct WidgetLogo: View {
    @Environment(\.widgetRenderingMode) private var mode
    var height: CGFloat
    /// Pour les aperçus PNG : force la version estompée.
    var forceMonochrome = false

    static let mono: NSImage? = {
        if let url = Bundle.main.url(forResource: "korben-logo-mono", withExtension: "png") { return NSImage(contentsOf: url) }
        if let dir = ProcessInfo.processInfo.environment["KORBEN_RES"] {
            return NSImage(contentsOfFile: dir + "/korben-logo-mono.png")
        }
        return nil
    }()

    var body: some View {
        if (mode != .fullColor || forceMonochrome), let img = Self.mono {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .aspectRatio(1343.0 / 400.0, contentMode: .fit)
                .frame(height: height)
        } else {
            KorbenBadge(size: height)
        }
    }
}

struct Header: View {
    var label: String
    var logoHeight: CGFloat = 22
    var forceMonochrome = false
    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            WidgetLogo(height: logoHeight, forceMonochrome: forceMonochrome)
            SectionLabel(text: label)
                .lineLimit(1)
        }
        .padding(.horizontal, 22)                         // place du bouton ↻
        .frame(maxWidth: .infinity, alignment: .center)   // logo + titre centrés
        .overlay(alignment: .trailing) { RefreshButton() }
    }
}

/// Bouton ↻ : recharge le flux (App Intent, macOS 14+).
struct RefreshButton: View {
    var body: some View {
        Button(intent: RafraichirVeille()) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(KorbenStyle.meta)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Rafraîchir")
    }
}

/// Pastille orange « NOUVEAU » devant l'auteur.
struct NewBadge: View {
    var body: some View {
        Text("NOUVEAU")
            .font(.system(size: 7.5, weight: .heavy))
            .tracking(0.5)
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .padding(.vertical, 1.5)
            .background(KorbenStyle.orange, in: Capsule())
    }
}

/// Ligne « [NOUVEAU] Korben · il y a 12 min ».
/// Ligne « [NOUVEAU] Korben · il y a 12 min [IA] ».
struct MetaLine: View {
    let item: VeilleItem
    let now: Date
    var showTag = true
    /// Mot-clé surveillé trouvé dans l'article : son étiquette ★ remplace celle de la rubrique.
    var keyword: String? = nil
    var body: some View {
        HStack(spacing: 4) {
            if item.isNew(at: now) { NewBadge() }
            Text("\(item.author) · \(KorbenStyle.relative(item.date, now: now))")
                .font(.system(size: 10))
                .foregroundStyle(KorbenStyle.meta)
                .lineLimit(1)
            if showTag {
                if let keyword { KeywordTag(text: keyword, size: 8.5) }
                else if let c = item.categories.first { SectionTag(text: c, size: 8.5) }
            }
        }
    }
}

/// Marque-page « Lire plus tard » (plein et orange quand l'article est dans la liste).
struct BookmarkButton: View {
    let id: String
    let saved: Bool
    var body: some View {
        Button(intent: BasculerLirePlusTard(article: id)) {
            Image(systemName: saved ? "bookmark.fill" : "bookmark")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(saved ? KorbenStyle.orange : KorbenStyle.meta.opacity(0.7))
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(saved ? "Retirer de « À lire plus tard »" : "Lire plus tard")
    }
}

/// Flèche ‹ ou › du petit widget.
struct NavButton: View {
    let step: Int
    var body: some View {
        Button(intent: ChangerArticle(pas: step)) {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(KorbenStyle.title)
                .frame(width: 20, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(step < 0 ? "Article précédent" : "Article suivant")
    }
}

/// Vignette arrondie, recadrée au format donné.
/// Quand macOS estompe les widgets, elle passe en blanc translucide, comme le logo.
struct Thumbnail: View {
    @Environment(\.widgetRenderingMode) private var mode
    let image: CGImage
    let size: CGSize
    var forceMonochrome = false
    var body: some View {
        let mono = mode != .fullColor || forceMonochrome
        Image(decorative: mono ? (KorbenAPI.monochrome(image) ?? image) : image, scale: 1)
            .resizable()
            .aspectRatio(contentMode: .fill)
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

struct ArticleRow: View {
    let item: VeilleItem
    var lines: Int = 2
    var thumb: CGImage? = nil
    var thumbSize = CGSize(width: 64, height: 36)
    var now = Date()
    var forceMonochrome = false
    var saved = false
    var read = false
    var keyword: String? = nil
    var body: some View {
        HStack(alignment: .top, spacing: 2) {
            #if RENDER
            row
            #else
            Link(destination: item.link) { row }
            #endif
            BookmarkButton(id: item.id, saved: saved)
        }
    }

    private var row: some View {
        HStack(alignment: .top, spacing: 7) {
            if let thumb {
                Thumbnail(image: thumb, size: thumbSize, forceMonochrome: forceMonochrome)
                    .saturation(read ? 0.15 : 1)
                    .opacity(read ? 0.5 : 1)
            } else {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(KorbenStyle.orange)
                    .frame(width: 3)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(read ? KorbenStyle.meta : (keyword != nil ? KorbenStyle.orangeLight : KorbenStyle.title))
                    .lineLimit(lines)
                    .multilineTextAlignment(.leading)
                MetaLine(item: item, now: now, keyword: keyword)
            }
            Spacer(minLength: 0)
        }
    }
}

struct EmptyState: View {
    /// true : erreur réseau ; false : aucun article pour le filtre choisi.
    var networkError = true
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: networkError ? "wifi.exclamationmark" : "line.3.horizontal.decrease.circle")
                .foregroundStyle(KorbenStyle.orange)
            Text(networkError ? "Veille indisponible" : "Aucun article récent")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(KorbenStyle.title)
            Text(networkError ? "Nouvel essai dans 15 min" : "Modifiez le widget pour changer de filtre")
                .font(.system(size: 10)).foregroundStyle(KorbenStyle.meta)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct SmallView: View {
    let entry: VeilleEntry
    var forceMonochrome = false
    private var items: [VeilleItem] { Array(entry.veille.articles.prefix(10)) }
    private var current: VeilleItem? { items.indices.contains(entry.smallIndex) ? items[entry.smallIndex] : items.first }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetLogo(height: 22, forceMonochrome: forceMonochrome)
                .frame(maxWidth: .infinity, alignment: .center)
                .overlay(alignment: .trailing) { RefreshButton().offset(x: 6) }
            if let a = current {
                Spacer(minLength: 0)
                Group {
                    if let k = a.matchedKeyword(in: entry.keywords) { KeywordTag(text: k, size: 8.5) }
                    else if let c = a.categories.first { SectionTag(text: c, size: 8.5) }
                    Text(a.title)
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(entry.read.contains(a.id) ? KorbenStyle.meta : KorbenStyle.title)
                        .lineLimit(3)
                        .shadow(color: .black.opacity(0.6), radius: 3)
                    MetaLine(item: a, now: entry.date, showTag: false)
                }
                .invalidatableContent()
                HStack(spacing: 0) {
                    if items.count > 1 {
                        NavButton(step: -1).offset(x: -5)
                        Text("\(entry.smallIndex + 1)/\(items.count)")
                            .font(.system(size: 9, weight: .medium).monospacedDigit())
                            .foregroundStyle(KorbenStyle.meta)
                            .offset(x: -5)
                        NavButton(step: 1).offset(x: -5)
                    }
                    Spacer(minLength: 0)
                    BookmarkButton(id: a.id, saved: entry.saved.contains(a.id)).offset(x: 4)
                }
            } else {
                EmptyState(networkError: entry.error)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(current?.link)
    }
}

/// Fond du petit widget : la vignette de l'article à la une, assombrie pour garder le texte lisible.
/// Quand macOS estompe les widgets, on revient au fond uni.
struct SmallBackground: View {
    @Environment(\.widgetRenderingMode) private var mode
    let entry: VeilleEntry
    private var currentImage: CGImage? {
        let items = entry.veille.articles.prefix(10)
        let i = items.indices.contains(entry.smallIndex) ? entry.smallIndex : 0
        return items.indices.contains(i) ? entry.thumbnails[items[i].id] : nil
    }
    var body: some View {
        ZStack {
            LinearGradient(colors: [KorbenStyle.card, KorbenStyle.page], startPoint: .top, endPoint: .bottom)
            if mode == .fullColor, let img = currentImage {
                Image(decorative: img, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                LinearGradient(stops: [
                    .init(color: KorbenStyle.page.opacity(0.55), location: 0),
                    .init(color: KorbenStyle.page.opacity(0.25), location: 0.3),
                    .init(color: KorbenStyle.page.opacity(0.92), location: 0.75),
                    .init(color: KorbenStyle.page, location: 1),
                ], startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

struct MediumView: View {
    let entry: VeilleEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Header(label: entry.filterLabel ?? "Derniers articles")
            if entry.veille.articles.isEmpty {
                EmptyState(networkError: entry.error)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(entry.veille.articles.prefix(3)) {
                        ArticleRow(item: $0, lines: 1, thumb: entry.thumbnails[$0.id],
                                   thumbSize: CGSize(width: 48, height: 27), now: entry.date,
                                   saved: entry.saved.contains($0.id), read: entry.read.contains($0.id),
                                   keyword: $0.matchedKeyword(in: entry.keywords))
                    }
                }
                .invalidatableContent()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct LargeView: View {
    let entry: VeilleEntry
    var forceMonochrome = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Header(label: entry.filterLabel ?? "L'actu tech & geek", logoHeight: 28, forceMonochrome: forceMonochrome)
            if entry.veille.articles.isEmpty {
                EmptyState(networkError: entry.error)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(entry.veille.articles.prefix(5)) {
                        ArticleRow(item: $0, lines: 2, thumb: entry.thumbnails[$0.id], now: entry.date,
                                   forceMonochrome: forceMonochrome, saved: entry.saved.contains($0.id),
                                   read: entry.read.contains($0.id), keyword: $0.matchedKeyword(in: entry.keywords))
                    }
                }
                .invalidatableContent()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
    }
}

/// Très grand format : 10 articles sur deux colonnes.
struct ExtraLargeView: View {
    let entry: VeilleEntry
    var forceMonochrome = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Header(label: entry.filterLabel ?? "L'actu tech & geek de Korben", logoHeight: 28, forceMonochrome: forceMonochrome)
            if entry.veille.articles.isEmpty {
                EmptyState(networkError: entry.error)
            } else {
                let items = Array(entry.veille.articles.prefix(10))
                HStack(alignment: .top, spacing: 18) {
                    column(Array(items.prefix(5)))
                    column(Array(items.dropFirst(5)))
                }
                .invalidatableContent()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
    }

    private func column(_ items: [VeilleItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(items) {
                ArticleRow(item: $0, lines: 2, thumb: entry.thumbnails[$0.id], now: entry.date,
                           forceMonochrome: forceMonochrome, saved: entry.saved.contains($0.id),
                           read: entry.read.contains($0.id), keyword: $0.matchedKeyword(in: entry.keywords))
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

struct KorbenWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: VeilleEntry
    var body: some View {
        Group {
            switch family {
            case .systemSmall: SmallView(entry: entry)
            case .systemMedium: MediumView(entry: entry)
            case .systemExtraLarge: ExtraLargeView(entry: entry)
            default: LargeView(entry: entry)
            }
        }
        .containerBackground(for: .widget) {
            if family == .systemSmall {
                SmallBackground(entry: entry)
            } else {
                LinearGradient(colors: [KorbenStyle.card, KorbenStyle.page], startPoint: .top, endPoint: .bottom)
                    .opacity(KorbenStyle.widgetOpacity)
            }
        }
        .environment(\.colorScheme, .dark)
    }
}

struct KorbenWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "KorbenVeille", intent: VeilleConfiguration.self, provider: Provider()) { entry in
            KorbenWidgetView(entry: entry)
        }
        .configurationDisplayName("Veille Korben")
        .description("Les derniers articles de Korben.info. Modifiez le widget pour filtrer par rubrique, par auteur, ou changer la fréquence.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    }
}

#if !RENDER
@main
struct KorbenWidgetBundle: WidgetBundle {
    var body: some Widget { KorbenWidget() }
}
#endif
