// Génère, à partir de Resources/korben-logo.svg :
//  - Resources/korben-logo.png  (logo pour le widget et l'app)
//  - Resources/AppIcon.icns     (icône : l'avatar sur fond orange)
//  - Resources/AppIcon.icon     (même icône, format Icon Composer)
import AppKit

let res = URL(fileURLWithPath: CommandLine.arguments[1])
let svgURL = res.appendingPathComponent("korben-logo.svg")
guard let logo = NSImage(contentsOf: svgURL) else { fatalError("SVG illisible") }

func png(_ size: NSSize, _ draw: (NSRect) -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    draw(NSRect(origin: .zero, size: size))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

// Logo complet (ratio 1343×400), 3× pour la netteté.
try png(NSSize(width: 1343, height: 400)) { logo.draw(in: $0) }
    .write(to: res.appendingPathComponent("korben-logo.png"))

// Version monochrome, même forme que le logo complet, pour le mode estompé du bureau
// (macOS n'y garde que la luminosité) : pavé blanc translucide, lettres blanc pur,
// avatar en niveaux de gris.
do {
    let monoSVG = try String(contentsOf: svgURL, encoding: .utf8)
        .replacingOccurrences(of: "fill=\"#f47b20\"", with: "fill=\"#ffffff\" fill-opacity=\"0.3\"")
    guard let mono = NSImage(data: Data(monoSVG.utf8)) else { fatalError("logo monochrome illisible") }
    let data = png(NSSize(width: 1343, height: 400)) { rect in mono.draw(in: rect) }
    // Avatar désaturé : on passe tout le rendu en niveaux de gris en gardant l'alpha.
    guard let rep = NSBitmapImageRep(data: data) else { fatalError() }
    for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide {
        guard let c = rep.colorAt(x: x, y: y) else { continue }
        let l = 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent
        rep.setColor(NSColor(deviceRed: l, green: l, blue: l, alpha: c.alphaComponent), atX: x, y: y)
    } }
    try rep.representation(using: .png, properties: [:])!.write(to: res.appendingPathComponent("korben-logo-mono.png"))
}

// Avatar : l'image intégrée au SVG (x 939, y -1, 312×364).
let svg = try String(contentsOf: svgURL, encoding: .utf8)
guard let r = svg.range(of: "base64,"), let end = svg[r.upperBound...].firstIndex(of: "\""),
      let data = Data(base64Encoded: String(svg[r.upperBound..<end])), let avatar = NSImage(data: data)
else { fatalError("avatar introuvable") }

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
let orange = NSColor(srgbRed: 0xf4/255, green: 0x7b/255, blue: 0x20/255, alpha: 1)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = CGFloat(base * scale)
        let data = png(NSSize(width: px, height: px)) { rect in
            let inset = rect.insetBy(dx: px * 0.1, dy: px * 0.1)       // marge standard des icônes macOS
            let shape = NSBezierPath(roundedRect: inset, xRadius: inset.width * 0.225, yRadius: inset.width * 0.225)
            orange.setFill(); shape.fill()
            shape.addClip()
            let h = inset.height * 0.92, w = h * 312 / 364
            avatar.draw(in: NSRect(x: inset.midX - w / 2, y: inset.minY - h * 0.06, width: w, height: h))
        }
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try data.write(to: iconset.appendingPathComponent(name))
    }
}
// Icône au format Icon Composer (Resources/AppIcon.icon) : fond orange + avatar en calque.
// C'est le format que lit la galerie des widgets des macOS récents (compilé par actool, Xcode).
let iconDir = res.appendingPathComponent("AppIcon.icon")
try? FileManager.default.removeItem(at: iconDir)
try FileManager.default.createDirectory(at: iconDir.appendingPathComponent("Assets"), withIntermediateDirectories: true)
let layer = png(NSSize(width: 1024, height: 1024)) { rect in
    let h = rect.height * 0.92, w = h * 312 / 364
    avatar.draw(in: NSRect(x: rect.midX - w / 2, y: rect.minY - h * 0.06, width: w, height: h))
}
try layer.write(to: iconDir.appendingPathComponent("Assets/avatar.png"))
let iconJSON = """
{
  "fill" : { "solid" : "srgb:0.95686,0.48235,0.12549,1.00000" },
  "groups" : [
    {
      "layers" : [ { "image-name" : "avatar.png", "name" : "avatar" } ],
      "shadow" : { "kind" : "neutral", "opacity" : 0.5 },
      "translucency" : { "enabled" : false, "value" : 0.5 }
    }
  ],
  "supported-platforms" : { "squares" : [ "macOS" ] }
}
"""
try iconJSON.write(to: iconDir.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)

let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", res.appendingPathComponent("AppIcon.icns").path]
try p.run(); p.waitUntilExit()
print("ok")
