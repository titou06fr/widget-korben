// Rendu PNG des trois tailles du widget (vérification visuelle, hors WidgetKit).
import SwiftUI
import AppKit

@main
struct RenderPreviews {
    @MainActor static func main() async {
        let v = (try? await KorbenAPI.fetchVeille()) ?? .sample
        let thumbs = await KorbenAPI.thumbnails(for: Array(v.articles.prefix(10)), maxPixel: 360)
        let saved: Set<String> = Set(v.articles.dropFirst(1).prefix(1).map(\.id))   // un marque-page pour l'aperçu
        // Heure de l'aperçu choisie pour que seuls les 2 derniers articles portent la pastille NOUVEAU.
        let third = v.articles.dropFirst(2).first?.date ?? Date().addingTimeInterval(-3 * 3600)
        let now = third.addingTimeInterval(2 * 3600 + 60)
        let entry = VeilleEntry(date: now, veille: v, error: false, thumbnails: thumbs,
                                smallIndex: 1, saved: saved,
                                read: Set(v.articles.dropFirst(2).prefix(1).map(\.id)),   // un article lu pour l'aperçu
                                keywords: ["Linux", "IA"])
        let sizes: [(String, CGSize, AnyView)] = [
            ("small", CGSize(width: 164, height: 164), AnyView(SmallView(entry: entry))),
            ("medium", CGSize(width: 344, height: 164), AnyView(MediumView(entry: entry))),
            ("large", CGSize(width: 344, height: 344), AnyView(LargeView(entry: entry))),
            ("xlarge", CGSize(width: 714, height: 344), AnyView(ExtraLargeView(entry: entry))),
            ("large-estompe", CGSize(width: 344, height: 344), AnyView(LargeView(entry: entry, forceMonochrome: true).grayscale(1))),
            ("small-estompe", CGSize(width: 164, height: 164), AnyView(SmallView(entry: entry, forceMonochrome: true).grayscale(1))),
        ]
        let out = CommandLine.arguments.dropFirst().first ?? "."
        for (name, size, view) in sizes {
            let framed = view
                .padding(16)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .background {
                    if name == "small" {
                        SmallBackground(entry: entry)
                    } else {
                        LinearGradient(colors: [KorbenStyle.card, KorbenStyle.page], startPoint: .top, endPoint: .bottom)
                            .opacity(KorbenStyle.widgetOpacity)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .environment(\.colorScheme, .dark)
            let r = ImageRenderer(content: framed)
            r.scale = 2
            if let img = r.nsImage, let tiff = img.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: "\(out)/widget-\(name).png"))
                print("ok \(name)")
            }
        }
    }
}
