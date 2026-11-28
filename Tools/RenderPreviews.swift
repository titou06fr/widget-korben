// Rendu PNG des trois tailles du widget (vérification visuelle, hors WidgetKit).
import SwiftUI
import AppKit

@main
struct RenderPreviews {
    @MainActor static func main() async {
        let v = (try? await KorbenAPI.fetchVeille()) ?? .sample
        let entry = VeilleEntry(date: Date(), veille: v, error: false)
        let sizes: [(String, CGSize, AnyView)] = [
            ("small", CGSize(width: 164, height: 164), AnyView(SmallView(entry: entry))),
            ("medium", CGSize(width: 344, height: 164), AnyView(MediumView(entry: entry))),
            ("large", CGSize(width: 344, height: 344), AnyView(LargeView(entry: entry))),
            ("large-estompe", CGSize(width: 344, height: 344), AnyView(LargeView(entry: entry, forceMonochrome: true).grayscale(1))),
            ("small-estompe", CGSize(width: 164, height: 164), AnyView(SmallView(entry: entry, forceMonochrome: true).grayscale(1))),
        ]
        let out = CommandLine.arguments.dropFirst().first ?? "."
        for (name, size, view) in sizes {
            let framed = view
                .padding(16)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .background {
                    LinearGradient(colors: [KorbenStyle.card, KorbenStyle.page], startPoint: .top, endPoint: .bottom)
                        .opacity(KorbenStyle.widgetOpacity)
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
