// Draws the app icon: swift icon/draw-icon.swift icon/AppIcon.png
import AppKit
import SwiftUI

let size = 1024, top = 0xFFD34D, bottom = 0xF7A81B, ink = 0x1D1A2B  // Colours
let marks = ".,", marksHeight: CGFloat = 400, center = CGPoint(x: 512, y: 480)

func color(_ v: Int, _ alpha: CGFloat = 1) -> CGColor {
  CGColor(
    srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255,
    blue: CGFloat(v & 255) / 255, alpha: alpha)
}

// Outline of a text, scaled to a height and centred on a point
func outline(_ text: String, _ font: NSFont, kern: CGFloat) -> CGPath {
  let line = CTLineCreateWithAttributedString(
    NSAttributedString(string: text, attributes: [.font: font, .kern: kern]))
  let path = CGMutablePath()
  for run in CTLineGetGlyphRuns(line) as! [CTRun] {
    let font = (CTRunGetAttributes(run) as! [NSAttributedString.Key: Any])[.font] as! CTFont
    for i in 0..<CTRunGetGlyphCount(run) {
      var glyph = CGGlyph(), at = CGPoint.zero
      CTRunGetGlyphs(run, CFRange(location: i, length: 1), &glyph)
      CTRunGetPositions(run, CFRange(location: i, length: 1), &at)
      if let shape = CTFontCreatePathForGlyph(font, glyph, nil) {
        path.addPath(shape, transform: CGAffineTransform(translationX: at.x, y: at.y))
      }
    }
  }
  let box = path.boundingBoxOfPath, scale = marksHeight / box.height
  var move = CGAffineTransform(translationX: center.x, y: center.y)
    .scaledBy(x: scale, y: scale).translatedBy(x: -box.midX, y: -box.midY)
  return path.copy(using: &move)!
}

guard CommandLine.arguments.count == 2 else {
  print("Usage: swift icon/draw-icon.swift icon/AppIcon.png")
  exit(1)
}

let c = CGContext(
  data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
  space: CGColorSpace(name: CGColorSpace.sRGB)!,
  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let tile = RoundedRectangle(cornerRadius: 186, style: .continuous)
  .path(in: CGRect(x: 100, y: 100, width: 824, height: 824)).cgPath

// Shadow
c.saveGState()
c.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0, 0.3))
c.addPath(tile)
c.setFillColor(color(bottom))
c.fillPath()
c.restoreGState()

// Yellow tile
c.addPath(tile)
c.clip()
c.drawLinearGradient(
  CGGradient(colorsSpace: nil, colors: [color(top), color(bottom)] as CFArray, locations: [0, 1])!,
  start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])

// The marks that you type
c.addPath(outline(marks, NSFont(name: "Georgia-Bold", size: 400)!, kern: -6))
c.setFillColor(color(ink))
c.fillPath()

try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
  .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
