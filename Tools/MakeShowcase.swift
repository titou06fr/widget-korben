// Assemble Apercus/widget-{small,medium,large,xlarge}.png en une image vitrine pour le README.
import AppKit

let dir = CommandLine.arguments[1]
func load(_ n: String) -> NSImage { NSImage(contentsOfFile: "\(dir)/widget-\(n).png")! }
let small = load("small"), medium = load("medium"), large = load("large"), xlarge = load("xlarge")
// Les aperçus sont rendus en @2x : on travaille en pixels.
func px(_ i: NSImage) -> NSSize { let r = i.representations[0]; return NSSize(width: r.pixelsWide, height: r.pixelsHigh) }
let s = px(small), m = px(medium), l = px(large), xl = px(xlarge)
let gap: CGFloat = 48, pad: CGFloat = 72
let leftW = max(m.width, s.width)
let W = max(pad * 2 + leftW + gap + l.width, pad * 2 + xl.width)
let H = pad * 2 + l.height + gap + xl.height

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let bg = NSGradient(colors: [NSColor(srgbRed: 0.96, green: 0.48, blue: 0.13, alpha: 1),
                             NSColor(srgbRed: 0.35, green: 0.12, blue: 0.30, alpha: 1),
                             NSColor(srgbRed: 0.06, green: 0.09, blue: 0.16, alpha: 1)])!
bg.draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -35)

func draw(_ img: NSImage, _ size: NSSize, x: CGFloat, y: CGFloat) {
    let shadow = NSShadow(); shadow.shadowBlurRadius = 30; shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
    NSGraphicsContext.saveGraphicsState(); shadow.set()
    img.draw(in: NSRect(x: x, y: y, width: size.width, height: size.height))
    NSGraphicsContext.restoreGraphicsState()
}
// En haut : moyen sur petit à gauche, grand à droite. En bas : très grand.
let top = pad + xl.height + gap
let x0 = (W - (leftW + gap + l.width)) / 2
draw(medium, m, x: x0, y: top + l.height - m.height)
draw(small, s, x: x0, y: top)
draw(large, l, x: x0 + leftW + gap, y: top)
draw(xlarge, xl, x: (W - xl.width) / 2, y: pad)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/vitrine.png"))
print("ok \(Int(W))x\(Int(H))")
