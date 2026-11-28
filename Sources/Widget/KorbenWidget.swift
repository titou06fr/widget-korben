import SwiftUI
import WidgetKit

struct VeilleEntry: TimelineEntry {
    let date: Date
    let veille: Veille
    let error: Bool
    /// Filtre actif (« IA », « Korben »…), affiché dans l'en-tête ; nil = aucun.
    var filterLabel: String? = nil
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
        // Rafraîchissement toutes les 30 min (15 min si erreur réseau).
        let next = Date().addingTimeInterval(entry.error ? 15 * 60 : 30 * 60)
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func entry(for configuration: VeilleConfiguration) async -> VeilleEntry {
        do {
            var v = try await KorbenAPI.fetchVeille()
            v.articles = configuration.filter(v.articles)
            return VeilleEntry(date: Date(), veille: v, error: false, filterLabel: configuration.label)
        } catch {
            return VeilleEntry(date: Date(), veille: Veille(articles: [], news: [], fetchedAt: Date()),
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
        .frame(maxWidth: .infinity, alignment: .center)   // logo + titre centrés
    }
}

struct ArticleRow: View {
    let item: VeilleItem
    var lines: Int = 2
    var body: some View {
        #if RENDER
        row
        #else
        Link(destination: item.link) { row }
        #endif
    }

    private var row: some View {
        HStack(alignment: .top, spacing: 7) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(KorbenStyle.orange)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(KorbenStyle.title)
                    .lineLimit(lines)
                    .multilineTextAlignment(.leading)
                Text("\(item.author) · \(KorbenStyle.relative(item.date))")
                    .font(.system(size: 10))
                    .foregroundStyle(KorbenStyle.meta)
                    .lineLimit(1)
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
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetLogo(height: 30, forceMonochrome: forceMonochrome)
                .frame(maxWidth: .infinity, alignment: .center)
            if let a = entry.veille.articles.first {
                Text(a.title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(KorbenStyle.title)
                    .lineLimit(4)
                Spacer(minLength: 0)
                Text("\(a.author) · \(KorbenStyle.relative(a.date))")
                    .font(.system(size: 10)).foregroundStyle(KorbenStyle.meta)
                    .lineLimit(1)
            } else {
                EmptyState(networkError: entry.error)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(entry.veille.articles.first?.link)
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
                ForEach(entry.veille.articles.prefix(3)) { ArticleRow(item: $0, lines: 1) }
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
                ForEach(entry.veille.articles.prefix(5)) { ArticleRow(item: $0, lines: 2) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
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
            default: LargeView(entry: entry)
            }
        }
        .containerBackground(for: .widget) {
            // Légèrement translucide : on devine le fond d'écran à travers.
            LinearGradient(colors: [KorbenStyle.card, KorbenStyle.page], startPoint: .top, endPoint: .bottom)
                .opacity(KorbenStyle.widgetOpacity)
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
        .description("Les derniers articles de Korben.info. Modifiez le widget pour filtrer par rubrique ou par auteur.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

#if !RENDER
@main
struct KorbenWidgetBundle: WidgetBundle {
    var body: some Widget { KorbenWidget() }
}
#endif
