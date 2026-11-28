// Icône de la barre des menus : la tête de l'avatar de Korben, détourée, en noir et blanc.
// swift Tools/MakeMenuBarIcon.swift Resources/AppIcon.icon/Assets/avatar.png Resources/menubar-avatar.png [aperçu.png]
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 3, let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, nil),
      let avatar = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
    print("usage : MakeMenuBarIcon avatar.png sortie.png [aperçu.png]"); exit(1)
}

// 1. Recadrage carré sur la tête (coordonnées de l'avatar 1024 × 1024, origine en haut à gauche).
let crop = CGRect(x: 95, y: 125, width: 790, height: 790)
let n = Int(crop.width)
let rgba = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
rgba.draw(avatar, in: CGRect(x: -crop.minX, y: crop.maxY - CGFloat(avatar.height), width: CGFloat(avatar.width), height: CGFloat(avatar.height)))
let p = rgba.data!.bindMemory(to: UInt8.self, capacity: n * n * 4)

// 2. Détourage propre : on ne garde que la plus grande zone opaque (supprime les points isolés).
var label = [Int32](repeating: 0, count: n * n)
var best: Int32 = 0, bestSize = 0, next: Int32 = 0
for start in 0..<(n * n) where p[start * 4 + 3] > 8 && label[start] == 0 {
    next += 1
    var stack = [start], size = 0
    label[start] = next
    while let i = stack.popLast() {
        size += 1
        let x = i % n, y = i / n
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            let nx = x + dx, ny = y + dy
            guard nx >= 0, ny >= 0, nx < n, ny < n else { continue }
            let j = ny * n + nx
            if label[j] == 0 && p[j * 4 + 3] > 8 { label[j] = next; stack.append(j) }
        }
    }
    if size > bestSize { bestSize = size; best = next }
}

// 3. Noir et blanc (luminance), contraste renforcé pour rester lisible à 18 points.
for i in 0..<(n * n) {
    let a = Int(p[i * 4 + 3])
    if a == 0 || label[i] != best { p[i * 4] = 0; p[i * 4 + 1] = 0; p[i * 4 + 2] = 0; p[i * 4 + 3] = 0; continue }
    // Valeurs prémultipliées : on revient aux couleurs réelles.
    let r = Double(p[i * 4]) * 255 / Double(a), g = Double(p[i * 4 + 1]) * 255 / Double(a), b = Double(p[i * 4 + 2]) * 255 / Double(a)
    var l = (0.299 * r + 0.587 * g + 0.114 * b) / 255
    l = min(max((pow(l, 1.25) - 0.5) * 1.2 + 0.5, 0), 1)
    let v = UInt8(l * Double(a))
    p[i * 4] = v; p[i * 4 + 1] = v; p[i * 4 + 2] = v
}
let gray = rgba.makeImage()!

// 4. Réduction à 64 × 64 (affichée en 18 × 18 points, net sur écran Retina).
func resized(_ img: CGImage, _ size: Int) -> CGImage {
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    c.draw(img, in: CGRect(x: 0, y: 0, width: size, height: size))
    return c.makeImage()!
}
func save(_ img: CGImage, _ path: String) {
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, img, nil)
    CGImageDestinationFinalize(d)
}
let icon = resized(gray, 64)
save(icon, args[2])

// 5. Aperçu facultatif : l'icône à 18 points (36 px) sur une barre claire et une barre sombre.
if args.count > 3 {
    let scale = 4, w = 120 * scale, h = 2 * 24 * scale
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .none
    let small = resized(gray, 36)
    for (k, bg) in [CGColor(gray: 0.93, alpha: 1), CGColor(gray: 0.14, alpha: 1)].enumerated() {
        let y = CGFloat(h - (k + 1) * 24 * scale)
        c.setFillColor(bg); c.fill(CGRect(x: 0, y: y, width: CGFloat(w), height: CGFloat(24 * scale)))
        c.draw(small, in: CGRect(x: CGFloat(10 * scale), y: y + CGFloat(3 * scale), width: CGFloat(18 * scale), height: CGFloat(18 * scale)))
        c.interpolationQuality = .high
        c.draw(icon, in: CGRect(x: CGFloat(50 * scale), y: y + CGFloat(1 * scale), width: CGFloat(22 * scale), height: CGFloat(22 * scale)))
        c.interpolationQuality = .none
    }
    save(c.makeImage()!, args[3])
}
