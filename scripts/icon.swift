import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("ChatDeck.iconset")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = base * scale
        let canvas = NSImage(size: NSSize(width: CGFloat(pixels), height: CGFloat(pixels)), flipped: false) { bounds in
            let unit = bounds.width / 1024
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                CGRect(x: x * unit, y: y * unit, width: w * unit, height: h * unit)
            }
            let tile = NSBezierPath(roundedRect: rect(80, 80, 864, 864), xRadius: 180*unit, yRadius: 180*unit)
            NSColor(srgbRed: 0.12, green: 0.18, blue: 0.30, alpha: 1).setFill()
            tile.fill()
            for (i, color) in [NSColor(srgbRed: 0.35, green: 0.79, blue: 0.99, alpha: 1), NSColor(srgbRed: 0.36, green: 0.92, blue: 0.75, alpha: 1), NSColor.white].enumerated() {
                let x = CGFloat(220 + i * 202)
                color.setFill()
                NSBezierPath(roundedRect: rect(x, 340, 172, 342), xRadius: 42*unit, yRadius: 42*unit).fill()
                let tail = NSBezierPath()
                tail.move(to: CGPoint(x: (x+30)*unit, y: 355*unit))
                tail.line(to: CGPoint(x: (x+30)*unit, y: 285*unit))
                tail.line(to: CGPoint(x: (x+108)*unit, y: 355*unit))
                tail.close()
                tail.fill()
            }
            return true
        }
        guard let tiff = canvas.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff), let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("Não foi possível gerar ícone") }
        let suffix = scale == 2 ? "@2x" : ""
        try png.write(to: directory.appendingPathComponent("icon_\(base)x\(base)\(suffix).png"))
    }
}
